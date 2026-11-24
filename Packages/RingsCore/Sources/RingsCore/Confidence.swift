import Foundation

/// Data-completeness score 0…1, shown as 5 blocks («ДОСТОВЕРНОСТЬ»).
public enum Confidence {
    public static let blockCount = 5
    /// Days of history after which Energy baselines are considered mature.
    public static let matureBaselineDays = 7.0

    public static func blocks(_ value: Double) -> Int {
        Int((min(max(value, 0), 1) * Double(blockCount)).rounded())
    }

    /// Share of whole hours in `from…to` that contain at least one heart-rate sample.
    public static func strain(heartRate samples: [HeartRateSample], from: Date, to: Date) -> Double {
        let span = to.timeIntervalSince(from)
        guard span > 0 else { return 0 }
        let hours = Int((span / 3600).rounded(.up))
        var covered = Set<Int>()
        for sample in samples where sample.date >= from && sample.date < to {
            covered.insert(Int(sample.date.timeIntervalSince(from) / 3600))
        }
        return Double(covered.count) / Double(hours)
    }

    public static func energy(_ inputs: EnergyInputs, baselineDays: Int) -> Double {
        var present = 0.0
        if inputs.hrv != nil { present += EnergyScorer.hrvWeight }
        if inputs.sleepQuality != nil { present += EnergyScorer.sleepWeight }
        if inputs.restingHR != nil { present += EnergyScorer.restingHRWeight }
        return present * min(1, Double(baselineDays) / matureBaselineDays)
    }

    public static func whoopRecovery(calibrating: Bool) -> Double {
        calibrating ? 0.6 : 1
    }
}
