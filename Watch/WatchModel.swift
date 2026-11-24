import Foundation
import RingsCore
import SwiftUI
import WatchKit
import WidgetKit

/// State of the watch app: latest snapshot from the iPhone, local mindfulness, breathing session.
@MainActor
final class WatchModel: ObservableObject {
    static let shared = WatchModel()

    @Published private(set) var snapshot: DaySnapshot
    @Published private(set) var sessionStart: Date?
    /// Running meditation timer (no breathing guide), and the minutes of the one that just ended.
    @Published private(set) var meditation: MeditationRun?
    @Published private(set) var meditationFinishedMinutes: Int?
    private var meditationTask: Task<Void, Never>?
    private let meditationKey = "watchMeditationRun"
    /// Session clock, ticks every 100 ms like the prototype's setInterval.
    @Published private(set) var tick = Date()

    private let health = HealthReader.shared
    private let localSessionsKey = "localPractices"
    private let phoneSnapshotKey = "phoneSnapshot"
    /// Last snapshot actually received from the iPhone. Kept apart from `snapshot`, which also holds
    /// what the watch computed itself — otherwise a local result (or the empty placeholder) would
    /// pass for fresh phone data and freeze the rings for 6 hours.
    private var phoneSnapshot: DaySnapshot?
    private var phaseTimer: Timer?
    private var lastInhale: Bool?
    private let runtime = MindfulRuntime()

    var settings: UserSettings { phoneSnapshot?.settings ?? snapshot.settings ?? .default }
    var metrics: DayMetrics { snapshot.metrics }
    var isRunning: Bool { sessionStart != nil }

    /// DEBUG: launch with `-RingsDemo` to show the prototype's exact values (screenshots, design check).
    let demo: Bool = {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("-RingsDemo")
        #else
        return false
        #endif
    }()

    private init() {
        _ = TestHooks.watchReset
        snapshot = SnapshotStore.load() ?? .empty()
        phoneSnapshot = SnapshotStore.defaults.data(forKey: phoneSnapshotKey)
            .flatMap { try? JSONDecoder.rings.decode(DaySnapshot.self, from: $0) }
        if demo { snapshot = .prototype() }
        runtime.onEnd = { [weak self] in
            Task { @MainActor in await self?.runtimeEnded() }
        }
    }

    /// watchOS ends an extended session after about an hour (or when another app takes over). Whatever was
    /// running is closed and saved then — it used to keep "running" on screen for hours.
    private func runtimeEnded() async {
        if sessionStart != nil { await finishSession() }
        if meditation != nil { await finishMeditation(completed: false) }
    }

    // MARK: Meditation timer

    func startMeditation(minutes: Int) {
        guard meditation == nil, sessionStart == nil else { return }
        let run = TestHooks.shortened(MeditationRun(start: Date(), minutes: min(max(minutes, 1), 60)))
        meditation = run
        meditationFinishedMinutes = nil
        if let data = try? JSONEncoder.rings.encode(run) { SnapshotStore.defaults.set(data, forKey: meditationKey) }
        runtime.start()
        WKInterfaceDevice.current().play(.start)
        watchMeditation(run)
    }

    private func watchMeditation(_ run: MeditationRun) {
        meditationTask?.cancel()
        meditationTask = Task { [weak self] in
            let wait = run.remaining(now: Date())
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            await self?.finishMeditation(completed: true)
        }
    }

    /// `completed` — the time ran out (taps on the wrist); otherwise it was stopped early.
    func finishMeditation(completed: Bool) async {
        guard let run = meditation else { return }
        let now = Date()
        meditation = nil
        meditationTask?.cancel()
        SnapshotStore.defaults.removeObject(forKey: meditationKey)
        if completed {
            WKInterfaceDevice.current().play(.notification)
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            WKInterfaceDevice.current().play(.success)
        } else {
            WKInterfaceDevice.current().play(.stop)
        }
        runtime.stop()
        guard let end = completed ? min(run.plannedEnd, now) : run.recordedEnd(stoppedAt: now) else { return }
        let practice = PracticeInterval(start: run.start, end: end, kind: .meditation)
        saveLocal(practice)
        try? await health.saveMindfulSession(start: run.start, end: end, kind: .meditation, syncId: run.id)
        meditationFinishedMinutes = max(1, Int((end.timeIntervalSince(run.start) / 60).rounded()))
        await refresh()
        WatchSync.shared.notifySessionSaved()
    }

    /// The app was closed while the timer ran: pick it up, or record it if its time has passed.
    private func restoreMeditation() async {
        guard meditation == nil, let data = SnapshotStore.defaults.data(forKey: meditationKey),
              let run = try? JSONDecoder.rings.decode(MeditationRun.self, from: data) else { return }
        meditation = run
        if run.isOver(now: Date()) {
            await finishMeditation(completed: true)
        } else {
            runtime.start()
            watchMeditation(run)
        }
    }

    // MARK: Loading

    func start() async {
        WatchSync.shared.requestSnapshot()
        await restoreMeditation()
        if !TestHooks.uiTest, !(await health.authorizationRequested()) {
            try? await health.requestAuthorization()
        }
        await refresh()
    }

