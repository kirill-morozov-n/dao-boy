import Foundation

// MARK: - Programme

public enum TrainingDay: String, Codable, CaseIterable, Sendable {
    case a, b, c

    public var letter: String { rawValue.uppercased() }

    public var weekdayTitle: String {
        switch self {
        case .a: return "ПН"
        case .b: return "СР"
        case .c: return "ПТ"
        }
    }

    public var focus: String {
        switch self {
        case .a: return "Квадрицепсы, грудь, горизонтальная тяга"
        case .b: return "Присед, задняя цепь, спина сверху, плечи"
        case .c: return "Односторонние ноги, грудь, спина, руки"
        }
    }

    /// `Calendar` weekday (1 = Sunday).
    public var weekday: Int {
        switch self {
        case .a: return 2
        case .b: return 4
        case .c: return 6
        }
    }

    public var next: TrainingDay {
        switch self {
        case .a: return .b
        case .b: return .c
        case .c: return .a
        }
    }
}

public enum TrainingLocation: String, Codable, CaseIterable, Sendable {
    case gym, home

    public var title: String { self == .gym ? "ЗАЛ" : "ДОМ" }

    /// Metabolic equivalent used for the calorie estimate when no watch recorded the session.
    public var met: Double { self == .gym ? 5 : 4 }
}

public enum SetMeasure: String, Codable, Sendable {
    case reps, seconds
}

public enum LoadKind: String, Codable, Sendable {
    /// Weight is the main thing to progress.
    case weighted
    /// Own body weight; added weight is optional.
    case bodyweight
}

public enum SideWord: String, Codable, Sendable {
    case side, leg, arm

    public var suffix: String {
        switch self {
        case .side: return "на сторону"
        case .leg: return "на ногу"
        case .arm: return "на руку"
        }
    }
}

public struct Exercise: Codable, Equatable, Identifiable, Sendable {
    /// Stable slug — history is keyed by it, so it never changes and is never reused.
    public var id: String
    public var name: String
    public var measure: SetMeasure
    public var load: LoadKind
    public var perSide: SideWord?

    public init(id: String, name: String, measure: SetMeasure = .reps, load: LoadKind = .weighted, perSide: SideWord? = nil) {
        self.id = id
        self.name = name
        self.measure = measure
        self.load = load
        self.perSide = perSide
    }
}

public struct ExerciseSlot: Codable, Equatable, Identifiable, Sendable {
    /// `a.gym.1`
    public var id: String
    public var exerciseId: String
    public var sets: Int
    /// Reps or seconds, depending on the exercise.
    public var min: Int
    public var max: Int

    public init(id: String, exerciseId: String, sets: Int, min: Int, max: Int) {
        self.id = id
        self.exerciseId = exerciseId
        self.sets = sets
        self.min = min
        self.max = max
    }
}

public struct ProgrammeVariant: Codable, Equatable, Sendable {
    public var day: TrainingDay
    public var location: TrainingLocation
    public var slots: [ExerciseSlot]

    public init(day: TrainingDay, location: TrainingLocation, slots: [ExerciseSlot]) {
        self.day = day
        self.location = location
        self.slots = slots
    }
}

public struct Programme: Codable, Equatable, Sendable {
    public var schema: Int
    public var exercises: [Exercise]
    public var variants: [ProgrammeVariant]

    public init(schema: Int = 1, exercises: [Exercise], variants: [ProgrammeVariant]) {
        self.schema = schema
        self.exercises = exercises
        self.variants = variants
    }

    public func variant(_ day: TrainingDay, _ location: TrainingLocation) -> ProgrammeVariant? {
        variants.first { $0.day == day && $0.location == location }
    }

    public func exercise(_ id: String) -> Exercise? {
        exercises.first { $0.id == id }
    }
}

// MARK: - Log

public struct LoggedSet: Codable, Equatable, Sendable {
    /// Kilograms (added weight for body-weight exercises).
    public var weight: Double?
    public var reps: Int?
    public var seconds: Int?
    public var done: Bool
    public var doneAt: Date?

    public init(weight: Double? = nil, reps: Int? = nil, seconds: Int? = nil, done: Bool = false, doneAt: Date? = nil) {
        self.weight = weight
        self.reps = reps
        self.seconds = seconds
        self.done = done
        self.doneAt = doneAt
    }
}

