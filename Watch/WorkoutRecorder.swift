import Foundation
import HealthKit
import RingsCore
import WatchKit

/// The watch's side of a strength session: it mirrors what the iPhone shows and, while the session runs,
/// keeps a workout session open so Apple Watch measures pulse and energy. The workout it saves is the one
/// record of the session in Apple Health — the phone writes its own only when the watch took no part.
@MainActor
final class WorkoutRecorder: NSObject, ObservableObject {
    static let shared = WorkoutRecorder()

    @Published private(set) var state: LiveWorkoutState?
    @Published private(set) var heartRate: Double?
    @Published private(set) var kcal: Double?
    @Published private(set) var recording = false

    private let health = HealthReader.shared
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var recordingSince: Date?
    /// Session the running workout session belongs to (survives a relaunch for recovery).
    private var recordingId: UUID?
    private var announcedId: UUID?
    private var endRequested: (id: UUID, title: String, end: Date)?
    private var discardRequested = false
    private var lastStateAt = Date()
    private var restTask: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?

    private static let stateKey = "liveWorkoutState"
    private static let recordingIdKey = "liveWorkoutRecordingId"
    /// A session the phone has not mentioned for this long is closed by the watch itself.
    private static let orphanAfter: TimeInterval = 3 * 3600

    var isActive: Bool { state?.phase == .active }

    private override init() {
        super.init()
        _ = TestHooks.watchReset
        if let fixture = TestHooks.workoutFixture {
            state = fixture
            return
        }
        state = SnapshotStore.defaults.data(forKey: Self.stateKey)
            .flatMap { try? JSONDecoder.rings.decode(LiveWorkoutState.self, from: $0) }
        recordingId = SnapshotStore.defaults.string(forKey: Self.recordingIdKey).flatMap(UUID.init(uuidString:))
        // A session left over from days ago is not worth showing.
        if let state, state.phase == .active, Date().timeIntervalSince(state.startedAt) > 12 * 3600 { self.state = nil }
    }

    // MARK: State from the phone

    func receive(_ incoming: LiveWorkoutState) {
        guard incoming.supersedes(state) else { return }
        let previous = state
        store(incoming)
        lastStateAt = Date()
        switch incoming.phase {
        case .active:
            if previous?.sessionId != incoming.sessionId { heartRate = nil; kcal = nil }
            if session == nil {
                begin(for: incoming.sessionId)
            } else {
                announce()
            }
            scheduleRestHaptic()
        case .finished:
            restTask?.cancel()
            finish(id: incoming.sessionId, title: incoming.title, end: incoming.endedAt ?? Date())
        case .discarded:
            restTask?.cancel()
            discard()
        }
    }

    private func store(_ next: LiveWorkoutState?) {
        state = next
        if let next, let data = try? JSONEncoder.rings.encode(next) {
            SnapshotStore.defaults.set(data, forKey: Self.stateKey)
        } else {
            SnapshotStore.defaults.removeObject(forKey: Self.stateKey)
        }
    }

    // MARK: Actions on the watch

    /// «✓ ПОДХОД ГОТОВ»: shown at once, confirmed by the phone when it answers (or later, when it is back in range).
    func tickSet() {
        guard let current = state, current.phase == .active, current.setIndex < current.setCount else { return }
        let now = Date()
        WatchSync.shared.send(.setDone(sessionId: current.sessionId, slotId: current.slotId, setIndex: current.setIndex, at: now))
        store(current.tickedLocally(at: now))
        WKInterfaceDevice.current().play(.success)
        scheduleRestHaptic()
    }

    func skipRest() {
        guard var current = state, current.phase == .active else { return }
        WatchSync.shared.send(.skipRest(sessionId: current.sessionId))
        current.restEndsAt = nil
        current.restTotal = nil
        store(current)
        restTask?.cancel()
    }

    /// «■ ЗАВЕРШИТЬ» on the watch: closes the session here and tells the phone to do the same.
    func endFromWatch() {
        guard var current = state, current.phase == .active else { return }
        let now = Date()
        WatchSync.shared.send(.endedOnWatch(sessionId: current.sessionId, at: now))
        current.phase = .finished
        current.endedAt = now
        current.restEndsAt = nil
        store(current)
        restTask?.cancel()
        finish(id: current.sessionId, title: current.title, end: now)
    }

