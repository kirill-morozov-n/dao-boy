import Foundation
import RingsCore
import WatchConnectivity

/// Receives the day snapshot and the running strength session from the iPhone; reports back what happens on the watch.
final class WatchSync: NSObject, WCSessionDelegate {
    static let shared = WatchSync()

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Asks the iPhone for its latest snapshot (wakes the phone app in the background).
    /// Covers the first launch after install, when the phone's earlier pushes were skipped.
    func requestSnapshot() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(["event": "requestSnapshot"], replyHandler: { [weak self] reply in
            self?.handle(reply)
        }, errorHandler: nil)
    }

    func notifySessionSaved() {
        deliver(["event": "sessionSaved"])
    }

    /// Workout events must not get lost: a message when the phone is in reach, otherwise (or when the message
    /// fails) a queued transfer that arrives once the connection is back. The phone applies them idempotently.
    func send(_ event: WatchWorkoutEvent) {
        guard let data = SyncKeys.encode(event) else { return }
        deliver([SyncKeys.workoutEvent: data])
    }

    private func deliver(_ message: [String: Any]) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil) { _ in
                session.transferUserInfo(message)
            }
        } else {
            session.transferUserInfo(message)
        }
    }

    private func handle(_ payload: [String: Any]) {
        if let snapshot = SyncKeys.decode(DaySnapshot.self, from: payload[SyncKeys.snapshot]) {
            Task { @MainActor in WatchModel.shared.receive(snapshot) }
        }
        if let state = SyncKeys.decode(LiveWorkoutState.self, from: payload[SyncKeys.workout]) {
            Task { @MainActor in WorkoutRecorder.shared.receive(state) }
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        if !session.receivedApplicationContext.isEmpty { handle(session.receivedApplicationContext) }
        requestSnapshot()
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { requestSnapshot() }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        handle(applicationContext)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }
}