/// A copy of the slot as it was when the session started, so history survives programme edits.
public struct LoggedExercise: Codable, Equatable, Sendable {
    public var slotId: String
    public var exerciseId: String
    public var name: String
    public var measure: SetMeasure
    public var load: LoadKind
    public var perSide: SideWord?
    public var targetSets: Int
    public var targetMin: Int
    public var targetMax: Int
    public var sets: [LoggedSet]
    public var note: String?

    public init(slotId: String, exerciseId: String, name: String, measure: SetMeasure, load: LoadKind, perSide: SideWord?,
                targetSets: Int, targetMin: Int, targetMax: Int, sets: [LoggedSet], note: String? = nil) {
        self.slotId = slotId
        self.exerciseId = exerciseId
        self.name = name
        self.measure = measure
        self.load = load
        self.perSide = perSide
        self.targetSets = targetSets
        self.targetMin = targetMin
        self.targetMax = targetMax
        self.sets = sets
        self.note = note
    }

    public var doneSets: [LoggedSet] { sets.filter(\.done) }
    public var isComplete: Bool { !sets.isEmpty && sets.allSatisfy(\.done) }
    public var firstOpenSet: Int? { sets.firstIndex { !$0.done } }
}

/// What happened to the session's copy in Apple Health.
public enum HealthLink: String, Codable, Sendable {
    case none, awaitingWatch, savedByWatch, savedByPhone, failed
}

public struct TrainingSession: Codable, Equatable, Identifiable, Sendable {
    public static let schema = 1

    public var schema: Int
    public var id: UUID
    public var day: TrainingDay
    public var location: TrainingLocation
    /// Intro weeks: 1–2 sets, 4–5 reps in reserve.
    public var intro: Bool
    public var startedAt: Date
    public var endedAt: Date?
    public var lastActivityAt: Date
    public var exercises: [LoggedExercise]
    public var health: HealthLink
    public var kcal: Double?
    public var averageHeartRate: Double?
    public var maxHeartRate: Double?
    /// Grows with every change; the watch ignores states that are not newer than what it has.
    public var rev: Int

    public init(id: UUID = UUID(), day: TrainingDay, location: TrainingLocation, intro: Bool, startedAt: Date,
                endedAt: Date? = nil, exercises: [LoggedExercise], health: HealthLink = .none) {
        self.schema = Self.schema
        self.id = id
        self.day = day
        self.location = location
        self.intro = intro
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.lastActivityAt = startedAt
        self.exercises = exercises
        self.health = health
        self.rev = 1
    }

    enum CodingKeys: String, CodingKey {
        case schema, id, day, location, intro, startedAt, endedAt, lastActivityAt, exercises, health, kcal,
             averageHeartRate, maxHeartRate, rev
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decodeIfPresent(Int.self, forKey: .schema) ?? 1
        id = try c.decode(UUID.self, forKey: .id)
        day = try c.decode(TrainingDay.self, forKey: .day)
        location = try c.decode(TrainingLocation.self, forKey: .location)
        intro = try c.decodeIfPresent(Bool.self, forKey: .intro) ?? false
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        endedAt = try c.decodeIfPresent(Date.self, forKey: .endedAt)
        lastActivityAt = try c.decodeIfPresent(Date.self, forKey: .lastActivityAt) ?? startedAt
        exercises = try c.decodeIfPresent([LoggedExercise].self, forKey: .exercises) ?? []
        health = try c.decodeIfPresent(HealthLink.self, forKey: .health) ?? .none
        kcal = try c.decodeIfPresent(Double.self, forKey: .kcal)
        averageHeartRate = try c.decodeIfPresent(Double.self, forKey: .averageHeartRate)
        maxHeartRate = try c.decodeIfPresent(Double.self, forKey: .maxHeartRate)
        rev = try c.decodeIfPresent(Int.self, forKey: .rev) ?? 1
    }

    /// «A · ЗАЛ»
    public var title: String { "\(day.letter) · \(location.title)" }
    public var doneSetCount: Int { exercises.reduce(0) { $0 + $1.doneSets.count } }
    public var setCount: Int { exercises.reduce(0) { $0 + $1.sets.count } }
    public var duration: TimeInterval { (endedAt ?? lastActivityAt).timeIntervalSince(startedAt) }
    public var isFinished: Bool { endedAt != nil }

