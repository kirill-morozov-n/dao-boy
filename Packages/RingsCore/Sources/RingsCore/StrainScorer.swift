import Foundation

/// Strain ring: weighted minutes in heart-rate zones relative to a personal goal (spec § Strain).
public enum StrainScorer {
    /// Weight per zone 0…5.
    public static let weights: [Double] = [0, 1, 2, 4, 6, 8]
    /// Goal used until there are at least `minHistoryDays` of history.
    public static let defaultGoal: Double = 700
    public static let goalRange: ClosedRange<Double> = 300...1200
    public static let goalMultiplier: Double = 1.25
    public static let historyWindow = 7
    public static let minHistoryDays = 3
    /// WHOOP strain (0–21) → ring percent. Prototype: 13.6 → 68.
    public static let whoopMultiplier: Double = 5

    public static func raw(_ zones: ZoneMinutes) -> Double {
        zip(zones.minutes, weights).reduce(0) { $0 + $1.0 * $1.1 }
    }

    /// `history` = raw strain of previous days, oldest first.
    public static func goal(history: [Double]) -> Double {
        let recent = history.suffix(historyWindow)
        guard recent.count >= minHistoryDays else { return defaultGoal }
        let average = recent.reduce(0, +) / Double(recent.count)
        return min(max(average * goalMultiplier, goalRange.lowerBound), goalRange.upperBound)
    }

    public static func score(raw: Double, goal: Double) -> Int {
        guard goal > 0 else { return 0 }
        return clampPercent(raw / goal * 100)
    }

    public static func score(whoopStrain: Double) -> Int {
        clampPercent(whoopStrain * whoopMultiplier)
    }
}

func clampPercent(_ value: Double) -> Int {
    guard value.isFinite else { return 0 }
    return Int(min(max(value, 0), 100).rounded())
}
