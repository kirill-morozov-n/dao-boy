import Foundation

/// A dated measurement (HRV, heart rate, breathing rate …).
public struct TimedValue: Codable, Equatable, Sendable {
    public var date: Date
    public var value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

// MARK: - 脈息 · pulse to breath (Su Wen 18, Nan Jing 14)

/// Beats per breath cycle, judged the way the classics count them.
/// Su Wen 18: 人一呼脈再動，一吸脈亦再動，呼吸定息脈五動…命曰平人; 一呼脈一動，一吸脈一動，曰少氣.
/// Nan Jing 14: 一呼再至曰平，三至曰離經，四至曰奪精，五至曰死.
/// Su Wen 17: 診法常以平旦 — measured at dawn, i.e. the last hours of sleep.
public enum PulseBreath {
    public enum Grade: String, Codable, Sendable {
        /// 少氣 — 1 beat per inhale and 1 per exhale.
        case shaoQi
        /// 平 — 4–5 beats per cycle (slower is fine: Qi is conserved).
        case ping
        /// 離經 — 3 beats per exhale.
        case liJing
        /// 奪精 — 4 beats per exhale.
        case duoJing
    }

    /// Breathing rate assumed when only the pulse is known: 5 × 16 = 80 bpm upper limit of 平.
    public static let assumedBreathsPerMinute = 16.0

    public static func ratio(heartRate: Double?, respiratoryRate: Double?) -> Double? {
        guard let heartRate, let respiratoryRate,
              (25...200).contains(heartRate), (4...40).contains(respiratoryRate) else { return nil }
        return heartRate / respiratoryRate
    }

    /// Qi multiplier: 1.0 for 平 and anything slower down to 2.5 beats per cycle;
    /// 少氣 (≤ 2) 0.7, 離經 (6) 0.8, 奪精 (≥ 8) 0.5, linear in between.
    public static func factor(ratio r: Double) -> Double {
        switch r {
        case ..<2: return 0.7
        case ..<2.5: return 0.7 + 0.6 * (r - 2)
        case ...5: return 1
        case ...6: return 1 - 0.2 * (r - 5)
        case ..<8: return 0.8 - 0.15 * (r - 6)
        default: return 0.5
        }
    }

    /// No breathing rate: judge the pulse alone at 16 breaths/min, only the fast side (> 80 bpm).
    public static func factor(heartRateOnly heartRate: Double) -> Double {
        let r = heartRate / assumedBreathsPerMinute
        return r <= 5 ? 1 : factor(ratio: r)
    }

    public static func grade(ratio r: Double) -> Grade {
        switch r {
        case ..<2.5: return .shaoQi
        case ...5.5: return .ping
        case ..<7.5: return .liJing
        default: return .duoJing
        }
    }
}

// MARK: - 起居有常 · regular hours (Su Wen 1)

/// Su Wen 1: 食飲有節，起居有常…度百歲乃去; 起居無節，故半百而衰也.
public enum SleepRegularity {
    public static let nights = 7
    public static let minNights = 3

    /// Standard deviation of sleep midpoints (seconds), midnight-safe: each midpoint is measured from the preceding noon.
    public static func spread(midpoints: [Date], calendar: Calendar = .current) -> TimeInterval? {
        let recent = midpoints.suffix(nights)
        guard recent.count >= minNights else { return nil }
        let offsets: [Double] = recent.map { date in
            let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
            let hours: Int = parts.hour ?? 0
            let minutes: Int = parts.minute ?? 0
            let secs: Int = parts.second ?? 0
            let seconds = Double(hours * 3600 + minutes * 60 + secs)
            let fromNoon: Double = seconds - 43_200 + 86_400
            return fromNoon.truncatingRemainder(dividingBy: 86_400)
        }
        let mean = offsets.reduce(0, +) / Double(offsets.count)
        let variance = offsets.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(offsets.count)
        return variance.squareRoot()
    }

    /// ≤ 30 min → 1.0, ≥ 90 min → 0.85.
    public static func factor(spread: TimeInterval) -> Double {
        1 - 0.15 * clamp01((spread - 30 * 60) / (60 * 60))
    }

