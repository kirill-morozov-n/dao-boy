import Foundation
import HealthKit
import RingsCore
import SwiftUI
import UIKit
import UserNotifications

/// The strength log on the iPhone. The phone owns the session; the watch only mirrors it and records pulse and energy.
@MainActor
final class TrainingModel: ObservableObject {
    static let shared = TrainingModel()

    /// Finished sessions, oldest first.
    @Published private(set) var sessions: [TrainingSession] = []
    @Published private(set) var active: TrainingSession?
    /// Exercise shown on the workout screen (and on the watch).
    @Published var exerciseIndex = 0 {
        didSet { if oldValue != exerciseIndex { pushState() } }
    }
    @Published private(set) var restEndsAt: Date?
    @Published private(set) var restTotal: TimeInterval?
    @Published var settings: TrainingSettings {
        didSet {
            guard settings != oldValue, let data = try? JSONEncoder().encode(settings) else { return }
            TestHooks.defaults.set(data, forKey: Self.settingsKey)
        }
    }
    /// Shown once after a session is finished.
    @Published var justFinished: TrainingSession?
    @Published var message: String?

    let programme = Programme.seed
    let store = TrainingFileStore(directory: TestHooks.trainingDirectory ?? TrainingFileStore.defaultDirectory())
    private let health = HealthReader.shared

    private static let settingsKey = "trainingSettings"
    private static let restNotificationId = "rings.rest.end"
    /// How long the phone waits for the watch's record before writing its own.
    static let watchGrace: TimeInterval = 6 * 3600
    /// A session untouched for this long is offered for closing instead of resuming.
    static let staleAfter: TimeInterval = 6 * 3600

    private init() {
        var initial = TestHooks.defaults.data(forKey: Self.settingsKey)
            .flatMap { try? JSONDecoder().decode(TrainingSettings.self, from: $0) } ?? TrainingSettings()
        if let rest = TestHooks.restSeconds { initial.restSeconds = rest }
        settings = initial
        sessions = store.loadSessions()
        active = store.loadActive()
        if let active { exerciseIndex = active.nextOpenExercise(from: 0) ?? 0 }
    }

    // MARK: Derived

    var lastSession: TrainingSession? { sessions.last }

    var suggestedDay: TrainingDay {
        TrainingProgress.suggestedDay(today: Date(), last: lastSession?.day)
    }

    var suggestsIntro: Bool {
        TrainingProgress.shouldSuggestIntro(lastSessionEnd: lastSession?.endedAt, now: Date())
    }

    var daysSinceLastSession: Int? {
        lastSession?.endedAt.map { Int(Date().timeIntervalSince($0) / 86_400) }
    }

    var activeIsStale: Bool {
        guard let active else { return false }
        return Date().timeIntervalSince(active.lastActivityAt) > Self.staleAfter
    }

    /// The watch's workout session is recording this session.
    var watchIsRecording: Bool { active?.health == .awaitingWatch }

    func session(_ id: UUID) -> TrainingSession? {
        sessions.first { $0.id == id }
    }

    func previous(for exercise: LoggedExercise, before date: Date) -> (session: TrainingSession, exercise: LoggedExercise)? {
        TrainingProgress.last(exerciseId: exercise.exerciseId, before: date, in: sessions)
    }

    // MARK: Session

    func start(day: TrainingDay, location: TrainingLocation, intro: Bool) {
        guard active == nil else { return }
        settings.location = location
        settings.intro = intro
        let session = TrainingSession.start(day: day, location: location, intro: intro, programme: programme,
                                            history: sessions, now: Date())
        guard !session.exercises.isEmpty else { return }
        exerciseIndex = 0
        restEndsAt = nil
        restTotal = nil
        active = session
        store.saveActive(session)
        pushState()
        startWatch()
        if TestHooks.notificationsEnabled {
            Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
        }
    }

    private func mutate(_ change: (inout TrainingSession) -> Void) {
        guard var session = active else { return }
        change(&session)
        active = session
        store.saveActive(session)
        pushState()
    }

    func setValues(slotId: String, setIndex: Int, weight: Double?, reps: Int?, seconds: Int?) {
        mutate { $0.setValues(slotId: slotId, setIndex: setIndex, weight: weight, reps: reps, seconds: seconds, now: Date()) }
    }

    func toggleSet(slotId: String, setIndex: Int) {
        guard let exercise = active?.exercises.first(where: { $0.slotId == slotId }),
              exercise.sets.indices.contains(setIndex) else { return }
        if exercise.sets[setIndex].done {
            mutate { $0.setDone(slotId: slotId, setIndex: setIndex, done: false, at: Date()) }
        } else {
            completeSet(slotId: slotId, setIndex: setIndex, at: Date())
        }
    }