    private func scheduleRestHaptic() {
        restTask?.cancel()
        guard let end = state?.restEndsAt, end > Date() else { return }
        restTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(end.timeIntervalSinceNow, 0) * 1_000_000_000))
            guard !Task.isCancelled, let self, self.state?.restEndsAt == end else { return }
            WKInterfaceDevice.current().play(.notification)
            var current = self.state
            current?.restEndsAt = nil
            current?.restTotal = nil
            self.store(current)
        }
    }

    // MARK: Workout session

    /// The iPhone launched the watch app for a workout (`startWatchApp`).
    func launched(with configuration: HKWorkoutConfiguration) {
        guard session == nil else { return }
        begin(for: state?.phase == .active ? state?.sessionId : nil)
    }

    private func begin(for id: UUID?) {
        guard session == nil, health.isAvailable else { return }
        do {
            let session = try HKWorkoutSession(healthStore: health.store, configuration: HealthReader.strengthConfiguration())
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: health.store,
                                                         workoutConfiguration: HealthReader.strengthConfiguration())
            attach(session, builder)
            let start = Date()
            recordingSince = start
            setRecordingId(id)
            session.startActivity(with: start)
            builder.beginCollection(withStart: start) { [weak self] success, error in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if success {
                        self.recording = true
                        self.announce()
                        self.startWatchdog()
                    } else {
                        self.fail(error?.localizedDescription ?? "не удалось начать запись")
                    }
                }
            }
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func attach(_ session: HKWorkoutSession, _ builder: HKLiveWorkoutBuilder) {
        session.delegate = self
        builder.delegate = self
        self.session = session
        self.builder = builder
    }

    private func setRecordingId(_ id: UUID?) {
        recordingId = id
        if let id {
            SnapshotStore.defaults.set(id.uuidString, forKey: Self.recordingIdKey)
        } else {
            SnapshotStore.defaults.removeObject(forKey: Self.recordingIdKey)
        }
    }

    /// Tells the phone (once per session) that the watch is recording, so it does not write its own workout.
    private func announce() {
        guard recording, let current = state, current.phase == .active else { return }
        if recordingId != current.sessionId { setRecordingId(current.sessionId) }
        guard announcedId != current.sessionId else { return }
        announcedId = current.sessionId
        WatchSync.shared.send(.recording(sessionId: current.sessionId, since: recordingSince ?? Date()))
    }

    private func fail(_ reason: String) {
        if let id = state?.sessionId ?? recordingId {
            WatchSync.shared.send(.failed(sessionId: id, reason: reason))
        }
        reset()
    }

    private func reset() {
        session = nil
        builder = nil
        recording = false
        recordingSince = nil
        endRequested = nil
        discardRequested = false
        announcedId = nil
        setRecordingId(nil)
        watchdog?.cancel()
    }

    private func finish(id: UUID, title: String, end: Date) {
        guard let session else {
            // Nothing was recorded here (the watch app was not running): the phone writes the workout itself.
            if recordingId == nil { WatchSync.shared.send(.failed(sessionId: id, reason: "часы не записывали тренировку")) }
            return
        }
        guard endRequested == nil else { return }
        endRequested = (id, title, end)
        if session.state == .ended {
            save(endedAt: Date())
        } else {
            session.end()
        }
    }

    private func discard() {
        guard let session, let builder else {
            reset()
            return
        }
        // Order matters: ending the session first would still save the workout.
        discardRequested = true
        builder.discardWorkout()
        session.end()
        reset()
    }

    /// Called when the workout session has ended: closes the collection and saves the workout.
    private func save(endedAt sessionEnd: Date) {
        guard let builder, let request = endRequested else { return }
        // A session closed late (forgotten on the phone) ends at its last set, not when the button was pressed.
        let start = builder.startDate ?? recordingSince ?? sessionEnd
        let end = min(sessionEnd, max(request.end, start.addingTimeInterval(1)))
        let metadata = HealthReader.strengthMetadata(sessionId: request.id, detail: request.title, version: 2)
        Task { [weak self] in
            do {
                try await builder.addMetadata(metadata)
                do {
                    try await builder.endCollection(at: end)
                } catch {
                    try await builder.endCollection(at: sessionEnd)
                }
                let workout = try await builder.finishWorkout()
                let pulse = workout?.statistics(for: HKQuantityType(.heartRate))
                let unit = HKUnit.count().unitDivided(by: .minute())
                let energy = workout?.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
                WatchSync.shared.send(.saved(sessionId: request.id, kcal: energy,
                                             averageHeartRate: pulse?.averageQuantity()?.doubleValue(for: unit),
                                             maxHeartRate: pulse?.maximumQuantity()?.doubleValue(for: unit)))
                WKInterfaceDevice.current().play(.stop)
            } catch {
                WatchSync.shared.send(.failed(sessionId: request.id, reason: error.localizedDescription))
            }
            self?.reset()
        }
    }

    /// After a crash or a reboot watchOS relaunches the app to pick the running workout session up again.
    func recover() {
        health.store.recoverActiveWorkoutSession { [weak self] session, _ in
            Task { @MainActor [weak self] in
                guard let self, let session, self.session == nil else { return }
                self.attach(session, session.associatedWorkoutBuilder())
                self.recording = true
                self.recordingSince = session.startDate
                self.startWatchdog()
                self.announce()
            }
        }
    }

    private func startWatchdog() {
        watchdog?.cancel()
        lastStateAt = Date()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
                guard let self, self.session != nil else { return }
                guard Date().timeIntervalSince(self.lastStateAt) > Self.orphanAfter else { continue }
                if self.isActive {
                    self.endFromWatch()
                } else {
                    self.discard()
                }
                return
            }
        }
    }
}

extension WorkoutRecorder: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        guard toState == .ended else { return }
        Task { @MainActor in
            guard self.session === workoutSession, !self.discardRequested else { return }
            self.save(endedAt: date)
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in
            guard self.session === workoutSession else { return }
            self.fail(error.localizedDescription)
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let pulse = workoutBuilder.statistics(for: HKQuantityType(.heartRate))?
            .mostRecentQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        let energy = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?
            .sumQuantity()?.doubleValue(for: .kilocalorie())
        Task { @MainActor in
            if let pulse { self.heartRate = pulse }
            if let energy { self.kcal = energy }
        }
    }
}

/// Entry points watchOS calls for workouts.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in WorkoutRecorder.shared.launched(with: workoutConfiguration) }
    }

    func handleActiveWorkoutRecovery() {
        Task { @MainActor in WorkoutRecorder.shared.recover() }
    }
}