    /// WHOOP Sleep Consistency: ≥ 80 % → 1.0, ≤ 40 % → 0.85.
    public static func factor(whoopConsistencyPct pct: Double) -> Double {
        1 - 0.15 * clamp01((80 - pct) / 40)
    }
}

// MARK: - 久臥傷氣 · long lying hurts Qi (Su Wen 23)

public enum LongLying {
    /// Time in bed beyond the sleep need: ≤ 1 h → 1.0, ≥ 3 h → 0.85.
    public static func factor(inBed: TimeInterval, need: TimeInterval) -> Double {
        1 - 0.15 * clamp01((inBed - need - 3600) / 7200)
    }
}

// MARK: - 勞則氣耗 · overwork consumes Qi (Su Wen 39)

public enum Overwork {
    /// Yesterday's strain as a share of the personal goal: ≤ 100 % → 1.0, ≥ 150 % → 0.9.
    public static func factor(load: Double) -> Double {
        1 - 0.1 * clamp01((load - 1) / 0.5)
    }

    /// WHOOP day strain: ≤ 14 («умеренно») → 1.0, 21 → 0.9.
    public static func factor(whoopStrain: Double) -> Double {
        1 - 0.1 * clamp01((whoopStrain - 14) / 7)
    }
}

// MARK: - 練功 · practice raises Qi (Ling Shu 15, Su Wen 1, Zhuangzi 15, Baopuzi 8)

/// Qigong, breathing, tai chi, yoga and meditation add Qi.
/// Unit: one full circuit of Qi through the body — Ling Shu 15: 二百七十息…一周於身，下水二刻 (2 of 100 ke = 28.8 min).
/// Breath work (行炁: breathing, qigong) counts only in the «living Qi» hours, Baopuzi 釋滯:
/// 從半夜以至日中六時為生炁，從日中至夜半六時為死炁，死炁之時，行炁無益也.
/// Meditation (Su Wen 1: 恬惔虛无，真氣從之), tai chi and yoga (Zhuangzi 15: 熊經鳥申，為壽而已) count all day.
public enum PracticeQi {
    public static let circuit: TimeInterval = 86_400 * 2 / 100
    /// Qi added by one full circuit of practice (the cap).
    public static let maxBonus = 0.15

    public static func isBreathWork(_ kind: PracticeKind) -> Bool { kind == .breathing || kind == .qigong }

    /// Practice time that counts for Qi and breath work skipped as 死炁 (after noon).
    public static func effective(_ intervals: [PracticeInterval], dayStart: Date) -> (counted: TimeInterval, skipped: TimeInterval) {
        let noon = dayStart.addingTimeInterval(12 * 3600)
        var counted: [PracticeInterval] = []
        var skipped: [PracticeInterval] = []
        for item in intervals {
            guard isBreathWork(item.kind) else { counted.append(item); continue }
            if item.start < noon { counted.append(PracticeInterval(start: item.start, end: min(item.end, noon), kind: item.kind)) }
            if item.end > noon { skipped.append(PracticeInterval(start: max(item.start, noon), end: item.end, kind: item.kind)) }
        }
        return (MindfulnessScorer.unionDuration(counted), MindfulnessScorer.unionDuration(skipped))
    }

    /// 1 + 15 % × share of one circuit, capped at one circuit.
    public static func factor(effective: TimeInterval) -> Double {
        1 + maxBonus * clamp01(effective / circuit)
    }
}

// MARK: - Factors of one day

/// The treatise multipliers of the Qi ring and the measurements behind them. `nil` measurement = no data = 1.0.
public struct QiFactors: Codable, Equatable, Sendable {
    /// 脈息: beats per breath cycle at dawn.
    public var pulseBreathRatio: Double?
    /// Pulse used when the breathing rate is missing (bpm, judged at 16 breaths/min).
    public var pulseOnly: Double?
    public var pulseBreath: Double = 1
    /// 起居有常: spread of sleep midpoints (s) or WHOOP Sleep Consistency (%).
    public var sleepSpread: TimeInterval?
    public var sleepConsistencyPct: Double?
    public var regularity: Double = 1
    /// 久臥傷氣: time in bed beyond the sleep need (s).
    public var excessInBed: TimeInterval?
    public var longLying: Double = 1
    /// 勞則氣耗: yesterday's strain share of goal, or yesterday's WHOOP strain.
    public var yesterdayLoad: Double?
    public var yesterdayWhoopStrain: Double?
    public var overwork: Double = 1
    /// 練功: practice time counted today (s) and breath work after noon that did not count (s).
    public var practiceCounted: TimeInterval?
    public var practiceSkipped: TimeInterval?
    public var practice: Double = 1

    public init() {}

    public var product: Double { pulseBreath * regularity * longLying * overwork * practice }

    public var pulseBreathGrade: PulseBreath.Grade? { pulseBreathRatio.map(PulseBreath.grade(ratio:)) }
}

// MARK: - Measurement windows

/// Apple Watch HRV/breathing come overnight; today and the baseline must use the same window.
public enum NightWindow {
    public static let padding: TimeInterval = 1800
    /// 平旦 — the last part of the main sleep (Su Wen 17).
    public static let dawnLength: TimeInterval = 2 * 3600