    /// The first exercise that still has an open set, looking from `index` on and then wrapping around.
    public func nextOpenExercise(from index: Int) -> Int? {
        guard !exercises.isEmpty else { return nil }
        let order = Array(index..<exercises.count) + Array(0..<min(index, exercises.count))
        return order.first { exercises.indices.contains($0) && exercises[$0].firstOpenSet != nil }
    }
}

public extension TrainingSession {
    /// A fresh session for one programme variant, with each set prefilled from the last time the exercise was done.
    static func start(id: UUID = UUID(), day: TrainingDay, location: TrainingLocation, intro: Bool,
                      programme: Programme, history: [TrainingSession], now: Date) -> TrainingSession {
        let slots = programme.variant(day, location)?.slots ?? []
        let exercises: [LoggedExercise] = slots.compactMap { slot in
            guard let exercise = programme.exercise(slot.exerciseId) else { return nil }
            let previous = TrainingProgress.last(exerciseId: exercise.id, before: now, in: history)?.exercise.doneSets ?? []
            let count = intro ? TrainingProgress.introSets(slot.sets) : slot.sets
            let sets: [LoggedSet] = (0..<count).map { index in
                guard let source = index < previous.count ? previous[index] : previous.last else { return LoggedSet() }
                return LoggedSet(weight: source.weight, reps: source.reps, seconds: source.seconds)
            }
            return LoggedExercise(slotId: slot.id, exerciseId: exercise.id, name: exercise.name, measure: exercise.measure,
                                  load: exercise.load, perSide: exercise.perSide, targetSets: count,
                                  targetMin: slot.min, targetMax: slot.max, sets: sets)
        }
        return TrainingSession(id: id, day: day, location: location, intro: intro, startedAt: now, exercises: exercises)
    }

    private func index(ofSlot slotId: String) -> Int? {
        exercises.firstIndex { $0.slotId == slotId }
    }

    private mutating func touch(_ now: Date) {
        rev += 1
        lastActivityAt = max(lastActivityAt, now)
    }

    mutating func setValues(slotId: String, setIndex: Int, weight: Double?, reps: Int?, seconds: Int?, now: Date) {
        guard let e = index(ofSlot: slotId), exercises[e].sets.indices.contains(setIndex) else { return }
        exercises[e].sets[setIndex].weight = weight.flatMap { $0 > 0 ? $0 : nil }
        exercises[e].sets[setIndex].reps = reps.map { Swift.max(0, $0) }
        exercises[e].sets[setIndex].seconds = seconds.map { Swift.max(0, $0) }
        // Later open sets follow the value just entered — the usual case is the same weight for every set.
        for later in exercises[e].sets.indices where later > setIndex && !exercises[e].sets[later].done {
            exercises[e].sets[later].weight = exercises[e].sets[setIndex].weight
        }
        touch(now)
    }

    /// Idempotent: marking a done set done again changes nothing and returns `false`.
    @discardableResult
    mutating func setDone(slotId: String, setIndex: Int, done: Bool = true, at date: Date) -> Bool {
        guard let e = index(ofSlot: slotId), exercises[e].sets.indices.contains(setIndex),
              exercises[e].sets[setIndex].done != done else { return false }
        exercises[e].sets[setIndex].done = done
        exercises[e].sets[setIndex].doneAt = done ? date : nil
        if done {
            // A tick without numbers means "as planned": the bottom of the range.
            switch exercises[e].measure {
            case .reps: if exercises[e].sets[setIndex].reps == nil { exercises[e].sets[setIndex].reps = exercises[e].targetMin }
            case .seconds: if exercises[e].sets[setIndex].seconds == nil { exercises[e].sets[setIndex].seconds = exercises[e].targetMin }
            }
        }
        touch(date)
        return true
    }

    mutating func addSet(slotId: String, now: Date) {
        guard let e = index(ofSlot: slotId), exercises[e].sets.count < 10 else { return }
        let last = exercises[e].sets.last
        exercises[e].sets.append(LoggedSet(weight: last?.weight, reps: last?.reps, seconds: last?.seconds))
        touch(now)
    }

    mutating func removeLastSet(slotId: String, now: Date) {
        guard let e = index(ofSlot: slotId), let last = exercises[e].sets.last, !last.done, exercises[e].sets.count > 1 else { return }
        exercises[e].sets.removeLast()
        touch(now)
    }

    mutating func setNote(slotId: String, note: String?, now: Date) {
        guard let e = index(ofSlot: slotId) else { return }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        exercises[e].note = (trimmed?.isEmpty ?? true) ? nil : trimmed
        touch(now)
    }

