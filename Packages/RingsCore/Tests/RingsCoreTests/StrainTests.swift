import XCTest
@testable import RingsCore

final class ZoneTests: XCTestCase {
    func testZoneBoundariesArePercentOfMaxHeartRate() {
        // max 200: z1 100–119, z2 120–139, z3 140–159, z4 160–179, z5 ≥180
        XCTAssertEqual(HeartRateZones.zone(bpm: 99, maxHR: 200), 0)
        XCTAssertEqual(HeartRateZones.zone(bpm: 100, maxHR: 200), 1)
        XCTAssertEqual(HeartRateZones.zone(bpm: 139, maxHR: 200), 2)
        XCTAssertEqual(HeartRateZones.zone(bpm: 140, maxHR: 200), 3)
        XCTAssertEqual(HeartRateZones.zone(bpm: 179, maxHR: 200), 4)
        XCTAssertEqual(HeartRateZones.zone(bpm: 180, maxHR: 200), 5)
        XCTAssertEqual(HeartRateZones.zone(bpm: 230, maxHR: 200), 5)
    }

    func testEachSampleLastsUntilNextSampleCappedAtFiveMinutes() {
        let t0 = Date(timeIntervalSince1970: 0)
        let samples = [
            HeartRateSample(date: t0, bpm: 185),                       // z5, next in 60 s
            HeartRateSample(date: t0.addingTimeInterval(60), bpm: 125), // z2, next in 20 min → capped 5 min
            HeartRateSample(date: t0.addingTimeInterval(60 + 1200), bpm: 150), // z3, last sample → until `end` (2 min)
        ]
        let zones = HeartRateZones.minutes(samples: samples, maxHR: 200, end: t0.addingTimeInterval(60 + 1200 + 120))
        XCTAssertEqual(zones.minutes[5], 1, accuracy: 0.001)
        XCTAssertEqual(zones.minutes[2], 5, accuracy: 0.001)
        XCTAssertEqual(zones.minutes[3], 2, accuracy: 0.001)
        XCTAssertEqual(zones.minutes[0] + zones.minutes[1] + zones.minutes[4], 0, accuracy: 0.001)
    }

    func testWhoopZoneMillisecondsConvertToMinutes() {
        let zones = ZoneMinutes(whoopMilliseconds: [0, 60_000, 120_000, 0, 0, 30_000])
        XCTAssertEqual(zones.minutes, [0, 1, 2, 0, 0, 0.5])
    }

    func testZoneMinutesAddUp() {
        let a = ZoneMinutes(minutes: [1, 2, 3, 4, 5, 6])
        let b = ZoneMinutes(minutes: [1, 1, 1, 1, 1, 1])
        XCTAssertEqual((a + b).minutes, [2, 3, 4, 5, 6, 7])
    }
}

final class StrainTests: XCTestCase {
    func testRawStrainUsesSpecWeights() {
        // weights {0:0, 1:1, 2:2, 3:4, 4:6, 5:8}
        let zones = ZoneMinutes(minutes: [100, 42, 28, 14, 6, 2])
        XCTAssertEqual(StrainScorer.raw(zones), 42 + 56 + 56 + 36 + 16, accuracy: 0.001)
    }

    func testSpecCaseOneHourZone5PlusOneHourZone2IsHighStrain() {
        // Spec: 1 h in zone 5 + 1 h walking in zone 2 → ~80–100 %
        let zones = ZoneMinutes(minutes: [0, 0, 60, 0, 0, 60])
        let raw = StrainScorer.raw(zones)
        let score = StrainScorer.score(raw: raw, goal: StrainScorer.goal(history: []))
        XCTAssertGreaterThanOrEqual(score, 80)
        XCTAssertLessThanOrEqual(score, 100)
    }

    func testGoalIsWeeklyAverageTimes125() {
        XCTAssertEqual(StrainScorer.goal(history: [400, 400, 400, 400]), 500, accuracy: 0.001)
    }

    func testGoalUsesDefaultUntilThreeDaysOfHistory() {
        XCTAssertEqual(StrainScorer.goal(history: [100, 100]), StrainScorer.defaultGoal)
    }

    func testGoalIsClampedSoLazyOrHeroicWeeksStayReasonable() {
        XCTAssertEqual(StrainScorer.goal(history: [10, 10, 10]), StrainScorer.goalRange.lowerBound)
        XCTAssertEqual(StrainScorer.goal(history: [5000, 5000, 5000]), StrainScorer.goalRange.upperBound)
    }

    func testGoalOnlyLooksAtLastSevenDays() {
        let history: [Double] = [2000, 2000, 400, 400, 400, 400, 400, 400, 400]
        XCTAssertEqual(StrainScorer.goal(history: history), 500, accuracy: 0.001)
    }

    func testScoreIsClampedTo0Through100() {
        XCTAssertEqual(StrainScorer.score(raw: 2000, goal: 500), 100)
        XCTAssertEqual(StrainScorer.score(raw: 0, goal: 500), 0)
        XCTAssertEqual(StrainScorer.score(raw: 250, goal: 500), 50)
    }

    func testWhoopStrainMapsToPrototypeScale() {
        // Prototype: «WHOOP 13,6» ↔ 68/100
        XCTAssertEqual(StrainScorer.score(whoopStrain: 13.6), 68)
        XCTAssertEqual(StrainScorer.score(whoopStrain: 21), 100)
        XCTAssertEqual(StrainScorer.score(whoopStrain: 0), 0)
    }
}