    /// Sleep ±30 min; without a sleep record, from 18:00 the evening before until `end`.
    public static func window(sleep: SleepSummary?, dayStart: Date, end: Date) -> DateInterval {
        guard let sleep else { return DateInterval(start: dayStart.addingTimeInterval(-6 * 3600), end: max(end, dayStart)) }
        return DateInterval(start: sleep.start.addingTimeInterval(-padding), end: max(sleep.end.addingTimeInterval(padding), sleep.start))
    }

    /// Mean inside the night window, else the mean of the calendar day `dayStart…end`.
    public static func value(samples: [TimedValue], sleep: SleepSummary?, dayStart: Date, end: Date) -> Double? {
        let night = window(sleep: sleep, dayStart: dayStart, end: end)
        if let mean = mean(samples.filter { night.contains($0.date) }) { return mean }
        return mean(samples.filter { $0.date >= dayStart && $0.date < end })
    }

    public static func dawn(sleep: SleepSummary) -> DateInterval {
        DateInterval(start: max(sleep.start, sleep.end.addingTimeInterval(-dawnLength)), end: sleep.end)
    }

    static func mean(_ samples: [TimedValue]) -> Double? {
        guard !samples.isEmpty else { return nil }
        return samples.reduce(0) { $0 + $1.value } / Double(samples.count)
    }
}

public extension SleepSummary {
    var midpoint: Date { start.addingTimeInterval(end.timeIntervalSince(start) / 2) }
}

func clamp01(_ value: Double) -> Double {
    guard value.isFinite else { return 0 }
    return min(max(value, 0), 1)
}

// MARK: - Display

/// One treatise rule as a row of the Qi screen: «ПУЛЬС : ДЫХАНИЕ · 4,2 平 · 0 %».
public struct QiRule: Equatable, Sendable {
    public var title: String
    public var value: String
    /// Effect on Qi: «−15 %», «+15 %», «0 %».
    public var effect: String
    public var source: String
}

public extension PulseBreath.Grade {
    var label: String {
        switch self {
        case .shaoQi: return "少氣 мало Ци"
        case .ping: return "平 норма"
        case .liJing: return "離經"
        case .duoJing: return "奪精"
        }
    }
}

public extension QiFactors {
    var rules: [QiRule] {
        var pulse = "—"
        if let ratio = pulseBreathRatio {
            pulse = String(format: "%.1f", ratio).replacingOccurrences(of: ".", with: ",") + " " + PulseBreath.grade(ratio: ratio).label
        } else if let pulseOnly {
            pulse = "\(Int(pulseOnly.rounded())) уд/мин"
        }
        var regular = "—"
        if let pct = sleepConsistencyPct { regular = "\(Int(pct.rounded()))%" }
        else if let spread = sleepSpread { regular = "±\(Int((spread / 60).rounded())) мин" }
        var load = "—"
        if let strain = yesterdayWhoopStrain { load = String(format: "%.1f", strain).replacingOccurrences(of: ".", with: ",") }
        else if let share = yesterdayLoad { load = "\(Int((share * 100).rounded()))% цели" }
        var practiceValue = "—"
        if let counted = practiceCounted {
            practiceValue = "\(Int((counted / 60).rounded())) мин"
            if let skipped = practiceSkipped, skipped >= 60 { practiceValue += " (+\(Int((skipped / 60).rounded())) после 12:00)" }
        }
        return [
            QiRule(title: "ПУЛЬС : ДЫХАНИЕ 脈息", value: pulse, effect: Self.effect(pulseBreath), source: "Су вэнь 17, 18 · Нань цзин 14"),
            QiRule(title: "РЕЖИМ 起居有常", value: regular, effect: Self.effect(regularity), source: "Су вэнь 1"),
            QiRule(title: "ЛИШНЕЕ В ПОСТЕЛИ 久臥", value: excessInBed.map(Display.duration) ?? "—", effect: Self.effect(longLying), source: "Су вэнь 23"),
            QiRule(title: "ВЧЕРА НАГРУЗКА 勞", value: load, effect: Self.effect(overwork), source: "Су вэнь 39"),
            QiRule(title: "ПРАКТИКА 練功", value: practiceValue, effect: Self.effect(practice), source: "Лин шу 15 · Су вэнь 1 · Баопу-цзы 8"),
        ]
    }

    static func effect(_ factor: Double) -> String {
        let percent = Int(((factor - 1) * 100).rounded())
        if percent > 0 { return "+\(percent)%" }
        if percent < 0 { return "−\(-percent)%" }
        return "0%"
    }
}
