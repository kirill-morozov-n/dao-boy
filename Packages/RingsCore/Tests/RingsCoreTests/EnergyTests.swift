import XCTest
@testable import RingsCore

final class EnergyTests: XCTestCase {
    func testPrototypeValuesGiveEightyFour() {
        // Prototype screen 03: ВСР 58 (б.52), пульс покоя 54 (б.57), сон 86 %:
        // 0.4·1.115 + 0.4·0.86 + 0.2·5·(57−54)/57 = 0.843 → 84 (was 80 before the RHR term was made to work).
        let inputs = EnergyInputs(hrv: 58, hrvBaseline: 52, restingHR: 54, restingHRBaseline: 57, sleepQuality: 0.86)
        XCTAssertEqual(EnergyScorer.score(inputs), 84)
    }

    func testLowerRestingPulseConservesQi() {
        func score(_ rhr: Double) -> Int {
            EnergyScorer.score(EnergyInputs(hrv: 52, hrvBaseline: 52, restingHR: rhr, restingHRBaseline: 57, sleepQuality: 0.9))!
        }
        XCTAssertGreaterThan(score(52), score(57))
        XCTAssertLessThan(score(62), score(57))
        XCTAssertEqual(score(57), 76) // 0.4 + 0.36 + 0
        XCTAssertEqual(score(40), 96) // saturates at +0.2
    }

    func testTreatiseFactorsMultiplyTheBase() {
        let inputs = EnergyInputs(hrv: 58, hrvBaseline: 52, restingHR: 54, restingHRBaseline: 57, sleepQuality: 0.86)
        var factors = QiFactors()
        factors.pulseBreath = PulseBreath.factor(ratio: 7) // between 離經 and 奪精
        XCTAssertEqual(EnergyScorer.score(inputs, factors: factors), 55) // 84.3 × 0.65
        factors = QiFactors()
        factors.practice = PracticeQi.factor(effective: PracticeQi.circuit)
        XCTAssertEqual(EnergyScorer.score(inputs, factors: factors), 97) // 84.3 × 1.15
        XCTAssertEqual(EnergyScorer.score(whoopRecovery: 90, factors: factors), 100) // capped
    }

    func testSpecCaseFullSleepHighHRVLowRestingHRIsAboveEighty() {
        let quality = EnergyScorer.sleepQuality(asleep: 8 * 3600, inBed: 8.4 * 3600, need: 8 * 3600)
        let inputs = EnergyInputs(hrv: 60, hrvBaseline: 54, restingHR: 52, restingHRBaseline: 56, sleepQuality: quality)
        XCTAssertGreaterThan(EnergyScorer.score(inputs)!, 80)
    }

    func testSpecCaseShortBrokenSleepLowHRVIsBelowFifty() {
        let quality = EnergyScorer.sleepQuality(asleep: 5 * 3600, inBed: 6.3 * 3600, need: 8 * 3600)
        let inputs = EnergyInputs(hrv: 40, hrvBaseline: 54, restingHR: 60, restingHRBaseline: 56, sleepQuality: quality)
        XCTAssertLessThan(EnergyScorer.score(inputs)!, 50)
    }

    func testHRVRatioIsCappedSoOneOutlierCannotMaxTheRing() {
        let inputs = EnergyInputs(hrv: 300, hrvBaseline: 50, restingHR: nil, restingHRBaseline: nil, sleepQuality: nil)
        XCTAssertEqual(EnergyScorer.score(inputs), 60) // 0.4 × 1.5
    }

    func testMissingComponentsLeaveRingUnderClosed() {
        let inputs = EnergyInputs(hrv: 52, hrvBaseline: 52, restingHR: nil, restingHRBaseline: nil, sleepQuality: nil)
        XCTAssertEqual(EnergyScorer.score(inputs), 40)
    }

    func testNoDataAtAllGivesNoScore() {
        let inputs = EnergyInputs(hrv: nil, hrvBaseline: nil, restingHR: nil, restingHRBaseline: nil, sleepQuality: nil)
        XCTAssertNil(EnergyScorer.score(inputs))
    }

