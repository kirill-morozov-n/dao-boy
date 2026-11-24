import Foundation

public enum DataSource: String, Codable, Sendable {
    case whoop, appleHealth, none
}

/// Apple Watch reports SDNN, WHOOP reports RMSSD — they are never mixed in one baseline.
public enum HRVKind: String, Codable, Sendable {
    case sdnn, rmssd
}

public struct SleepSummary: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var asleep: TimeInterval
    public var inBed: TimeInterval
    public var deep: TimeInterval?
    public var rem: TimeInterval?
    public var core: TimeInterval?
    public var awake: TimeInterval?

    public init(start: Date, end: Date, asleep: TimeInterval, inBed: TimeInterval,
                deep: TimeInterval? = nil, rem: TimeInterval? = nil, core: TimeInterval? = nil, awake: TimeInterval? = nil) {
        self.start = start
        self.end = end
        self.asleep = asleep
        self.inBed = inBed
        self.deep = deep
        self.rem = rem
        self.core = core
        self.awake = awake
    }
}

/// The app that wrote a workout record.
public enum WorkoutOrigin: String, Codable, Sendable {
    case rings, whoop, other
}

public struct WorkoutSummary: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var title: String
    public var strain: Double?
    public var averageHeartRate: Double?
    public var maxHeartRate: Double?
    public var source: DataSource
    // Added later — optional, so day records saved by older versions still decode.
    /// Which app wrote the record (`nil` in old records).
    public var origin: WorkoutOrigin?
    /// «A · ЗАЛ» for sessions from our strength log.
    public var detail: String?
    /// Links the row to the session in our strength log.
    public var sessionId: UUID?
    public var kcal: Double?

    public init(start: Date, end: Date, title: String, strain: Double? = nil,
                averageHeartRate: Double? = nil, maxHeartRate: Double? = nil, source: DataSource,
                origin: WorkoutOrigin? = nil, detail: String? = nil, sessionId: UUID? = nil, kcal: Double? = nil) {
        self.start = start
        self.end = end
        self.title = title
        self.strain = strain
        self.averageHeartRate = averageHeartRate
        self.maxHeartRate = maxHeartRate
        self.source = source
        self.origin = origin
        self.detail = detail
        self.sessionId = sessionId
        self.kcal = kcal
    }

    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

/// Everything read from HealthKit for one calendar day.
public struct HealthDay: Codable, Equatable, Sendable {
    public var heartRate: [HeartRateSample]
    /// Today's HRV (SDNN, ms).
    public var hrv: Double?
    public var restingHeartRate: Double?
    /// Last night.
    public var sleep: SleepSummary?
    public var practices: [PracticeInterval]
    public var workouts: [WorkoutSummary]
    public var steps: Double?
    public var respiratoryRate: Double?
    /// 平旦 (Su Wen 17): mean pulse and breathing rate in the last 2 h of the main sleep.
    public var dawnHeartRate: Double?
    public var dawnRespiratoryRate: Double?
    /// Day samples used to judge each practice: breathing rate (HealthKit and estimated from heartbeat series)
    /// and HRV SDNN (Apple Watch records one after a mindfulness session).
    public var respiratorySamples: [TimedValue]
    public var hrvSamples: [TimedValue]

    public init(heartRate: [HeartRateSample] = [], hrv: Double? = nil, restingHeartRate: Double? = nil,
                sleep: SleepSummary? = nil, practices: [PracticeInterval] = [], workouts: [WorkoutSummary] = [],
                steps: Double? = nil, respiratoryRate: Double? = nil,
                dawnHeartRate: Double? = nil, dawnRespiratoryRate: Double? = nil,
                respiratorySamples: [TimedValue] = [], hrvSamples: [TimedValue] = []) {
        self.heartRate = heartRate
        self.hrv = hrv
        self.restingHeartRate = restingHeartRate
        self.sleep = sleep
        self.practices = practices
        self.workouts = workouts
        self.steps = steps
        self.respiratoryRate = respiratoryRate
        self.dawnHeartRate = dawnHeartRate
        self.dawnRespiratoryRate = dawnRespiratoryRate
        self.respiratorySamples = respiratorySamples
        self.hrvSamples = hrvSamples
    }

    enum CodingKeys: String, CodingKey {
        case heartRate, hrv, restingHeartRate, sleep, practices, workouts, steps, respiratoryRate,
             dawnHeartRate, dawnRespiratoryRate, respiratorySamples, hrvSamples
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(heartRate: try c.decodeIfPresent([HeartRateSample].self, forKey: .heartRate) ?? [],
                  hrv: try c.decodeIfPresent(Double.self, forKey: .hrv),
                  restingHeartRate: try c.decodeIfPresent(Double.self, forKey: .restingHeartRate),
                  sleep: try c.decodeIfPresent(SleepSummary.self, forKey: .sleep),
                  practices: try c.decodeIfPresent([PracticeInterval].self, forKey: .practices) ?? [],
                  workouts: try c.decodeIfPresent([WorkoutSummary].self, forKey: .workouts) ?? [],
                  steps: try c.decodeIfPresent(Double.self, forKey: .steps),
                  respiratoryRate: try c.decodeIfPresent(Double.self, forKey: .respiratoryRate),
                  dawnHeartRate: try c.decodeIfPresent(Double.self, forKey: .dawnHeartRate),
                  dawnRespiratoryRate: try c.decodeIfPresent(Double.self, forKey: .dawnRespiratoryRate),
                  respiratorySamples: try c.decodeIfPresent([TimedValue].self, forKey: .respiratorySamples) ?? [],
                  hrvSamples: try c.decodeIfPresent([TimedValue].self, forKey: .hrvSamples) ?? [])
    }
}

