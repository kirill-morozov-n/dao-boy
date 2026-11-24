import BackgroundTasks
import Foundation
import HealthKit
import RingsCore
import SwiftUI
import WidgetKit

struct AppSettings: Codable, Equatable {
    var mindfulGoalMinutes = MindfulnessScorer.defaultGoalMinutes
    var sleepNeedHours = 8.0
    /// `nil` = automatic (WHOOP → 220 − age → 190)
    var maxHeartRateOverride: Double?
    var appearance = Appearance()
    var reminderEnabled = false
    var reminderHour = 20
    var reminderMinute = 0
    var onboardingDone = false
    var demoMode = false

    init() {}

    enum CodingKeys: String, CodingKey {
        case mindfulGoalMinutes, sleepNeedHours, maxHeartRateOverride, appearance, reminderEnabled, reminderHour,
             reminderMinute, onboardingDone, demoMode
    }

    /// Missing keys fall back to defaults. With the synthesized decoder one new setting would make the saved
    /// settings unreadable and send an existing install back to onboarding.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        mindfulGoalMinutes = try c.decodeIfPresent(Int.self, forKey: .mindfulGoalMinutes) ?? d.mindfulGoalMinutes
        sleepNeedHours = try c.decodeIfPresent(Double.self, forKey: .sleepNeedHours) ?? d.sleepNeedHours
        maxHeartRateOverride = try c.decodeIfPresent(Double.self, forKey: .maxHeartRateOverride)
        appearance = try c.decodeIfPresent(Appearance.self, forKey: .appearance) ?? d.appearance
        reminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .reminderEnabled) ?? d.reminderEnabled
        reminderHour = try c.decodeIfPresent(Int.self, forKey: .reminderHour) ?? d.reminderHour
        reminderMinute = try c.decodeIfPresent(Int.self, forKey: .reminderMinute) ?? d.reminderMinute
        onboardingDone = try c.decodeIfPresent(Bool.self, forKey: .onboardingDone) ?? d.onboardingDone
        demoMode = try c.decodeIfPresent(Bool.self, forKey: .demoMode) ?? d.demoMode
    }
}

