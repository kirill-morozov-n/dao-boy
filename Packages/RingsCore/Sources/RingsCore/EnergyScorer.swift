import Foundation

/// Inputs for the Energy (Qi) ring. `nil` means "no data for this component".
public struct EnergyInputs: Codable, Equatable, Sendable {
    public var hrv: Double?
    public var hrvBaseline: Double?
    public var restingHR: Double?
    public var restingHRBaseline: Double?
    /// 0…1
    public var sleepQuality: Double?

    public init(hrv: Double?, hrvBaseline: Double?, restingHR: Double?, restingHRBaseline: Double?, sleepQuality: Double?) {
        self.hrv = hrv
        self.hrvBaseline = hrvBaseline
        self.restingHR = restingHR
        self.restingHRBaseline = restingHRBaseline
        self.sleepQuality = sleepQuality
    }
}

/// Qi (Energy) ring:
/// `Ци = 100 × база × M脈息 × M起居 × M久臥 × M勞` (see `QiFactors`), where
/// база = `0.4·HRV/base + 0.4·sleep + 0.2·clamp(5·(RHRbase − RHR)/RHRbase, −1, 1)` or WHOOP Recovery / 100.
/// A missing component contributes nothing, so the ring stays under-closed (spec § missing data).
public enum EnergyScorer {
    public static let hrvWeight = 0.4
    public static let sleepWeight = 0.4
    public static let restingHRWeight = 0.2
    public static let maxHRVRatio = 1.5
    /// Resting HR 1 % below baseline = +5 % of the RHR component; ±20 % saturates. Lower pulse = Qi conserved.
    public static let restingHRGain = 5.0

    /// Physiological base 0…1.2 (`nil` = no data at all).
    public static func base(_ inputs: EnergyInputs) -> Double? {
        guard inputs.hrv != nil || inputs.restingHR != nil || inputs.sleepQuality != nil else { return nil }
        var raw = 0.0
        if let hrv = inputs.hrv {
            let base = positive(inputs.hrvBaseline) ?? hrv
            let ratio = base > 0 ? hrv / base : 1
            raw += hrvWeight * min(max(ratio, 0), maxHRVRatio)
        }
        if let sleep = inputs.sleepQuality {
            raw += sleepWeight * min(max(sleep, 0), 1)
        }
        if let rhr = inputs.restingHR {
            let base = positive(inputs.restingHRBaseline) ?? rhr
            let deviation = base > 0 ? (base - rhr) / base : 0
            raw += restingHRWeight * min(max(restingHRGain * deviation, -1), 1)
        }
        return raw
    }

    /// Apple Health path: base × treatise multipliers.
    public static func score(_ inputs: EnergyInputs, factors: QiFactors = QiFactors()) -> Int? {
        base(inputs).map { clampPercent($0 * 100 * factors.product) }
    }

    /// WHOOP path: Recovery (0–100) × treatise multipliers.
    public static func score(whoopRecovery: Double, factors: QiFactors = QiFactors()) -> Int {
        clampPercent(whoopRecovery * factors.product)
    }

    /// Apple Health sleep quality: `min(1, asleep / need) × efficiency`, efficiency = asleep / in bed.
    public static func sleepQuality(asleep: TimeInterval, inBed: TimeInterval, need: TimeInterval) -> Double {
        guard asleep > 0, need > 0 else { return 0 }
        let efficiency = inBed > 0 ? min(asleep / inBed, 1) : 1
        return min(asleep / need, 1) * efficiency
    }

    private static func positive(_ value: Double?) -> Double? {
        guard let value, value > 0 else { return nil }
        return value
    }
}

/// Personal baselines: mean of the previous `window` days (today excluded by the caller).
public enum Baseline {
    public static let window = 30
    public static let minDays = 3

    /// `history` oldest first, today NOT included.
    public static func mean(history: [Double]) -> Double? {
        let recent = history.suffix(window)
        guard recent.count >= minDays else { return nil }
        return recent.reduce(0, +) / Double(recent.count)
    }
}
