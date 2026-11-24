import XCTest
@testable import RingsCore

final class MindfulnessTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func interval(_ startMin: Double, _ minutes: Double, _ kind: PracticeKind = .meditation) -> PracticeInterval {
        PracticeInterval(start: t0.addingTimeInterval(startMin * 60), end: t0.addingTimeInterval((startMin + minutes) * 60), kind: kind)
    }

    func testSpecCaseTwentyMinutesClosesTheRing() {
        let result = MindfulnessScorer.compute(intervals: [interval(0, 20)], goalMinutes: 20)
        XCTAssertEqual(result.score, 100)
    }

    func testSpecCaseOneFiveMinuteSessionIsQuarter() {
        XCTAssertEqual(MindfulnessScorer.compute(intervals: [interval(0, 5)], goalMinutes: 20).score, 25)
    }

    func testSpecCaseNoPracticeIsZero() {
        let result = MindfulnessScorer.compute(intervals: [], goalMinutes: 20)
        XCTAssertEqual(result.score, 0)
        XCTAssertEqual(result.minutes, 0)
    }

    func testPrototypeNineMinutesIsFortyFivePercent() {
        let result = MindfulnessScorer.compute(intervals: [interval(0, 5, .breathing), interval(390, 4, .qigong)], goalMinutes: 20)
        XCTAssertEqual(result.minutes, 9)
        XCTAssertEqual(result.score, 45)
    }

    func testOverlappingPracticesAreNotCountedTwice() {
        // meditation 0–10 recorded inside a qigong workout 5–25 → union 0–25
        let result = MindfulnessScorer.compute(intervals: [interval(0, 10), interval(5, 20, .qigong)], goalMinutes: 20)
        XCTAssertEqual(result.minutes, 25)
    }

    func testScoreIsCappedAtHundred() {
        XCTAssertEqual(MindfulnessScorer.compute(intervals: [interval(0, 90)], goalMinutes: 20).score, 100)
    }

    func testSessionsListKeepsEachPracticeSortedWithAtLeastOneMinute() {
        let result = MindfulnessScorer.compute(intervals: [interval(390, 4, .qigong), interval(0, 0.3, .breathing)], goalMinutes: 20)
        XCTAssertEqual(result.sessions.map(\.kind), [.breathing, .qigong])
        XCTAssertEqual(result.sessions.map(\.minutes), [1, 4])
    }

    func testKindTitlesMatchPrototype() {
        XCTAssertEqual(PracticeKind.breathing.title, "Дыхание")
        XCTAssertEqual(PracticeKind.qigong.title, "Цигун")
        XCTAssertEqual(PracticeKind.meditation.title, "Медитация")
        XCTAssertEqual(PracticeKind.taiChi.title, "Тай-чи")
        XCTAssertEqual(PracticeKind.yoga.title, "Йога")
    }
}
