import Foundation

/// One exercise of the stretching routine: a hold in seconds or a number of repetitions.
public struct StretchExercise: Equatable, Sendable, Identifiable {
    public enum Unit: String, Sendable { case seconds, reps }

    /// Also the name of its picture (`perk-stretch-<id>`).
    public var id: String
    public var title: String
    public var unit: Unit
    /// Done on both sides — «по 18 сек».
    public var eachSide: Bool

    public init(id: String, title: String, unit: Unit = .seconds, eachSide: Bool = false) {
        self.id = id
        self.title = title
        self.unit = unit
        self.eachSide = eachSide
    }

    /// «18 сек» / «по 18 сек» / «18 раз»
    public func amount(_ value: Int) -> String {
        (eachSide ? "по " : "") + "\(value) " + (unit == .seconds ? "сек" : "раз")
    }
}

public enum StretchRoutine {
    /// Where every exercise starts.
    public static let base = 18

    public static let evening: [StretchExercise] = [
        StretchExercise(id: "butterfly", title: "Бабочка"),
        StretchExercise(id: "gongbu", title: "Покачивания в гунбу", eachSide: true),
        StretchExercise(id: "updog", title: "Собака мордой вверх"),
        StretchExercise(id: "boat", title: "Лодочка"),
        StretchExercise(id: "virasana", title: "Вирасана"),
        StretchExercise(id: "bridge", title: "Мост"),
        StretchExercise(id: "chair", title: "Локти на стуле"),
        StretchExercise(id: "towel", title: "Полотенце", unit: .reps),
        StretchExercise(id: "wall", title: "Затылок в стену"),
    ]
}

/// The stretching checklist: what is ticked today and how long each exercise is by now.
/// Every tick makes the exercise one second (or one repetition) longer from the next time on.
public struct StretchLog: Codable, Equatable, Sendable {
    /// How many times each exercise has been done.
    public private(set) var times: [String: Int] = [:]
    /// Start of the day the ticks belong to.
    public private(set) var day: Date?
    /// Ticked that day: exercise → the amount it was done with.
    public private(set) var done: [String: Int] = [:]

    public init() {}

    private func isCurrent(_ now: Date, _ calendar: Calendar) -> Bool {
        day.map { calendar.isDate($0, inSameDayAs: now) } ?? false
    }

    /// What to do next time: 18 plus one for every time it was done.
    public func target(_ id: String) -> Int { StretchRoutine.base + (times[id] ?? 0) }

    /// The amount the exercise was done with today, `nil` when it is not ticked.
    public func doneAmount(_ id: String, now: Date, calendar: Calendar = .current) -> Int? {
        isCurrent(now, calendar) ? done[id] : nil
    }

    public func doneCount(now: Date, calendar: Calendar = .current) -> Int {
        isCurrent(now, calendar) ? done.count : 0
    }

    /// Ticks the exercise or, when it is ticked already, takes the tick (and its extra second) back.
    public mutating func toggle(_ id: String, now: Date, calendar: Calendar = .current) {
        if !isCurrent(now, calendar) {
            day = calendar.startOfDay(for: now)
            done = [:]
        }
        if done[id] != nil {
            done[id] = nil
            times[id] = max(0, (times[id] ?? 0) - 1)
        } else {
            done[id] = target(id)
            times[id, default: 0] += 1
        }
    }
}
