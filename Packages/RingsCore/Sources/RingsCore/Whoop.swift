import Foundation

/// Normalized WHOOP data as returned by our backend (`GET /api/v1/whoop/summary`).
public struct WhoopSummary: Codable, Equatable, Sendable {
    public var connected: Bool
    public var maxHeartRate: Double?
    public var days: [WhoopDay]

    public init(connected: Bool, maxHeartRate: Double?, days: [WhoopDay]) {
        self.connected = connected
        self.maxHeartRate = maxHeartRate
        self.days = days
    }

    public func day(_ key: String) -> WhoopDay? { days.first { $0.date == key } }
}

public struct WhoopDay: Codable, Equatable, Sendable {
    /// Calendar day (yyyy-MM-dd, user's time zone) the cycle started on.
    public var date: String
    public var cycle: WhoopCycle?
    public var recovery: WhoopRecovery?
    public var sleep: WhoopSleep?
    public var workouts: [WhoopWorkout]

    public init(date: String, cycle: WhoopCycle?, recovery: WhoopRecovery?, sleep: WhoopSleep?, workouts: [WhoopWorkout]) {
        self.date = date
        self.cycle = cycle
        self.recovery = recovery
        self.sleep = sleep
        self.workouts = workouts
    }
}

public struct WhoopCycle: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date?
    public var strain: Double?
    public var kilojoule: Double?
    public var averageHeartRate: Double?
    public var maxHeartRate: Double?
    public var scored: Bool

    public init(start: Date, end: Date?, strain: Double?, kilojoule: Double?, averageHeartRate: Double?, maxHeartRate: Double?, scored: Bool) {
        self.start = start
        self.end = end
        self.strain = strain
        self.kilojoule = kilojoule
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.scored = scored
    }
}

public struct WhoopRecovery: Codable, Equatable, Sendable {
    public var score: Double?
    public var hrvRmssd: Double?
    public var restingHeartRate: Double?
    public var spo2: Double?
    public var skinTempCelsius: Double?
    public var calibrating: Bool

    public init(score: Double?, hrvRmssd: Double?, restingHeartRate: Double?, spo2: Double?, skinTempCelsius: Double?, calibrating: Bool) {
        self.score = score
        self.hrvRmssd = hrvRmssd
        self.restingHeartRate = restingHeartRate
        self.spo2 = spo2
        self.skinTempCelsius = skinTempCelsius
        self.calibrating = calibrating
    }
}

public struct WhoopSleep: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var inBedMs: Double?
    public var awakeMs: Double?
    public var lightMs: Double?
    public var deepMs: Double?
    public var remMs: Double?
    public var performancePct: Double?
    public var efficiencyPct: Double?
    public var respiratoryRate: Double?
    public var needMs: Double?
    /// WHOOP Sleep Consistency, % (起居有常).
    public var consistencyPct: Double?

    public init(start: Date, end: Date, inBedMs: Double?, awakeMs: Double?, lightMs: Double?, deepMs: Double?, remMs: Double?,
                performancePct: Double?, efficiencyPct: Double?, respiratoryRate: Double?, needMs: Double?,
                consistencyPct: Double? = nil) {
        self.start = start
        self.end = end
        self.inBedMs = inBedMs
        self.awakeMs = awakeMs
        self.lightMs = lightMs
        self.deepMs = deepMs
        self.remMs = remMs
        self.performancePct = performancePct
        self.efficiencyPct = efficiencyPct
        self.respiratoryRate = respiratoryRate
        self.needMs = needMs
        self.consistencyPct = consistencyPct
    }

    public var asleep: TimeInterval? {
        guard let inBedMs else { return nil }
        return (inBedMs - (awakeMs ?? 0)) / 1000
    }

    public var summary: SleepSummary {
        SleepSummary(start: start, end: end, asleep: asleep ?? 0, inBed: (inBedMs ?? 0) / 1000,
                     deep: deepMs.map { $0 / 1000 }, rem: remMs.map { $0 / 1000 },
                     core: lightMs.map { $0 / 1000 }, awake: awakeMs.map { $0 / 1000 })
    }
}

public struct WhoopWorkout: Codable, Equatable, Sendable {
    public var id: String
    public var start: Date
    public var end: Date
    public var sport: String?
    public var strain: Double?
    public var averageHeartRate: Double?
    public var maxHeartRate: Double?
    /// Milliseconds in zones 0…5.
    public var zoneMs: [Double]

    public init(id: String, start: Date, end: Date, sport: String?, strain: Double?, averageHeartRate: Double?, maxHeartRate: Double?, zoneMs: [Double]) {
        self.id = id
        self.start = start
        self.end = end
        self.sport = sport
        self.strain = strain
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.zoneMs = zoneMs
    }

    public var zones: ZoneMinutes {
        let padded = (zoneMs + Array(repeating: 0, count: 6)).prefix(6)
        return ZoneMinutes(whoopMilliseconds: Array(padded))
    }

    public var summary: WorkoutSummary {
        WorkoutSummary(start: start, end: end, title: WorkoutTitles.whoop(sport), strain: strain,
                       averageHeartRate: averageHeartRate, maxHeartRate: maxHeartRate, source: .whoop)
    }

    /// Practices logged as WHOOP activities (meditation, yoga, tai chi, qigong, breathwork) count for Qi and mindfulness.
    public var practiceKind: PracticeKind? {
        guard let sport else { return nil }
        let key = sport.lowercased().replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        let compact = key.replacingOccurrences(of: " ", with: "")
        if compact.contains("qigong") || compact.contains("chigong") || compact.contains("chikung") { return .qigong }
        if compact.contains("taichi") || compact.contains("taiji") { return .taiChi }
        if compact.contains("medita") || compact.contains("mindful") { return .meditation }
        if compact.contains("breath") { return .breathing }
        if compact.contains("yoga") { return .yoga }
        return nil
    }

    public var practiceInterval: PracticeInterval? {
        practiceKind.map { PracticeInterval(start: start, end: end, kind: $0, averageHeartRate: averageHeartRate) }
    }
}

public enum WorkoutTitles {
    private static let whoopNames: [String: String] = [
        "running": "Бег", "cycling": "Велосипед", "walking": "Ходьба", "hiking": "Поход",
        "swimming": "Плавание", "yoga": "Йога", "functional-fitness": "Функциональный тренинг",
        "weightlifting": "Силовая", "strength-trainer": "Силовая", "meditation": "Медитация",
        "hiit": "ВИИТ", "boxing": "Бокс", "hot-yoga": "Горячая йога", "tai-chi": "Тай-чи", "qigong": "Цигун",
        "breathwork": "Дыхание", "martial-arts": "Единоборства", "tennis": "Теннис",
        "rowing": "Гребля", "stretching": "Растяжка", "pilates": "Пилатес", "activity": "Активность",
    ]

    public static func whoop(_ sport: String?) -> String {
        guard let sport, !sport.isEmpty else { return "Тренировка" }
        let key = sport.lowercased().replacingOccurrences(of: " ", with: "-").replacingOccurrences(of: "_", with: "-")
        return whoopNames[key] ?? sport.prefix(1).uppercased() + sport.dropFirst()
    }
}
