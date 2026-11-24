import XCTest
@testable import RingsCore

/// Mindfulness depends on pulse and breath during practice:
/// Baopuzi 8 (以心數 — breath counted in heartbeats), Su Wen 18 (4–5 beats per breath = ordinary),
/// Zhuangzi 6 (其息深深。真人之息以踵), Su Wen 17 (平旦 pulse = calm reference), Su Wen 1 (不妄作勞).
final class MindQualityTests: XCTestCase {
    func testDeeperBreathCountedInHeartbeatsAddsCredit() {
        XCTAssertEqual(MindQuality.breath(beatsPerBreath: 4), 1)
        XCTAssertEqual(MindQuality.breath(beatsPerBreath: 5), 1)
        XCTAssertEqual(MindQuality.breath(beatsPerBreath: 7.5), 1.125, accuracy: 0.0001)
        XCTAssertEqual(MindQuality.breath(beatsPerBreath: 10), 1.25, accuracy: 0.0001)
        XCTAssertEqual(MindQuality.breath(beatsPerBreath: 30), 1.25, accuracy: 0.0001)
    }

    func testSittingPracticeRewardsDawnCalmPulse() {
        XCTAssertEqual(MindQuality.heart(delta: -3, kind: .meditation), 1.1, accuracy: 0.0001)
        XCTAssertEqual(MindQuality.heart(delta: 0, kind: .breathing), 1.1, accuracy: 0.0001)
        XCTAssertEqual(MindQuality.heart(delta: 10, kind: .meditation), 1.0, accuracy: 0.0001)
        XCTAssertEqual(MindQuality.heart(delta: 25, kind: .meditation), 0.85, accuracy: 0.0001)
        XCTAssertEqual(MindQuality.heart(delta: 40, kind: .meditation), 0.85, accuracy: 0.0001)
    }

    func testMovingPracticeOnlyPenalisesOverexertion() {
        XCTAssertEqual(MindQuality.heart(delta: -5, kind: .qigong), 1)
        XCTAssertEqual(MindQuality.heart(delta: 20, kind: .taiChi), 1)
        XCTAssertEqual(MindQuality.heart(delta: 45, kind: .yoga), 0.925, accuracy: 0.0001)
        XCTAssertEqual(MindQuality.heart(delta: 60, kind: .qigong), 0.85, accuracy: 0.0001)
    }

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testWithoutDataTheRingIsMinutesAsBefore() {
        let result = MindfulnessScorer.compute(intervals: [PracticeInterval(start: t0, end: t0.addingTimeInterval(600), kind: .meditation)],
                                               goalMinutes: 20)
        XCTAssertEqual(result.minutes, 10)
        XCTAssertEqual(result.creditedMinutes, 10)
        XCTAssertEqual(result.score, 50)
        XCTAssertNil(result.sessions[0].quality)
    }

    func testDeepCalmSessionIsCreditedMore() {
        // 16 min, pulse 60 at 6 breaths/min (r = 10 → ×1.25), dawn pulse 70 (Δ −10 → ×1.1) → q 1.375 → 22 min credited.
        let session = PracticeInterval(start: t0, end: t0.addingTimeInterval(16 * 60), kind: .breathing,
                                       averageHeartRate: 60, breathsPerMinute: 6)
        let result = MindfulnessScorer.compute(intervals: [session], goalMinutes: 20, restingHeartRate: 70)
        XCTAssertEqual(result.minutes, 16)
        XCTAssertEqual(result.creditedMinutes, 22)
        XCTAssertEqual(result.score, 100) // 22 of 20 → capped
        XCTAssertEqual(result.sessions[0].beatsPerBreath ?? 0, 10, accuracy: 0.0001)
        XCTAssertEqual(result.sessions[0].quality ?? 0, 1.375, accuracy: 0.0001)
        XCTAssertEqual(result.sessions[0].heartRate, 60)
    }

    func testAgitatedSittingSessionIsCreditedLess() {
        let session = PracticeInterval(start: t0, end: t0.addingTimeInterval(20 * 60), kind: .meditation, averageHeartRate: 85)
        let result = MindfulnessScorer.compute(intervals: [session], goalMinutes: 20, restingHeartRate: 55)
        XCTAssertEqual(result.creditedMinutes, 17) // 20 × 0.85
        XCTAssertEqual(result.score, 85)
    }

    func testOverlapCountsTimeOnceWithTheBestQuality() {
        let calm = PracticeInterval(start: t0, end: t0.addingTimeInterval(20 * 60), kind: .meditation, averageHeartRate: 55)
        let plain = PracticeInterval(start: t0.addingTimeInterval(10 * 60), end: t0.addingTimeInterval(30 * 60), kind: .meditation)
        let result = MindfulnessScorer.compute(intervals: [calm, plain], goalMinutes: 60, restingHeartRate: 55)
        XCTAssertEqual(result.minutes, 30)
        XCTAssertEqual(result.creditedMinutes, 32) // 20 × 1.1 + 10 × 1.0
    }
}

