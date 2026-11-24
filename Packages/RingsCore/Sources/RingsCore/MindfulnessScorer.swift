import Foundation

public enum PracticeKind: String, Codable, CaseIterable, Sendable {
    case breathing, qigong, taiChi, yoga, meditation

    public var title: String {
        switch self {
        case .breathing: return "Дыхание"
        case .qigong: return "Цигун"
        case .taiChi: return "Тай-чи"
        case .yoga: return "Йога"
        case .meditation: return "Медитация"
        }
    }
}

/// One recorded practice: HealthKit mindful session or a mind-and-body / tai chi / yoga workout.
public struct PracticeInterval: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var kind: PracticeKind
    /// Measured during the practice (`nil` = unknown): mean pulse, breaths per minute, HRV (SDNN, ms).
    public var averageHeartRate: Double?
    public var breathsPerMinute: Double?
    public var hrvSDNN: Double?
    /// `true` when our app recorded the kind itself; `nil` when it was only guessed from the record's type.
    public var kindIsExplicit: Bool?

    public init(start: Date, end: Date, kind: PracticeKind,
                averageHeartRate: Double? = nil, breathsPerMinute: Double? = nil, hrvSDNN: Double? = nil,
                kindIsExplicit: Bool? = nil) {
        self.start = start
        self.end = max(start, end)
        self.kind = kind
        self.averageHeartRate = averageHeartRate
        self.breathsPerMinute = breathsPerMinute
        self.hrvSDNN = hrvSDNN
        self.kindIsExplicit = kindIsExplicit
    }

    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// A row in «СЕГОДНЯ»: start time, kind, whole minutes (at least 1).
public struct PracticeSession: Codable, Equatable, Sendable {
    public var start: Date
    public var kind: PracticeKind
    public var minutes: Int
    /// Pulse, heartbeats per breath and the quality multiplier of this session (`nil` = no data).
    public var heartRate: Double?
    public var beatsPerBreath: Double?
    public var quality: Double?

    public init(start: Date, kind: PracticeKind, minutes: Int,
                heartRate: Double? = nil, beatsPerBreath: Double? = nil, quality: Double? = nil) {
        self.start = start
        self.kind = kind
        self.minutes = minutes
        self.heartRate = heartRate
        self.beatsPerBreath = beatsPerBreath
        self.quality = quality
    }
}

public struct MindfulnessResult: Codable, Equatable, Sendable {
    /// Whole minutes of practice (overlaps counted once).
    public var minutes: Int
    public var goalMinutes: Int
    public var score: Int
    /// Oldest first.
    public var sessions: [PracticeSession]
    /// Minutes weighted by pulse/breath quality (`nil` in snapshots from older versions).
    public var creditedMinutes: Int?

    public init(minutes: Int, goalMinutes: Int, score: Int, sessions: [PracticeSession], creditedMinutes: Int? = nil) {
        self.minutes = minutes
        self.goalMinutes = goalMinutes
        self.score = score
        self.sessions = sessions
        self.creditedMinutes = creditedMinutes
    }
}

/// Mindfulness ring (spec § Mindfulness): minutes of practice vs. daily goal (default 20).
public enum MindfulnessScorer {
    public static let defaultGoalMinutes = 20

    /// Minutes of practice weighted by how calm the heart and how deep the breath were (`MindQuality`), vs. the goal.
    /// `restingHeartRate` = dawn pulse (Su Wen 17), `hrvBaseline` = personal SDNN baseline; `nil` → that rule is skipped.
    public static func compute(intervals: [PracticeInterval], goalMinutes: Int,
                               restingHeartRate: Double? = nil, hrvBaseline: Double? = nil) -> MindfulnessResult {
        let minutes = Int((unionDuration(intervals) / 60).rounded())
        let qualities = intervals.map { MindQuality.quality($0, restingHeartRate: restingHeartRate, hrvBaseline: hrvBaseline) }
        let credited = creditedDuration(intervals, qualities: qualities)
        let score = goalMinutes > 0 ? clampPercent(credited / 60 / Double(goalMinutes) * 100) : 0
        let sessions = zip(intervals, qualities)
            .sorted { $0.0.start < $1.0.start }
            .map { interval, quality in
                let measured = interval.averageHeartRate != nil || interval.breathsPerMinute != nil || interval.hrvSDNN != nil
                return PracticeSession(start: interval.start, kind: interval.kind,
                                       minutes: max(1, Int((interval.duration / 60).rounded())),
                                       heartRate: interval.averageHeartRate,
                                       beatsPerBreath: MindQuality.beatsPerBreath(interval),
                                       quality: measured ? quality : nil)
            }
        return MindfulnessResult(minutes: minutes, goalMinutes: goalMinutes, score: score, sessions: sessions,
                                 creditedMinutes: Int((credited / 60).rounded()))
    }

    /// Union of the intervals where each moment counts once, with the best quality among the sessions covering it.
    static func creditedDuration(_ intervals: [PracticeInterval], qualities: [Double]) -> TimeInterval {
        let bounds = Set(intervals.flatMap { [$0.start, $0.end] }).sorted()
        var total: TimeInterval = 0
        for (a, b) in zip(bounds, bounds.dropFirst()) {
            let covering = zip(intervals, qualities).filter { $0.0.start <= a && $0.0.end >= b }.map(\.1)
            if let best = covering.max() { total += b.timeIntervalSince(a) * best }
        }
        return total
    }

    /// Total time covered by the intervals, overlaps counted once.
    public static func unionDuration(_ intervals: [PracticeInterval]) -> TimeInterval {
        let sorted = intervals.sorted { $0.start < $1.start }
        var total: TimeInterval = 0
        var current: (start: Date, end: Date)?
        for item in sorted {
            if let open = current, item.start <= open.end {
                current = (open.start, max(open.end, item.end))
            } else {
                if let open = current { total += open.end.timeIntervalSince(open.start) }
                current = (item.start, item.end)
            }
        }
        if let open = current { total += open.end.timeIntervalSince(open.start) }
        return total
    }
}
