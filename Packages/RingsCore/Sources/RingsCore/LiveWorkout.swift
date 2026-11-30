import Foundation

/// What the iPhone tells the watch about the running strength session. The phone owns the truth.
/// The same state is the content of the Lock Screen Live Activity (hence `Hashable`).
public struct LiveWorkoutState: Codable, Hashable, Sendable {
    public enum Phase: String, Codable, Sendable {
        case active, finished, discarded
    }

    public var sessionId: UUID
    public var rev: Int
    public var phase: Phase
    public var startedAt: Date
    public var endedAt: Date?
    /// «A · ЗАЛ»
    public var title: String
    public var exerciseIndex: Int
    public var exerciseCount: Int
    public var slotId: String
    public var exerciseName: String
    /// `3×8–12 на сторону`
    public var targetText: String
    /// Index of the set to do next; equals `setCount` when the exercise is complete.
    public var setIndex: Int
    public var setCount: Int
    /// `50×8` — what a tick on the watch will record.
    public var plannedText: String
    public var doneSets: Int
    public var totalSets: Int
    public var restEndsAt: Date?
    public var restTotal: TimeInterval?
    /// Rest the phone starts after each set — the watch uses it when it ticks a set without a connection.
    public var restSeconds: Int
    public var nextName: String?

    public var allDone: Bool { doneSets >= totalSets && totalSets > 0 }

    /// Start of the current rest, for a progress bar that runs from here to `restEndsAt`.
    public var restStartedAt: Date? {
        guard let restEndsAt else { return nil }
        return restEndsAt.addingTimeInterval(-max(restTotal ?? 0, 0))
    }
}

public extension LiveWorkoutState {
    /// The state for the exercise shown on the phone (`exerciseIndex`).
    static func make(session: TrainingSession, exerciseIndex: Int, restEndsAt: Date?, restTotal: TimeInterval?,
                     restSeconds: Int = 120, phase: Phase = .active) -> LiveWorkoutState {
        let index = min(max(exerciseIndex, 0), max(session.exercises.count - 1, 0))
        let exercise = session.exercises.indices.contains(index) ? session.exercises[index] : nil
        let setIndex = exercise.map { $0.firstOpenSet ?? $0.sets.count } ?? 0
        let planned: String = {
            guard let exercise, exercise.sets.indices.contains(setIndex) else { return "" }
            let text = TrainingText.set(exercise.sets[setIndex], in: exercise)
            return text == "—" ? "" : text
        }()
        let next = session.exercises.indices.contains(index + 1) ? session.exercises[index + 1].name : nil
        return LiveWorkoutState(
            sessionId: session.id, rev: session.rev, phase: phase, startedAt: session.startedAt, endedAt: session.endedAt,
            title: session.title, exerciseIndex: index, exerciseCount: session.exercises.count,
            slotId: exercise?.slotId ?? "", exerciseName: exercise?.name ?? "",
            targetText: exercise.map(TrainingText.target) ?? "",
            setIndex: setIndex, setCount: exercise?.sets.count ?? 0, plannedText: planned,
            doneSets: session.doneSetCount, totalSets: session.setCount,
            restEndsAt: restEndsAt, restTotal: restTotal, restSeconds: restSeconds, nextName: next)
    }

    /// What the watch shows right after its own tick, before the phone has answered.
    func tickedLocally(at date: Date) -> LiveWorkoutState {
        guard phase == .active, setIndex < setCount else { return self }
        var next = self
        next.setIndex += 1
        next.doneSets = min(doneSets + 1, totalSets)
        next.plannedText = ""
        if next.doneSets < next.totalSets {
            next.restTotal = TimeInterval(restSeconds)
            next.restEndsAt = date.addingTimeInterval(TimeInterval(restSeconds))
        } else {
            next.restTotal = nil
            next.restEndsAt = nil
        }
        return next
    }

    /// The watch applies a state only when it is about another session or newer than what it has.
    func supersedes(_ current: LiveWorkoutState?) -> Bool {
        guard let current else { return true }
        if current.sessionId != sessionId { return startedAt >= current.startedAt }
        if phase != .active && current.phase == .active { return true }
        return rev > current.rev
    }
}

/// What the watch tells the iPhone.
public enum WatchWorkoutEvent: Codable, Equatable, Sendable {
    case setDone(sessionId: UUID, slotId: String, setIndex: Int, at: Date)
    case skipRest(sessionId: UUID)
    /// The watch's workout session is recording heart rate and energy.
    case recording(sessionId: UUID, since: Date)
    /// The watch saved the workout to Apple Health.
    case saved(sessionId: UUID, kcal: Double?, averageHeartRate: Double?, maxHeartRate: Double?)
    case failed(sessionId: UUID, reason: String)
    /// «ЗАВЕРШИТЬ» was pressed on the watch.
    case endedOnWatch(sessionId: UUID, at: Date)

    public var sessionId: UUID {
        switch self {
        case .setDone(let id, _, _, _), .skipRest(let id), .recording(let id, _), .saved(let id, _, _, _),
             .failed(let id, _), .endedOnWatch(let id, _):
            return id
        }
    }
}

/// WatchConnectivity dictionary keys and encoding shared by both sides.
public enum SyncKeys {
    public static let snapshot = "snapshot"
    public static let workout = "workout"
    public static let workoutEvent = "workoutEvent"

    public static func encode<T: Encodable>(_ value: T) -> Data? {
        try? JSONEncoder.rings.encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from value: Any?) -> T? {
        guard let data = value as? Data else { return nil }
        return try? JSONDecoder.rings.decode(type, from: data)
    }
}