final class DayEngineMindTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return c
    }()
    private var dayStart: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 18))! }
    private func at(_ h: Double) -> Date { dayStart.addingTimeInterval(h * 3600) }

    private func compute(health: HealthDay, whoop: WhoopDay?) -> DayMetrics {
        DayEngine.compute(dayStart: dayStart, now: at(22), health: health, whoop: whoop,
                          history: MetricHistory(), settings: .default, calendar: calendar)
    }

    func testWhoopMeditationUsesItsAverageHeartRate() {
        let whoop = WhoopDay(date: "2026-11-18", cycle: nil, recovery: nil, sleep: nil,
                             workouts: [WhoopWorkout(id: "m", start: at(8), end: at(8) + 20 * 60, sport: "meditation", strain: 1,
                                                     averageHeartRate: 55, maxHeartRate: 60, zoneMs: [])])
        let mind = compute(health: HealthDay(dawnHeartRate: 57), whoop: whoop).mindfulness
        XCTAssertEqual(mind.sessions.first?.heartRate, 55)
        XCTAssertEqual(mind.sessions.first?.quality ?? 0, 1.1, accuracy: 0.0001)
        XCTAssertEqual(mind.creditedMinutes, 22)
    }

    func testWatchSessionPulseFromSamplesAndBreathFromPacer() {
        let start = at(7)
        let samples = stride(from: 0.0, through: 600, by: 60).map { HeartRateSample(date: start.addingTimeInterval($0), bpm: 60) }
        let session = PracticeInterval(start: start, end: start.addingTimeInterval(600), kind: .meditation, breathsPerMinute: 6)
        let mind = compute(health: HealthDay(heartRate: samples, practices: [session], dawnHeartRate: 57), whoop: nil).mindfulness
        XCTAssertEqual(mind.sessions.first?.beatsPerBreath ?? 0, 10, accuracy: 0.0001)
        XCTAssertEqual(mind.sessions.first?.quality ?? 0, 1.25 * 1.07, accuracy: 0.0001) // Δ +3 → 1.07
    }

    func testBreathFromHealthRespiratorySamples() {
        let start = at(9)
        let health = HealthDay(heartRate: [HeartRateSample(date: start, bpm: 64), HeartRateSample(date: start + 300, bpm: 64)],
                               practices: [PracticeInterval(start: start, end: start + 600, kind: .qigong)],
                               respiratorySamples: [TimedValue(date: start + 120, value: 8)])
        let session = compute(health: health, whoop: nil).mindfulness.sessions.first
        XCTAssertEqual(session?.beatsPerBreath ?? 0, 8, accuracy: 0.0001)
    }

    func testClipKeepsPulseAndBreath() {
        let interval = PracticeInterval(start: at(-0.5), end: at(0.5), kind: .breathing, averageHeartRate: 58, breathsPerMinute: 5)
        let clipped = DayEngine.clip(interval, from: dayStart, to: at(24))
        XCTAssertEqual(clipped?.averageHeartRate, 58)
        XCTAssertEqual(clipped?.breathsPerMinute, 5)
    }
}

final class MindHRVAndBreathEstimateTests: XCTestCase {
    func testHRVDuringPracticeAgainstBaseline() {
        XCTAssertEqual(MindQuality.hrv(ratio: 1), 1)
        XCTAssertEqual(MindQuality.hrv(ratio: 1.3), 1.15, accuracy: 0.0001)
        XCTAssertEqual(MindQuality.hrv(ratio: 2), 1.15, accuracy: 0.0001)
        XCTAssertEqual(MindQuality.hrv(ratio: 0.85), 0.95, accuracy: 0.0001)
        XCTAssertEqual(MindQuality.hrv(ratio: 0.5), 0.9, accuracy: 0.0001)
    }

    func testQualityIsCapped() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let best = PracticeInterval(start: t0, end: t0 + 600, kind: .meditation, averageHeartRate: 50, breathsPerMinute: 4, hrvSDNN: 100)
        let q = MindQuality.quality(best, restingHeartRate: 70, hrvBaseline: 40)
        XCTAssertEqual(q, MindQuality.maxQuality, accuracy: 0.0001)
    }

    /// Beat times of a heart whose rate swings with breathing (respiratory sinus arrhythmia).
    private func beats(breathsPerMinute: Double, meanHR: Double, swing: Double, seconds: Double) -> [TimeInterval] {
        var t = 0.0
        var result: [TimeInterval] = []
        while t < seconds {
            result.append(t)
            let hr = meanHR + swing * sin(2 * .pi * t * breathsPerMinute / 60)
            t += 60 / hr
        }
        return result
    }

    func testBreathingRateFromHeartbeatSeries() {
        XCTAssertEqual(BreathEstimate.breathsPerMinute(beatTimes: beats(breathsPerMinute: 6, meanHR: 62, swing: 6, seconds: 300))!, 6, accuracy: 0.6)
        XCTAssertEqual(BreathEstimate.breathsPerMinute(beatTimes: beats(breathsPerMinute: 12, meanHR: 70, swing: 4, seconds: 180))!, 12, accuracy: 1)
    }

    func testTooShortSeriesGivesNothing() {
        XCTAssertNil(BreathEstimate.breathsPerMinute(beatTimes: beats(breathsPerMinute: 6, meanHR: 60, swing: 5, seconds: 30)))
    }
}

final class PracticeDetailDisplayTests: XCTestCase {
    func testDetailLine() {
        let session = PracticeSession(start: Date(), kind: .meditation, minutes: 16, heartRate: 58.4, beatsPerBreath: 9.73, quality: 1.214)
        XCTAssertEqual(Display.practiceDetail(session), "♥58 · 9,7 уд/дых · ×1,21")
        XCTAssertNil(Display.practiceDetail(PracticeSession(start: Date(), kind: .yoga, minutes: 5)))
    }
}