    private func completeSet(slotId: String, setIndex: Int, at date: Date) {
        guard var session = active, session.setDone(slotId: slotId, setIndex: setIndex, at: date) else {
            pushState() // the watch repeated a tick we already have: answer with the current state
            return
        }
        active = session
        store.saveActive(session)
        if session.setCount > session.doneSetCount {
            beginRest(TimeInterval(settings.restSeconds))
        } else {
            clearRest()
        }
        // Exercise complete: show the next open one during the rest (the watch follows the phone's screen).
        if let index = session.exercises.firstIndex(where: { $0.slotId == slotId }), session.exercises[index].isComplete,
           let next = session.nextOpenExercise(from: index + 1) {
            exerciseIndex = next
        }
        pushState()
    }

    func addSet(slotId: String) { mutate { $0.addSet(slotId: slotId, now: Date()) } }
    func removeLastSet(slotId: String) { mutate { $0.removeLastSet(slotId: slotId, now: Date()) } }
    func setNote(slotId: String, note: String?) { mutate { $0.setNote(slotId: slotId, note: note, now: Date()) } }

    func showExercise(_ index: Int) {
        guard let active, active.exercises.indices.contains(index) else { return }
        exerciseIndex = index
    }

    // MARK: Rest

    private var restTask: Task<Void, Never>?

    private func beginRest(_ seconds: TimeInterval) {
        restTotal = seconds
        restEndsAt = Date().addingTimeInterval(seconds)
        scheduleRestNotification()
        watchRest()
    }