    func testWithoutBaselineTodayIsItsOwnBaseline() {
        let inputs = EnergyInputs(hrv: 70, hrvBaseline: nil, restingHR: 50, restingHRBaseline: nil, sleepQuality: 1)
        XCTAssertEqual(EnergyScorer.score(inputs), 80) // 0.4·1 + 0.4·1 + 0.2·0 (no baseline → no deviation)
    }

    func testSleepQualityIsDurationVsNeedTimesEfficiency() {
        XCTAssertEqual(EnergyScorer.sleepQuality(asleep: 8 * 3600, inBed: 8 * 3600, need: 8 * 3600), 1, accuracy: 0.0001)
        XCTAssertEqual(EnergyScorer.sleepQuality(asleep: 4 * 3600, inBed: 5 * 3600, need: 8 * 3600), 0.5 * 0.8, accuracy: 0.0001)
        XCTAssertEqual(EnergyScorer.sleepQuality(asleep: 10 * 3600, inBed: 10 * 3600, need: 8 * 3600), 1, accuracy: 0.0001)
        XCTAssertEqual(EnergyScorer.sleepQuality(asleep: 0, inBed: 0, need: 8 * 3600), 0, accuracy: 0.0001)
    }

    func testWhoopRecoveryIsUsedDirectly() {
        XCTAssertEqual(EnergyScorer.score(whoopRecovery: 73), 73)
        XCTAssertEqual(EnergyScorer.score(whoopRecovery: 140), 100)
    }
}

final class BaselineTests: XCTestCase {
    func testBaselineIsMeanOfLastThirtyDaysExcludingToday() {
        let history = Array(repeating: 100.0, count: 10) + Array(repeating: 50.0, count: 30)
        XCTAssertEqual(Baseline.mean(history: history)!, 50, accuracy: 0.0001)
    }

    func testBaselineNeedsThreeDays() {
        XCTAssertNil(Baseline.mean(history: [50, 60]))
        XCTAssertEqual(Baseline.mean(history: [50, 60, 70])!, 60, accuracy: 0.0001)
    }
}

final class ConfidenceTests: XCTestCase {
    func testBlocksAreRoundedFifths() {
        XCTAssertEqual(Confidence.blocks(0), 0)
        XCTAssertEqual(Confidence.blocks(0.79), 4)
        XCTAssertEqual(Confidence.blocks(0.6), 3)
        XCTAssertEqual(Confidence.blocks(1.4), 5)
    }

    func testStrainConfidenceIsShareOfHoursWithHeartRate() {
        let start = Date(timeIntervalSince1970: 0)
        // samples in hours 0, 1, 3 of a 4-hour window → 3/4
        let samples = [0.2, 1.5, 3.9].map { HeartRateSample(date: start.addingTimeInterval($0 * 3600), bpm: 70) }
        XCTAssertEqual(Confidence.strain(heartRate: samples, from: start, to: start.addingTimeInterval(4 * 3600)), 0.75, accuracy: 0.0001)
    }

    func testEnergyConfidenceWeighsComponentsAndBaselineMaturity() {
        let full = EnergyInputs(hrv: 50, hrvBaseline: 50, restingHR: 50, restingHRBaseline: 50, sleepQuality: 0.8)
        XCTAssertEqual(Confidence.energy(full, baselineDays: 14), 1, accuracy: 0.0001)
        XCTAssertEqual(Confidence.energy(full, baselineDays: 0), 0, accuracy: 0.0001)
        let noSleep = EnergyInputs(hrv: 50, hrvBaseline: 50, restingHR: 50, restingHRBaseline: 50, sleepQuality: nil)
        XCTAssertEqual(Confidence.energy(noSleep, baselineDays: 7), 0.6, accuracy: 0.0001)
    }

    func testWhoopRecoveryConfidence() {
        XCTAssertEqual(Confidence.whoopRecovery(calibrating: false), 1)
        XCTAssertEqual(Confidence.whoopRecovery(calibrating: true), 0.6)
    }
}
