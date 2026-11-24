import Foundation

/// Progress of the strength log: last result, best set, estimated 1RM, "top of the range" flag.
public enum TrainingProgress {
    /// After a break this long the programme says to restart with the intro weeks.
    public static let introBreak: TimeInterval = 14 * 86_400

    public enum Advice: Equatable, Sendable {
        case addWeight, harderVariant

        public var text: String {
            switch self {
            case .addWeight: return "ВЕРХ ДИАПАЗОНА → ПРИБАВЬ ВЕС"
            case .harderVariant: return "ВЕРХ ДИАПАЗОНА → УСЛОЖНИ ВАРИАНТ"
            }
        }
    }

    public struct Point: Equatable, Sendable {
        public var date: Date
        public var value: Double
    }

    // MARK: Estimated 1RM

    /// Epley: `w × (1 + reps / 30)`. One rep is the weight itself; `nil` without a weight or reps.
    public static func epley(weight: Double?, reps: Int?) -> Double? {
        guard let weight, let reps, weight > 0, reps >= 1 else { return nil }
        if reps == 1 { return weight }
        return weight * (1 + Double(reps) / 30)
    }

    /// Estimated 1RM of the exercise's best set — only for weighted exercises counted in reps.
    public static func e1RM(_ exercise: LoggedExercise) -> Double? {
        guard exercise.load == .weighted, exercise.measure == .reps else { return nil }
        return exercise.doneSets.compactMap { epley(weight: $0.weight, reps: $0.reps) }.max()
    }

    // MARK: Best set

    /// How good a set is, comparable only within one exercise.
    static func score(_ set: LoggedSet, in exercise: LoggedExercise) -> Double {
        switch (exercise.measure, exercise.load) {
        case (.reps, .weighted):
            return epley(weight: set.weight, reps: set.reps) ?? Double(set.reps ?? 0) / 1000
        case (.reps, .bodyweight):
            return (set.weight ?? 0) * 10_000 + Double(set.reps ?? 0)
        case (.seconds, _):
            return (set.weight ?? 0) * 10_000 + Double(set.seconds ?? 0)
        }
    }

    public static func bestSet(_ exercise: LoggedExercise) -> LoggedSet? {
        exercise.doneSets.max { score($0, in: exercise) < score($1, in: exercise) }
    }

    /// Best set over the whole history, with the session it came from.
    public static func best(exerciseId: String, in sessions: [TrainingSession]) -> (set: LoggedSet, exercise: LoggedExercise, date: Date)? {
        var result: (set: LoggedSet, exercise: LoggedExercise, date: Date)?
        for session in sessions.sorted(by: { $0.startedAt < $1.startedAt }) {
            for exercise in session.exercises where exercise.exerciseId == exerciseId {
                guard let candidate = bestSet(exercise) else { continue }
                if let current = result, score(candidate, in: exercise) <= score(current.set, in: current.exercise) { continue }
                result = (candidate, exercise, session.startedAt)
            }
        }
        return result
    }

    // MARK: History

    /// The most recent time the exercise was done before `date` (any day, gym or home).
    public static func last(exerciseId: String, before date: Date, in sessions: [TrainingSession]) -> (session: TrainingSession, exercise: LoggedExercise)? {
        for session in sessions.filter({ $0.startedAt < date }).sorted(by: { $0.startedAt > $1.startedAt }) {
            if let exercise = session.exercises.first(where: { $0.exerciseId == exerciseId && !$0.doneSets.isEmpty }) {
                return (session, exercise)
            }
        }
        return nil
    }

    /// Sessions that contain the exercise, newest first.
    public static func sessions(with exerciseId: String, in sessions: [TrainingSession]) -> [(session: TrainingSession, exercise: LoggedExercise)] {
        sessions.sorted { $0.startedAt > $1.startedAt }.compactMap { session in
            session.exercises.first { $0.exerciseId == exerciseId && !$0.doneSets.isEmpty }.map { (session, $0) }
        }
    }

    /// Chart points, oldest first: estimated 1RM for weighted rep exercises, otherwise the best reps / seconds.
    public static func series(exerciseId: String, in sessions: [TrainingSession]) -> [Point] {
        self.sessions(with: exerciseId, in: sessions).reversed().compactMap { session, exercise in
            if let value = e1RM(exercise) { return Point(date: session.startedAt, value: value) }
            let values: [Double] = exercise.doneSets.compactMap {
                exercise.measure == .seconds ? $0.seconds.map(Double.init) : $0.reps.map(Double.init)
            }
            return values.max().map { Point(date: session.startedAt, value: $0) }
        }
    }

    // MARK: Programme rules

    /// Every planned set was done at or above the top of the range.
    public static func topOfRange(_ exercise: LoggedExercise, intro: Bool) -> Bool {
        guard !intro, exercise.targetSets > 0 else { return false }
        let done = exercise.doneSets
        guard done.count >= exercise.targetSets else { return false }
        return done.prefix(exercise.targetSets).allSatisfy { set in
            let value = exercise.measure == .seconds ? set.seconds : set.reps
            return (value ?? 0) >= exercise.targetMax
        }
    }

    public static func advice(for exercise: LoggedExercise) -> Advice {
        exercise.load == .weighted ? .addWeight : .harderVariant
    }

    /// Intro weeks: 1–2 sets.
    public static func introSets(_ sets: Int) -> Int {
        Swift.max(1, Swift.min(sets, 2))
    }

    /// Mon/Wed/Fri → A/B/C; on other days the one after the last session.
    public static func suggestedDay(today: Date, last: TrainingDay?, calendar: Calendar = .current) -> TrainingDay {
        let weekday = calendar.component(.weekday, from: today)
        if let match = TrainingDay.allCases.first(where: { $0.weekday == weekday }) { return match }
        return last?.next ?? .a
    }

    public static func shouldSuggestIntro(lastSessionEnd: Date?, now: Date) -> Bool {
        guard let lastSessionEnd else { return false }
        return now.timeIntervalSince(lastSessionEnd) >= introBreak
    }
}
