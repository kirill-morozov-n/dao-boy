import ActivityKit
import Foundation
import RingsCore

/// The meditation timer and the strength session as Live Activities (Lock Screen and Dynamic Island).
///
/// Each `sync…` call is told the state the app is in and makes the system match it: it starts the activity that is
/// missing, updates the one that is there and ends any left over (from a crash, a force quit, an earlier session).
/// Calling it again with the same state does nothing, so it can be called from wherever the state changes.
@MainActor
final class LiveActivities {
    static let shared = LiveActivities()

    /// How long «медитация окончена» stays on the Lock Screen after the gong.
    static let finishedLinger: TimeInterval = 15 * 60
    /// After the planned end the system shows the meditation as over by itself — in case the app is gone by then.
    static let staleGrace: TimeInterval = 5

    /// The last thing that went wrong (read by the device tests; the person is not bothered with it).
    private(set) var lastError: String?

    private var meditation: Activity<MeditationActivityAttributes>?
    private var workout: Activity<WorkoutActivityAttributes>?
    private var sentWorkout: LiveWorkoutState?
    /// Activities asked to end whose end has not gone through yet: never picked up again.
    private var ending: Set<String> = []
    /// Updates and ends are asynchronous; they run one after another, in the order they were asked for.
    private var queue: Task<Void, Never>?

    var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    private var palette: RingPalette { AppModel.shared.settings.appearance.palette }

    /// Waits until every update asked for so far has reached the system (device tests).
    func settle() async {
        await queue?.value
    }

    // MARK: Meditation

    /// `run` is the session that is running now, `nil` when none is.
    func syncMeditation(_ run: MeditationRun?) {
        for activity in Activity<MeditationActivityAttributes>.activities where activity.attributes.run.id != run?.id {
            end(activity, nil, .immediate)
        }
        if meditation?.attributes.run.id != run?.id { meditation = nil }
        guard let run else { return }
        // Already there — or swiped away by the person, which is theirs to decide: not brought back.
        if meditation != nil { return }
        if let existing = Activity<MeditationActivityAttributes>.activities.first(where: { $0.attributes.run.id == run.id && isLive($0) }) {
            meditation = existing
            return
        }
        meditation = request(MeditationActivityAttributes(run: run, palette: palette),
                             state: .init(recordedMinutes: nil),
                             staleDate: run.plannedEnd.addingTimeInterval(Self.staleGrace))
    }

    /// The session has ended. With the gong the activity says so for a while; stopped early it goes at once.
    func endMeditation(_ run: MeditationRun, recordedMinutes: Int?, completed: Bool) {
        let finished = Date()
        for activity in Activity<MeditationActivityAttributes>.activities where activity.attributes.run.id == run.id {
            if completed, let recordedMinutes {
                end(activity, ActivityContent(state: .init(recordedMinutes: recordedMinutes), staleDate: nil),
                    .after(finished.addingTimeInterval(Self.finishedLinger)))
            } else {
                end(activity, nil, .immediate)
            }
        }
        if meditation?.attributes.run.id == run.id { meditation = nil }
    }

    // MARK: Strength session

    /// `state` is what the phone shows for the running session, `nil` when there is none.
    func syncWorkout(_ state: LiveWorkoutState?) {
        for activity in Activity<WorkoutActivityAttributes>.activities where activity.attributes.sessionId != state?.sessionId {
            end(activity, nil, .immediate)
        }
        if workout?.attributes.sessionId != state?.sessionId {
            workout = nil
            sentWorkout = nil
        }
        guard let state else { return }
        if workout == nil,
           let existing = Activity<WorkoutActivityAttributes>.activities.first(where: { $0.attributes.sessionId == state.sessionId && isLive($0) }) {
            workout = existing
        }
        if let workout {
            guard sentWorkout != state, workout.activityState == .active || workout.activityState == .stale else { return }
            sentWorkout = state
            let content = ActivityContent(state: state, staleDate: nil)
            enqueue { await workout.update(content) }
            return
        }
        workout = request(WorkoutActivityAttributes(sessionId: state.sessionId, palette: palette), state: state, staleDate: nil)
        if workout != nil { sentWorkout = state }
    }

    // MARK: Plumbing

    private func request<A: ActivityAttributes>(_ attributes: A, state: A.ContentState, staleDate: Date?) -> Activity<A>? {
        guard enabled else { return nil }
        do {
            return try Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: staleDate),
                                        pushType: nil)
        } catch {
            // Only possible with the app in front; at a background launch the next change in front tries again.
            lastError = "\(A.self): \(error.localizedDescription)"
            return nil
        }
    }

    /// Running (or shown as stale) and not on its way out.
    private func isLive<A: ActivityAttributes>(_ activity: Activity<A>) -> Bool {
        (activity.activityState == .active || activity.activityState == .stale) && !ending.contains(activity.id)
    }

    private func end<A: ActivityAttributes>(_ activity: Activity<A>, _ content: ActivityContent<A.ContentState>?,
                                            _ policy: ActivityUIDismissalPolicy) {
        let id = activity.id
        ending.insert(id)
        enqueue { [weak self] in
            await activity.end(content, dismissalPolicy: policy)
            self?.ending.remove(id)
        }
    }

    private func enqueue(_ work: @escaping () async -> Void) {
        let previous = queue
        queue = Task {
            await previous?.value
            await work()
        }
    }
}