/// Everything the iPhone app shows. One refresh = WHOOP (via backend) + HealthKit → DayEngine.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var settings: AppSettings {
        didSet { saveSettings(oldValue: oldValue) }
    }
    @Published private(set) var snapshot: DaySnapshot
    @Published private(set) var week: [DayMetrics] = []
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var refreshing = false
    @Published private(set) var autoMaxHeartRate: Double = 190
    @Published var errorMessage: String?
    /// WHOOP could not be reached on the last refresh — shown in the dashboard's status line, never as an alert.
    @Published private(set) var whoopNotice: String?

    let whoop = WhoopClient.shared
    private let health = HealthReader.shared
    private let store = Persistence.shared
    private var refreshAgain = false
    private var observersStarted = false

    private init() {
        let saved = UserDefaults.standard.data(forKey: "appSettings").flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) }
        var initial = saved ?? AppSettings()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-RingsDemo") {
            initial.onboardingDone = true
            initial.demoMode = true
        }
        if TestHooks.uiTest {
            if TestHooks.contains("-RingsLegacySettings") {
                // Settings saved by a version that knew fewer keys: they must still load.
                initial = (try? JSONDecoder().decode(AppSettings.self, from: Data(#"{"onboardingDone":true,"sleepNeedHours":7.5}"#.utf8)))
                    ?? AppSettings()
            } else {
                initial.onboardingDone = true
            }
            initial.demoMode = !TestHooks.healthEnabled
        }
        #endif
        settings = initial
        snapshot = SnapshotStore.load() ?? .empty()
        loadWeek()
    }

    var metrics: DayMetrics { snapshot.metrics }

    var userSettings: UserSettings {
        UserSettings(maxHeartRate: settings.maxHeartRateOverride ?? autoMaxHeartRate,
                     sleepNeed: settings.sleepNeedHours * 3600,
                     mindfulGoalMinutes: settings.mindfulGoalMinutes)
    }

    // MARK: Lifecycle

    func launch() async {
        PhoneSync.shared.onWatchSessionSaved = { [weak self] in
            Task { await self?.refresh() }
        }
        PhoneSync.shared.onWorkoutEvent = { event in
            TrainingModel.shared.handle(event)
        }
        PhoneSync.shared.activate()
        TrainingModel.shared.resume()
        MeditationTimer.shared.restore()
        if settings.onboardingDone {
            // New read types (e.g. heartbeat series for breathing during practice) need a one-time prompt.
            if TestHooks.healthEnabled, !(await health.authorizationRequested()) { await requestHealthAccess() }
            startObservers()
            if !TestHooks.uiTest { await whoop.refreshStatus() }
            await refresh()
            await TrainingModel.shared.reconcile()
        }
        scheduleAppRefresh()
    }

    func finishOnboarding() async {
        settings.onboardingDone = true
        startObservers()
        await refresh()
    }

    func requestHealthAccess() async {
        do {
            try await health.requestAuthorization()
        } catch {
            errorMessage = "Не удалось запросить доступ к Здоровью: \(error.localizedDescription)"
        }
    }

    // MARK: Refresh

    /// Coalesces bursts (several HealthKit observers fire together).
    func refresh() async {
        if refreshing {
            refreshAgain = true
            return
        }
        refreshing = true
        defer { refreshing = false }
        repeat {
            refreshAgain = false
            await compute()
        } while refreshAgain
    }

    private func compute(now: Date = Date()) async {
        if settings.demoMode {
            publish(.prototype(now: now).with(appearance: settings.appearance, settings: userSettings))
            return
        }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let monthAgo = calendar.date(byAdding: .day, value: -30, to: today) ?? today

        var whoopSummary: WhoopSummary?
        do {
            whoopSummary = try await whoop.summary(from: monthAgo, to: today, calendar: calendar)
            whoopNotice = nil
        } catch {
            whoopNotice = "WHOOP НЕДОСТУПЕН · ТОЛЬКО APPLE HEALTH"
        }

        autoMaxHeartRate = whoopSummary?.maxHeartRate ?? UserSettings.estimatedMaxHeartRate(age: health.age())
        let userSettings = userSettings

        var history = await health.history(before: today, maxHeartRate: userSettings.maxHeartRate, calendar: calendar)
        if let whoopSummary {
            let past = whoopSummary.days.filter { $0.date < DayKey.string(today, calendar: calendar) }
            history.hrvRMSSD = past.compactMap { $0.recovery?.hrvRmssd }
            let whoopRHR = past.compactMap { $0.recovery?.restingHeartRate }
            if whoopRHR.count >= Baseline.minDays { history.restingHR = whoopRHR }
            history.yesterdayWhoopStrain = Self.whoopStrain(whoopSummary, dayBefore: today, calendar: calendar)
            // WHOOP first: regularity (起居有常) from WHOOP nights when there are enough of them.
            let whoopNights = past.compactMap { $0.sleep?.summary.midpoint }.sorted()
            if whoopNights.count >= SleepRegularity.minNights { history.sleepMidpoints = whoopNights }
        }

        let day = await health.healthDay(dayStart: today, now: now, calendar: calendar, excludeWhoopWorkouts: whoopSummary != nil)
        let metrics = DayEngine.compute(dayStart: today, now: now, health: day,
                                        whoop: whoopSummary?.day(DayKey.string(today, calendar: calendar)),
                                        history: history, settings: userSettings, calendar: calendar)
        store.save(metrics)
        publish(DaySnapshot(metrics: metrics, appearance: settings.appearance,
                            whoopConnected: whoopSummary != nil, settings: userSettings))

        await backfillWeek(today: today, history: history, whoop: whoopSummary, settings: userSettings, calendar: calendar)
        loadWeek()
    }

    /// Previous 6 days for the week charts. Finished days are computed once.
    private func backfillWeek(today: Date, history: MetricHistory, whoop: WhoopSummary?, settings: UserSettings, calendar: Calendar) async {
        // Oldest first, so each day can see the previous day's strain (勞則氣耗).
        for offset in stride(from: 6, through: 1, by: -1) {
            guard let dayStart = calendar.date(byAdding: .day, value: -offset, to: today),
                  let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { continue }
            if let existing = store.metrics(for: dayStart), existing.computedAt >= dayEnd { continue }
            var dayHistory = history
            dayHistory.sleepMidpoints = history.sleepMidpoints.filter { $0 < dayStart }
            let previous = calendar.date(byAdding: .day, value: -1, to: dayStart) ?? dayStart
            dayHistory.yesterdayStrainRaw = store.metrics(for: previous)?.strain.raw
            dayHistory.yesterdayWhoopStrain = whoop.flatMap { Self.whoopStrain($0, dayBefore: dayStart, calendar: calendar) }
            let day = await health.healthDay(dayStart: dayStart, now: dayEnd, calendar: calendar, excludeWhoopWorkouts: whoop != nil)
            let metrics = DayEngine.compute(dayStart: dayStart, now: dayEnd, health: day,
                                            whoop: whoop?.day(DayKey.string(dayStart, calendar: calendar)),
                                            history: dayHistory, settings: settings, calendar: calendar)
            store.save(metrics)
        }
    }

    /// WHOOP day strain of the day before `day` (勞則氣耗).
    private static func whoopStrain(_ summary: WhoopSummary, dayBefore day: Date, calendar: Calendar) -> Double? {
        guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { return nil }
        return summary.day(DayKey.string(previous, calendar: calendar))?.cycle?.strain
    }

    private func publish(_ snapshot: DaySnapshot) {
        self.snapshot = snapshot
        lastUpdated = Date()
        SnapshotStore.save(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        PhoneSync.shared.send(snapshot)
    }

    private func loadWeek() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let start = calendar.date(byAdding: .day, value: -6, to: today) ?? today
        if settings.demoMode {
            week = Self.demoWeek(today: today, current: snapshot.metrics)
        } else {
            week = store.metrics(from: start, to: today)
        }
    }

    // MARK: Actions

    func connectWhoop() async {
        do {
            try await whoop.connect()
            await refresh()
        } catch WhoopClientError.cancelled {
            // user closed the sheet
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func disconnectWhoop() async {
        do {
            try await whoop.disconnect()
            await refresh()
        } catch {
            errorMessage = "Не удалось отключить WHOOP: \(error.localizedDescription)"
        }
    }

    func addPractice(kind: PracticeKind, start: Date, minutes: Int, breathsPerMinute: Double? = nil) async {
        let end = start.addingTimeInterval(Double(minutes) * 60)
        do {
            switch kind {
            case .meditation, .breathing:
                try await health.saveMindfulSession(start: start, end: end, kind: kind, breathsPerMinute: breathsPerMinute)
            case .qigong, .taiChi, .yoga:
                try await health.savePracticeWorkout(start: start, end: end, kind: kind, breathsPerMinute: breathsPerMinute)
            }
            await refresh()
        } catch {
            errorMessage = "Не удалось записать практику в Здоровье. Проверьте доступ в Настройках → Здоровье."
        }
    }

    func rating(for day: Date) -> Int? { store.rating(for: day) }

    func setRating(_ value: Int?, for day: Date) {
        store.setRating(value, for: day)
        objectWillChange.send()
    }

    func deleteAllData() async {
        await whoop.deleteEverything()
        store.deleteAll()
        SnapshotStore.clear()
        var fresh = AppSettings()
        fresh.onboardingDone = true
        settings = fresh
        snapshot = .empty()
        week = []
        PhoneSync.shared.send(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
        await refresh()
    }

    // MARK: Settings

    private func saveSettings(oldValue: AppSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            UserDefaults.standard.set(data, forKey: "appSettings")
        }
        if settings.reminderEnabled != oldValue.reminderEnabled || settings.reminderHour != oldValue.reminderHour ||
            settings.reminderMinute != oldValue.reminderMinute {
            let s = settings
            Task { await Reminders.update(enabled: s.reminderEnabled, hour: s.reminderHour, minute: s.reminderMinute) }
        }
        let needsRecompute = settings.mindfulGoalMinutes != oldValue.mindfulGoalMinutes ||
            settings.sleepNeedHours != oldValue.sleepNeedHours ||
            settings.maxHeartRateOverride != oldValue.maxHeartRateOverride ||
            settings.demoMode != oldValue.demoMode
        if needsRecompute, settings.onboardingDone {
            Task { await refresh() }
        } else if settings.appearance != oldValue.appearance {
            publish(snapshot.with(appearance: settings.appearance, settings: snapshot.settings))
        }
    }

    // MARK: HealthKit observers & background refresh

    private func startObservers() {
        guard !observersStarted, health.isAvailable else { return }
        observersStarted = true
        let types: [(HKSampleType, HKUpdateFrequency)] = [
            (HKCategoryType(.mindfulSession), .immediate),
            (HKObjectType.workoutType(), .immediate),
            (HKCategoryType(.sleepAnalysis), .immediate),
            (HKQuantityType(.heartRateVariabilitySDNN), .hourly),
            (HKQuantityType(.restingHeartRate), .hourly),
            (HKQuantityType(.heartRate), .hourly),
        ]
        for (type, frequency) in types {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, _ in
                Task { @MainActor in
                    await AppModel.shared.refresh()
                    completion()
                }
            }
            health.store.execute(query)
            health.store.enableBackgroundDelivery(for: type, frequency: frequency) { _, _ in }
        }
    }

    func scheduleAppRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: AppConstants.backgroundRefreshTask)
        request.earliestBeginDate = Date().addingTimeInterval(60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    // MARK: Demo

    private static func demoWeek(today: Date, current: DayMetrics) -> [DayMetrics] {
        let strain = [54, 71, 38, 66, 49, 80]
        let energy = [72, 61, 84, 58, 77, 69]
        let mind = [100, 45, 75, 25, 60, 100]
        return (0..<6).compactMap { index -> DayMetrics? in
            guard let day = Calendar.current.date(byAdding: .day, value: index - 6, to: today) else { return nil }
            var m = current
            m.dayStart = day
            m.strain.score = strain[index]
            m.energy.score = energy[index]
            m.mindfulness.score = mind[index]
            m.mindfulness.minutes = mind[index] / 5
            return m
        } + [current]
    }
}

extension DaySnapshot {
    func with(appearance: Appearance, settings: UserSettings?) -> DaySnapshot {
        var copy = self
        copy.appearance = appearance
        copy.settings = settings
        return copy
    }
}
