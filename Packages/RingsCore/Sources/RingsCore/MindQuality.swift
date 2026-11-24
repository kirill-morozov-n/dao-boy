import Foundation

/// How a practice is credited in the Mindfulness ring, from pulse and breath measured during it.
/// Breath is counted in heartbeats, as the Baopuzi does (釋滯: 以心數至一百二十…漸習轉增其心數); an ordinary person
/// has 4–5 beats per breath (Su Wen 18), the «true man» breathes deep (Zhuangzi 6: 其息深深。真人之息以踵，眾人之息以喉).
/// The calm reference is the dawn pulse (Su Wen 17: 平旦…陰氣未動，陽氣未散); Su Wen 1: 恬惔虛无，真氣從之.
public enum MindQuality {
    public static let ordinaryBeatsPerBreath = 5.0
    public static let deepBeatsPerBreath = 10.0
    public static let minQuality = 0.8
    public static let maxQuality = 1.5

    /// 5 beats per breath (ordinary) → 1.0, 10 (twice as long) → 1.25; never a penalty.
    public static func breath(beatsPerBreath r: Double) -> Double {
        1 + 0.25 * clamp01((r - ordinaryBeatsPerBreath) / (deepBeatsPerBreath - ordinaryBeatsPerBreath))
    }

    public static func isSitting(_ kind: PracticeKind) -> Bool { kind == .meditation || kind == .breathing }

    /// Pulse during practice minus dawn pulse.
    /// Sitting: ≤ 0 → 1.1, +10 → 1.0, ≥ +25 → 0.85. Moving (qigong, tai chi, yoga — 不妄作勞): ≤ +30 → 1.0, ≥ +60 → 0.85.
    public static func heart(delta: Double, kind: PracticeKind) -> Double {
        if isSitting(kind) {
            if delta <= 10 { return 1.1 - 0.01 * max(delta, 0) }
            return 1 - 0.15 * clamp01((delta - 10) / 15)
        }
        return 1 - 0.15 * clamp01((delta - 30) / 30)
    }

    /// HRV (SDNN) during practice vs. personal baseline: ≤ 0.7 → 0.9, 1.0 → 1.0, ≥ 1.3 → 1.15.
    public static func hrv(ratio: Double) -> Double {
        if ratio >= 1 { return 1 + 0.15 * clamp01((ratio - 1) / 0.3) }
        return 1 - 0.1 * clamp01((1 - ratio) / 0.3)
    }

    public static func beatsPerBreath(_ p: PracticeInterval) -> Double? {
        guard let hr = p.averageHeartRate, let rr = p.breathsPerMinute, (25...200).contains(hr), (2...40).contains(rr) else { return nil }
        return hr / rr
    }

    public static func quality(_ p: PracticeInterval, restingHeartRate: Double?, hrvBaseline: Double?) -> Double {
        var q = 1.0
        if let r = beatsPerBreath(p) { q *= breath(beatsPerBreath: r) }
        if let hr = p.averageHeartRate, let rest = restingHeartRate, rest > 0 { q *= heart(delta: hr - rest, kind: p.kind) }
        if let sdnn = p.hrvSDNN, let base = hrvBaseline, base > 0 { q *= Self.hrv(ratio: sdnn / base) }
        return min(max(q, minQuality), maxQuality)
    }
}

/// Breathing rate from beat-to-beat intervals: the pulse speeds up on the inhale and slows on the exhale
/// (respiratory sinus arrhythmia), so each oscillation of the instantaneous heart rate is one breath.
public enum BreathEstimate {
    public static let minSeconds: TimeInterval = 60
    static let sampleRate = 4.0

    /// `beatTimes` — seconds of each heartbeat from the start of the series. `nil` if too short or implausible.
    public static func breathsPerMinute(beatTimes: [TimeInterval]) -> Double? {
        let times = beatTimes.sorted()
        guard times.count >= 40, let first = times.first, let last = times.last, last - first >= minSeconds else { return nil }
        // Instantaneous heart rate at the midpoint of each interval, skipping artefacts.
        var points: [(t: Double, hr: Double)] = []
        for (a, b) in zip(times, times.dropFirst()) {
            let interval = b - a
            guard (0.3...2.0).contains(interval) else { continue }
            points.append(((a + b) / 2, 60 / interval))
        }
        guard points.count >= 30 else { return nil }
        // Resample evenly.
        let dt = 1 / sampleRate
        var series: [Double] = []
        var j = 0
        var t = points[0].t
        while t <= points[points.count - 1].t {
            while j + 1 < points.count && points[j + 1].t < t { j += 1 }
            let p0 = points[j], p1 = points[min(j + 1, points.count - 1)]
            let k = p1.t > p0.t ? (t - p0.t) / (p1.t - p0.t) : 0
            series.append(p0.hr + (p1.hr - p0.hr) * min(max(k, 0), 1))
            t += dt
        }
        // Remove slow drift (20 s window) and smooth (1.5 s window), then count upward zero crossings.
        let detrended = zip(series, movingAverage(series, window: Int(20 * sampleRate))).map { $0 - $1 }
        let smooth = movingAverage(detrended, window: Int(1.5 * sampleRate))
        var crossings = 0
        var lastCrossing = -Double.infinity
        for i in 1..<smooth.count where smooth[i - 1] < 0 && smooth[i] >= 0 {
            let time = Double(i) * dt
            if time - lastCrossing >= 2 { crossings += 1; lastCrossing = time } // ≤ 30 breaths/min
        }
        let minutes = Double(smooth.count) * dt / 60
        let rate = Double(crossings) / minutes
        return (3...30).contains(rate) ? rate : nil
    }

    static func movingAverage(_ values: [Double], window: Int) -> [Double] {
        guard window > 1, !values.isEmpty else { return values }
        let half = window / 2
        var prefix = [0.0]
        for v in values { prefix.append(prefix[prefix.count - 1] + v) }
        return values.indices.map { i in
            let lo = max(0, i - half), hi = min(values.count, i + half + 1)
            return (prefix[hi] - prefix[lo]) / Double(hi - lo)
        }
    }
}
