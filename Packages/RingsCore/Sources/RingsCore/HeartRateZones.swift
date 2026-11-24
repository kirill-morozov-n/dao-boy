import Foundation

/// A single heart-rate reading (beats per minute).
public struct HeartRateSample: Codable, Equatable, Sendable {
    public var date: Date
    public var bpm: Double

    public init(date: Date, bpm: Double) {
        self.date = date
        self.bpm = bpm
    }
}

/// Minutes spent in heart-rate zones 0…5 (index = zone).
public struct ZoneMinutes: Codable, Equatable, Sendable {
    public var minutes: [Double]

    public init(minutes: [Double] = Array(repeating: 0, count: 6)) {
        precondition(minutes.count == 6, "ZoneMinutes needs exactly 6 values (zones 0…5)")
        self.minutes = minutes
    }

    /// WHOOP `zone_durations` are milliseconds for zones 0…5.
    public init(whoopMilliseconds: [Double]) {
        self.init(minutes: whoopMilliseconds.map { $0 / 60_000 })
    }

    public static let zero = ZoneMinutes()

    /// Total minutes in zones 1…5 (zone 0 is "below 50 % of max HR").
    public var activeMinutes: Double { minutes.dropFirst().reduce(0, +) }

    public static func + (lhs: ZoneMinutes, rhs: ZoneMinutes) -> ZoneMinutes {
        ZoneMinutes(minutes: zip(lhs.minutes, rhs.minutes).map(+))
    }
}

public enum HeartRateZones {
    /// A sample "lasts" until the next one, but never longer than this.
    public static let maxSampleDuration: TimeInterval = 5 * 60

    /// Zone by percent of max HR: z1 50–60 %, z2 60–70 %, z3 70–80 %, z4 80–90 %, z5 ≥ 90 %, z0 below 50 %.
    public static func zone(bpm: Double, maxHR: Double) -> Int {
        guard maxHR > 0 else { return 0 }
        let percent = bpm * 100 / maxHR
        if percent < 50 { return 0 }
        return min(5, Int((percent - 50) / 10) + 1)
    }

    /// Integrates samples into zone minutes. The last sample lasts until `end` (still capped).
    public static func minutes(samples: [HeartRateSample], maxHR: Double, end: Date) -> ZoneMinutes {
        let sorted = samples.sorted { $0.date < $1.date }
        var result = ZoneMinutes()
        for (index, sample) in sorted.enumerated() {
            let next = index + 1 < sorted.count ? sorted[index + 1].date : end
            let duration = min(max(0, next.timeIntervalSince(sample.date)), maxSampleDuration)
            result.minutes[zone(bpm: sample.bpm, maxHR: maxHR)] += duration / 60
        }
        return result
    }
}