    /// Recomputes what the watch can compute itself. Mindfulness is always local, so a session
    /// shows up in the ring the moment it ends; Strain/Energy come from the phone while fresh.
    func refresh(now: Date = Date()) async {
        if demo {
            apply(.prototype(now: now))
            return
        }
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: now)
        let day = await health.healthDay(dayStart: dayStart, now: now)
        let phone = phoneSnapshot.flatMap { $0.isCurrent(now: now, calendar: calendar) ? $0 : nil }
        var next = phoneSnapshot ?? snapshot
        if let phone {
            next.metrics = phone.metrics
        } else if health.isAvailable {
            let history = await health.history(before: dayStart, maxHeartRate: settings.maxHeartRate)
            next.metrics = DayEngine.compute(dayStart: dayStart, now: now, health: day, whoop: nil,
                                             history: history, settings: settings)
        }
        next.metrics.mindfulness = mindfulness(healthPractices: day.practices, dayStart: dayStart, now: now,
                                               phoneResult: phone?.metrics.mindfulness)
        apply(next)
    }

    /// Snapshot pushed by (or requested from) the iPhone over WatchConnectivity.
    func receive(_ incoming: DaySnapshot) {
        if demo { return }
        phoneSnapshot = incoming
        if let data = try? JSONEncoder.rings.encode(incoming) {
            SnapshotStore.defaults.set(data, forKey: phoneSnapshotKey)
        }
        var next = incoming
        if Calendar.current.isDate(incoming.metrics.dayStart, inSameDayAs: snapshot.metrics.dayStart),
           snapshot.metrics.mindfulness.minutes > incoming.metrics.mindfulness.minutes {
            // the watch may already know about a session the phone has not synced yet
            next.metrics.mindfulness = snapshot.metrics.mindfulness
        }
        apply(next)
    }

    private func apply(_ next: DaySnapshot) {
        snapshot = next
        SnapshotStore.save(next)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func mindfulness(healthPractices: [PracticeInterval], dayStart: Date, now: Date,
                             phoneResult: MindfulnessResult?) -> MindfulnessResult {
        let dayEnd = Calendar.current.date(byAdding: .day, value: 1, to: dayStart) ?? now
        // sessions recorded here but not (yet) visible in HealthKit
        let pending = localPractices().filter { local in
            local.start >= dayStart && local.start < dayEnd &&
                !healthPractices.contains { abs($0.start.timeIntervalSince(local.start)) < 2 }
        }
        let local = MindfulnessScorer.compute(intervals: healthPractices + pending, goalMinutes: settings.mindfulGoalMinutes)
        // The phone also knows WHOOP practices and their pulse; prefer it unless the watch has more minutes.
        if let phoneResult, phoneResult.minutes >= local.minutes { return phoneResult }
        return local
    }

    // MARK: Breathing session (screen 04)

    func startSession() {
        guard sessionStart == nil, meditation == nil else { return }
        sessionStart = Date()
        lastInhale = nil
        runtime.start()
        WKInterfaceDevice.current().play(.start)
        phaseTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            Task { @MainActor in WatchModel.shared.tickPhase() }
        }
    }

    func finishSession() async {
        guard let start = sessionStart else { return }
        let end = Date()
        sessionStart = nil
        phaseTimer?.invalidate()
        phaseTimer = nil
        runtime.stop()
        WKInterfaceDevice.current().play(.stop)

        // The guide paces the breath (Breathing: 4 s in + 6 s out), so the breathing rate is known exactly.
        let pace = 60 / Breathing.cycle
        let practice = PracticeInterval(start: start, end: end, kind: .meditation, breathsPerMinute: pace)
        saveLocal(practice)
        do {
            try await health.saveMindfulSession(start: start, end: end, kind: .meditation, breathsPerMinute: pace)
        } catch {
            // kept locally; counted in the ring anyway
        }
        await refresh()
        WatchSync.shared.notifySessionSaved()
    }

    func elapsed(at date: Date) -> TimeInterval {
        guard let sessionStart else { return 0 }
        return max(0, date.timeIntervalSince(sessionStart))
    }

    private func tickPhase() {
        tick = Date()
        let state = Breathing.state(elapsed: elapsed(at: tick))
        if let lastInhale, lastInhale != state.isInhale {
            WKInterfaceDevice.current().play(state.isInhale ? .directionUp : .directionDown)
        }
        lastInhale = state.isInhale
    }

    // MARK: Local sessions (today only)

    private func localPractices() -> [PracticeInterval] {
        guard let data = SnapshotStore.defaults.data(forKey: localSessionsKey),
              let list = try? JSONDecoder.rings.decode([PracticeInterval].self, from: data) else { return [] }
        return list
    }

    private func saveLocal(_ practice: PracticeInterval) {
        let dayStart = Calendar.current.startOfDay(for: Date())
        let list = localPractices().filter { $0.start >= dayStart } + [practice]
        if let data = try? JSONEncoder.rings.encode(list) {
            SnapshotStore.defaults.set(data, forKey: localSessionsKey)
        }
    }

    // MARK: Background refresh

    func scheduleBackgroundRefresh() {
        let date = Date().addingTimeInterval(45 * 60)
        WKApplication.shared().scheduleBackgroundRefresh(withPreferredDate: date, userInfo: nil) { _ in }
    }
}

/// Keeps the app running with the screen down during a breathing session or a meditation timer.
final class MindfulRuntime: NSObject, WKExtendedRuntimeSessionDelegate {
    private var session: WKExtendedRuntimeSession?
    /// The system ended the session (time limit, error) — not called for our own `stop()`.
    var onEnd: (() -> Void)?

    func start() {
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        session.start()
        self.session = session
    }

    func stop() {
        let current = session
        session = nil
        current?.invalidate()
    }

    func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: Error?) {
        guard extendedRuntimeSession === session else { return } // our own stop()
        session = nil
        // Only running out of time ends what is on screen. A session the system refused to start (or dropped
        // with an error) just means no background time: the timer itself goes on while the app is open.
        if reason == .expired { onEnd?() }
    }

    func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}

    func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        guard extendedRuntimeSession === session else { return }
        onEnd?()
    }
}
