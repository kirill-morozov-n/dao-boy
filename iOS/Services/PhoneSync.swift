import Foundation
import RingsCore
import WatchConnectivity

/// Pushes the day snapshot and the running strength session to the watch; listens for what the watch reports back.
final class PhoneSync: NSObject, WCSessionDelegate {
    static let shared = PhoneSync()

    var onWatchSessionSaved: (() -> Void)?
    var onWorkoutEvent: ((WatchWorkoutEvent) -> Void)?

    // Everything below is touched from the main thread and from WatchConnectivity's delegate queue.
    private let lock = NSLock()
    private var lastComplicationPush: Date = .distantPast
    private var needsPush = false
    private var latest: DaySnapshot?
    private var workout: LiveWorkoutState?

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    private var latestSnapshot: DaySnapshot? {
        locked { latest } ?? SnapshotStore.load()
    }

    var watchAppInstalled: Bool {
        guard WCSession.isSupported() else { return false }
        let session = WCSession.default
        return session.activationState == .activated && session.isPaired && session.isWatchAppInstalled
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ snapshot: DaySnapshot) {
        locked { latest = snapshot }
        pushContext(complication: true)
    }

    /// The watch shows this state; a finished or discarded state tells it to close its workout session.
    func sendWorkout(_ state: LiveWorkoutState) {
        locked { workout = state }
        pushContext(complication: false)
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isReachable, let data = SyncKeys.encode(state) else { return }
        // The context is "latest wins" and may lag; a message gets there right away while the watch app is running.
        WCSession.default.sendMessage([SyncKeys.workout: data], replyHandler: nil, errorHandler: nil)
    }

    /// The application context is replaced as a whole, so it always carries both the day and the workout.
    private func context() -> [String: Any] {
        var context: [String: Any] = [:]
        if let snapshot = latestSnapshot, let data = SyncKeys.encode(snapshot) { context[SyncKeys.snapshot] = data }
        if let state = locked({ workout }), let data = SyncKeys.encode(state) { context[SyncKeys.workout] = data }
        return context
    }

    private func pushContext(complication: Bool) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            locked { needsPush = true }
            return
        }
        guard session.isPaired, session.isWatchAppInstalled else { return }
        let context = context()
        guard !context.isEmpty else { return }
        try? session.updateApplicationContext(context)
        // Wakes the watch to refresh complications; budget is ~50 per day.
        guard complication, session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 0,
              let data = context[SyncKeys.snapshot] else { return }
        let due = locked { () -> Bool in
            guard Date().timeIntervalSince(lastComplicationPush) > 30 * 60 else { return false }
            lastComplicationPush = Date()
            return true
        }
        if due { session.transferCurrentComplicationUserInfo([SyncKeys.snapshot: data]) }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let pending = locked { () -> Bool in
            defer { needsPush = false }
            return needsPush
        }
        if activationState == .activated, pending { pushContext(complication: true) }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate() // switching between paired watches
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }

    /// The watch app asks for data when it starts (e.g. right after it was installed).
    func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        guard message["event"] as? String == "requestSnapshot" else {
            handle(message)
            replyHandler([:])
            return
        }
        replyHandler(context())
    }

    /// Watch app installed (or another watch paired) after the last push — send everything again.
    func sessionWatchStateDidChange(_ session: WCSession) {
        pushContext(complication: false)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo)
    }

    private func handle(_ payload: [String: Any]) {
        if payload["event"] as? String == "sessionSaved" {
            DispatchQueue.main.async { self.onWatchSessionSaved?() }
        }
        if let event = SyncKeys.decode(WatchWorkoutEvent.self, from: payload[SyncKeys.workoutEvent]) {
            DispatchQueue.main.async { self.onWorkoutEvent?(event) }
        }
    }
}