    /// Closes the session and keeps only what was actually done.
    mutating func finish(at date: Date) {
        guard endedAt == nil else { return }
        for e in exercises.indices { exercises[e].sets.removeAll { !$0.done } }
        endedAt = Swift.max(date, startedAt)
        touch(date)
    }
}

// MARK: - Settings

public struct TrainingSettings: Codable, Equatable, Sendable {
    public var restSeconds: Int
    public var location: TrainingLocation
    public var intro: Bool
    public var whoopHintDismissed: Bool
    public var meditationMinutes: Int

    public init(restSeconds: Int = 120, location: TrainingLocation = .gym, intro: Bool = false,
                whoopHintDismissed: Bool = false, meditationMinutes: Int = 20) {
        self.restSeconds = restSeconds
        self.location = location
        self.intro = intro
        self.whoopHintDismissed = whoopHintDismissed
        self.meditationMinutes = meditationMinutes
    }

    enum CodingKeys: String, CodingKey {
        case restSeconds, location, intro, whoopHintDismissed, meditationMinutes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TrainingSettings()
        restSeconds = try c.decodeIfPresent(Int.self, forKey: .restSeconds) ?? d.restSeconds
        location = try c.decodeIfPresent(TrainingLocation.self, forKey: .location) ?? d.location
        intro = try c.decodeIfPresent(Bool.self, forKey: .intro) ?? d.intro
        whoopHintDismissed = try c.decodeIfPresent(Bool.self, forKey: .whoopHintDismissed) ?? d.whoopHintDismissed
        meditationMinutes = try c.decodeIfPresent(Int.self, forKey: .meditationMinutes) ?? d.meditationMinutes
    }
}

// MARK: - Text

public enum TrainingText {
    /// `50`, `52,5`
    public static func weight(_ kg: Double) -> String {
        let rounded = (kg * 100).rounded() / 100
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        let text = String(format: "%.2f", rounded).replacingOccurrences(of: ".", with: ",")
        return text.hasSuffix("0") ? String(text.dropLast()) : text
    }

    /// `3×8–12`, `2×20–45 с на сторону`
    public static func target(sets: Int, min: Int, max: Int, measure: SetMeasure, perSide: SideWord?) -> String {
        var text = "\(sets)×\(min)–\(max)"
        if measure == .seconds { text += " с" }
        if let perSide { text += " " + perSide.suffix }
        return text
    }

    public static func target(_ exercise: LoggedExercise) -> String {
        target(sets: exercise.targetSets, min: exercise.targetMin, max: exercise.targetMax,
               measure: exercise.measure, perSide: exercise.perSide)
    }

    /// `50×10`, `12`, `+10×12`, `30 с`, `16 кг · 40 с`; `—` when nothing was entered.
    public static func set(_ set: LoggedSet, in exercise: LoggedExercise) -> String {
        switch exercise.measure {
        case .seconds:
            guard let seconds = set.seconds else { return "—" }
            if let weight = set.weight { return "\(TrainingText.weight(weight)) кг · \(seconds) с" }
            return "\(seconds) с"
        case .reps:
            guard let reps = set.reps else {
                return set.weight.map { "\(TrainingText.weight($0)) кг" } ?? "—"
            }
            guard let weight = set.weight else { return "\(reps)" }
            return (exercise.load == .bodyweight ? "+" : "") + "\(TrainingText.weight(weight))×\(reps)"
        }
    }

    /// `50×10, 9, 8` — the weight is repeated only when it changes.
    public static func sets(_ exercise: LoggedExercise) -> String {
        var parts: [String] = []
        var lastWeight: Double?
        for (index, set) in exercise.doneSets.enumerated() {
            if exercise.measure == .reps, let reps = set.reps, index > 0, set.weight == lastWeight {
                parts.append("\(reps)")
            } else {
                parts.append(TrainingText.set(set, in: exercise))
            }
            lastWeight = set.weight
        }
        return parts.isEmpty ? "—" : parts.joined(separator: ", ")
    }

    public static let introHint = "Вводные недели: 1–2 подхода, запас 4–5 повторов."
    public static let homeHint = "Опускайся 3 с, пауза внизу. Запас 1–3 повтора. Дошёл до верха диапазона — усложни вариант."
    public static let gymHint = "Запас 1–3 повтора. Все подходы на верхней границе — прибавь вес."
}