    /// Ends the rest on time while the app is open: a tap on the wrist of the phone, then the panel disappears.
    private func watchRest() {
        restTask?.cancel()
        restTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let end = self.restEndsAt else { return }
                let left = end.timeIntervalSinceNow
                if left <= 0 {
                    self.restEndsAt = nil
                    self.restTotal = nil
                    if UIApplication.shared.applicationState == .active {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                    self.pushState()
                    return
                }
                try? await Task.sleep(nanoseconds: UInt64(min(left, 1) * 1_000_000_000))
            }
        }
    }

    private func clearRest() {
        restTask?.cancel()
        restEndsAt = nil
        restTotal = nil
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.restNotificationId])
    }

    func adjustRest(by seconds: TimeInterval) {
        guard let end = restEndsAt, end > Date() else { return }
        let adjusted = max(Date(), end.addingTimeInterval(seconds))
        restEndsAt = adjusted
        restTotal = max((restTotal ?? 0) + seconds, adjusted.timeIntervalSinceNow)
        scheduleRestNotification()
        watchRest()
        pushState()
    }

    func skipRest() {
        clearRest()
        pushState()
    }

    private func scheduleRestNotification() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.restNotificationId])
        guard TestHooks.notificationsEnabled, let end = restEndsAt, end.timeIntervalSinceNow > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Отдых окончен"
        if let session = active, session.exercises.indices.contains(exerciseIndex) {
            content.body = session.exercises[exerciseIndex].name
        }
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: end.timeIntervalSinceNow, repeats: false)
        center.add(UNNotificationRequest(identifier: Self.restNotificationId, content: content, trigger: trigger))
    }

    // MARK: Finish

    func finish(at date: Date = Date()) {
        guard var session = active else { return }
        clearRest()
        guard session.doneSetCount > 0 else {
            discard()
            return
        }
        // «Завершить» long after the last set (a forgotten session) should not stretch the workout to now.
        let end = date.timeIntervalSince(session.lastActivityAt) > 30 * 60 ? session.lastActivityAt : date
        let recordedByWatch = session.health == .awaitingWatch
        session.finish(at: end)
        session.health = recordedByWatch ? .awaitingWatch : .none
        active = nil
        store.saveActive(nil)
        LiveActivities.shared.syncWorkout(nil)
        upsert(session)
        justFinished = session
        if TestHooks.watchEnabled {
            PhoneSync.shared.sendWorkout(.make(session: session, exerciseIndex: exerciseIndex, restEndsAt: nil, restTotal: nil, phase: .finished))
        }
        if !recordedByWatch {
            Task { await writeToHealth(session.id) }
        }
    }

    func discard() {
        guard let session = active else { return }
        clearRest()
        active = nil
        store.saveActive(nil)
        LiveActivities.shared.syncWorkout(nil)
        if TestHooks.watchEnabled {
            PhoneSync.shared.sendWorkout(.make(session: session, exerciseIndex: exerciseIndex, restEndsAt: nil, restTotal: nil, phase: .discarded))
        }
    }

    private func upsert(_ session: TrainingSession) {
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.append(session)
            sessions.sort { $0.startedAt < $1.startedAt }
        }
        do {
            try store.save(session)
        } catch {
            message = "Не удалось сохранить тренировку на диск: \(error.localizedDescription)"
        }
        if justFinished?.id == session.id { justFinished = session }
    }

    func deleteSession(_ id: UUID) {
        sessions.removeAll { $0.id == id }
        store.delete(id)
        guard TestHooks.healthEnabled else { return }
        Task {
            await health.deleteOwnStrengthWorkout(sessionId: id)
            await AppModel.shared.refresh()
        }
    }

    /// Removes the whole log from the phone. Records already in Apple Health stay there.
    func deleteLog() {
        discard()
        sessions = []
        store.deleteAll()
    }

    // MARK: Apple Health

    /// The iPhone's own record — only when the watch did not record the session.
    func writeToHealth(_ id: UUID) async {
        guard TestHooks.healthEnabled else { return }
        guard var session = session(id), let end = session.endedAt else { return }
        if let recorded = await health.watchRecording(sessionId: id) {
            apply(recorded, to: &session)
            upsert(session)
            return
        }
        let mass = await health.latestBodyMass()
        let kcal = HealthWrite.estimatedKcal(met: session.location.met, bodyMassKg: mass, duration: session.duration)
        do {
            try await health.saveStrengthWorkout(sessionId: id, start: session.startedAt, end: end, detail: session.title, kcal: kcal)
            session.health = .savedByPhone
            session.kcal = kcal
        } catch {
            session.health = .failed
            message = "Тренировка сохранена в журнале, но не записалась в Здоровье: \(error.localizedDescription)"
        }
        upsert(session)
        await AppModel.shared.refresh()
    }

    private func apply(_ recorded: (kcal: Double?, averageHeartRate: Double?, maxHeartRate: Double?), to session: inout TrainingSession) {
        session.health = .savedByWatch
        session.kcal = recorded.kcal ?? session.kcal
        session.averageHeartRate = recorded.averageHeartRate ?? session.averageHeartRate
        session.maxHeartRate = recorded.maxHeartRate ?? session.maxHeartRate
    }

    /// Run when the app comes to the front: settles sessions whose Apple Health record is still open,
    /// so that every session ends up with exactly one workout.
    func reconcile() async {
        guard TestHooks.healthEnabled else { return }
        for session in sessions where session.endedAt != nil {
            switch session.health {
            case .awaitingWatch:
                if let recorded = await health.watchRecording(sessionId: session.id) {
                    var updated = session
                    apply(recorded, to: &updated)
                    upsert(updated)
                } else if let end = session.endedAt, Date().timeIntervalSince(end) > Self.watchGrace {
                    await writeToHealth(session.id)
                }
            case .savedByPhone:
                // The watch's record turned up after all: keep it (it has the pulse) and drop ours.
                guard let end = session.endedAt, Date().timeIntervalSince(end) < 7 * 86_400,
                      let recorded = await health.watchRecording(sessionId: session.id) else { continue }
                await health.deleteOwnStrengthWorkout(sessionId: session.id)
                var updated = session
                apply(recorded, to: &updated)
                upsert(updated)
            case .none:
                await writeToHealth(session.id)
            case .savedByWatch, .failed:
                continue
            }
        }
    }

    // MARK: Watch

    /// At launch: a session that survived a restart is shown on the watch again.
    func resume() {
        pushState()
    }

    private var liveState: LiveWorkoutState? {
        active.map {
            LiveWorkoutState.make(session: $0, exerciseIndex: exerciseIndex, restEndsAt: restEndsAt,
                                  restTotal: restTotal, restSeconds: settings.restSeconds)
        }
    }

    /// Every change of the running session goes through here: to the Lock Screen and to the watch.
    private func pushState() {
        let state = liveState
        LiveActivities.shared.syncWorkout(state)
        guard TestHooks.watchEnabled, let state else { return }
        PhoneSync.shared.sendWorkout(state)
    }

    /// With the app in front: a Live Activity can only be started then, so catch up on one a background launch missed.
    func syncLiveActivity() {
        LiveActivities.shared.syncWorkout(liveState)
    }

    /// Wakes the watch app into a workout session so it records pulse and energy.
    private func startWatch() {
        guard TestHooks.watchEnabled, HKHealthStore.isHealthDataAvailable(), PhoneSync.shared.watchAppInstalled else { return }
        health.store.startWatchApp(with: HealthReader.strengthConfiguration()) { _, _ in }
    }

    func handle(_ event: WatchWorkoutEvent) {
        switch event {
        case .setDone(let id, let slotId, let setIndex, let at):
            guard active?.id == id else { return }
            // The watch always works on the exercise the phone shows; follow it if the phone moved meanwhile.
            completeSet(slotId: slotId, setIndex: setIndex, at: min(at, Date()))
        case .skipRest(let id):
            guard active?.id == id else { return }
            skipRest()
        case .recording(let id, _):
            guard active?.id == id, active?.health != .awaitingWatch else { return }
            mutate { $0.health = .awaitingWatch }
        case .saved(let id, let kcal, let averageHeartRate, let maxHeartRate):
            guard var session = session(id) else { return }
            let hadOwnRecord = session.health == .savedByPhone
            apply((kcal, averageHeartRate, maxHeartRate), to: &session)
            upsert(session)
            Task {
                if hadOwnRecord { await health.deleteOwnStrengthWorkout(sessionId: id) }
                await AppModel.shared.refresh()
            }
        case .failed(let id, _):
            if active?.id == id {
                mutate { $0.health = .none }
            } else if session(id)?.health == .awaitingWatch {
                Task { await writeToHealth(id) }
            }
        case .endedOnWatch(let id, let at):
            guard active?.id == id else { return }
            finish(at: min(at, Date()))
        }
    }
}