/// Daily values of previous days (oldest first, today excluded).
public struct MetricHistory: Codable, Equatable, Sendable {
    public var strainRaw: [Double]
    public var hrvSDNN: [Double]
    public var hrvRMSSD: [Double]
    public var restingHR: [Double]
    /// Midpoints of previous main sleeps (起居有常).
    public var sleepMidpoints: [Date]
    /// Yesterday only (勞則氣耗): Apple Health raw strain, WHOOP day strain.
    public var yesterdayStrainRaw: Double?
    public var yesterdayWhoopStrain: Double?

    public init(strainRaw: [Double] = [], hrvSDNN: [Double] = [], hrvRMSSD: [Double] = [], restingHR: [Double] = [],
                sleepMidpoints: [Date] = [], yesterdayStrainRaw: Double? = nil, yesterdayWhoopStrain: Double? = nil) {
        self.strainRaw = strainRaw
        self.hrvSDNN = hrvSDNN
        self.hrvRMSSD = hrvRMSSD
        self.restingHR = restingHR
        self.sleepMidpoints = sleepMidpoints
        self.yesterdayStrainRaw = yesterdayStrainRaw
        self.yesterdayWhoopStrain = yesterdayWhoopStrain
    }

    enum CodingKeys: String, CodingKey {
        case strainRaw, hrvSDNN, hrvRMSSD, restingHR, sleepMidpoints, yesterdayStrainRaw, yesterdayWhoopStrain
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        strainRaw = try c.decodeIfPresent([Double].self, forKey: .strainRaw) ?? []
        hrvSDNN = try c.decodeIfPresent([Double].self, forKey: .hrvSDNN) ?? []
        hrvRMSSD = try c.decodeIfPresent([Double].self, forKey: .hrvRMSSD) ?? []
        restingHR = try c.decodeIfPresent([Double].self, forKey: .restingHR) ?? []
        sleepMidpoints = try c.decodeIfPresent([Date].self, forKey: .sleepMidpoints) ?? []
        yesterdayStrainRaw = try c.decodeIfPresent(Double.self, forKey: .yesterdayStrainRaw)
        yesterdayWhoopStrain = try c.decodeIfPresent(Double.self, forKey: .yesterdayWhoopStrain)
    }
}

public struct UserSettings: Codable, Equatable, Sendable {
    public var maxHeartRate: Double
    public var sleepNeed: TimeInterval
    public var mindfulGoalMinutes: Int

    public init(maxHeartRate: Double, sleepNeed: TimeInterval, mindfulGoalMinutes: Int) {
        self.maxHeartRate = maxHeartRate
        self.sleepNeed = sleepNeed
        self.mindfulGoalMinutes = mindfulGoalMinutes
    }

    public static let `default` = UserSettings(maxHeartRate: 190, sleepNeed: 8 * 3600, mindfulGoalMinutes: MindfulnessScorer.defaultGoalMinutes)

    /// 220 − age, the classic estimate used when WHOOP gives no max HR.
    public static func estimatedMaxHeartRate(age: Int?) -> Double {
        guard let age, (10...100).contains(age) else { return 190 }
        return Double(220 - age)
    }
}

// MARK: - Results

public struct StrainResult: Codable, Equatable, Sendable {
    public var score: Int
    public var raw: Double
    public var goal: Double
    public var whoopStrain: Double?
    public var zones: ZoneMinutes
    public var zoneSource: DataSource
    public var confidence: Double
    public var source: DataSource
    public var workouts: [WorkoutSummary]
}

public struct EnergyResult: Codable, Equatable, Sendable {
    public var score: Int?
    public var hrv: Double?
    public var hrvBaseline: Double?
    public var hrvKind: HRVKind
    public var restingHeartRate: Double?
    public var restingHeartRateBaseline: Double?
    public var sleepAsleep: TimeInterval?
    public var sleepInBed: TimeInterval?
    public var sleepQuality: Double?
    public var sleep: SleepSummary?
    public var respiratoryRate: Double?
    public var confidence: Double
    public var source: DataSource
    /// 7 values, oldest first, last = today.
    public var hrvWeek: [Double?]
    /// Treatise multipliers behind the score (`nil` in snapshots from older versions).
    public var qi: QiFactors? = nil
}

public struct DayMetrics: Codable, Equatable, Sendable {
    public var dayStart: Date
    public var computedAt: Date
    public var strain: StrainResult
    public var energy: EnergyResult
    public var mindfulness: MindfulnessResult
    public var steps: Double?
}
