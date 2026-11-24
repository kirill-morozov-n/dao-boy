import XCTest
@testable import RingsCore

final class StretchTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    func testEveningRoutine() {
        let list = StretchRoutine.evening
        XCTAssertEqual(list.count, 9)
        XCTAssertEqual(Set(list.map(\.id)).count, 9)
        XCTAssertEqual(list[0].amount(18), "18 сек")
        XCTAssertEqual(list[1].amount(18), "по 18 сек")
        XCTAssertEqual(list.first { $0.id == "towel" }?.amount(19), "19 раз")
    }

    func testTickAddsOneFromTheNextTime() {
        var log = StretchLog()
        XCTAssertEqual(log.target("boat"), 18)
        XCTAssertNil(log.doneAmount("boat", now: t0, calendar: calendar))
        log.toggle("boat", now: t0, calendar: calendar)
        XCTAssertEqual(log.doneAmount("boat", now: t0, calendar: calendar), 18)
        XCTAssertEqual(log.target("boat"), 19)
        XCTAssertEqual(log.target("wall"), 18)
        XCTAssertEqual(log.doneCount(now: t0, calendar: calendar), 1)
    }

    func testUntickTakesTheSecondBack() {
        var log = StretchLog()
        log.toggle("boat", now: t0, calendar: calendar)
        log.toggle("boat", now: t0.addingTimeInterval(60), calendar: calendar)
        XCTAssertNil(log.doneAmount("boat", now: t0, calendar: calendar))
        XCTAssertEqual(log.target("boat"), 18)
        XCTAssertEqual(log.doneCount(now: t0, calendar: calendar), 0)
    }

    func testNextDayStartsUntickedAndKeepsTheGrowth() {
        var log = StretchLog()
        log.toggle("boat", now: t0, calendar: calendar)
        let tomorrow = t0.addingTimeInterval(86_400)
        XCTAssertNil(log.doneAmount("boat", now: tomorrow, calendar: calendar))
        XCTAssertEqual(log.doneCount(now: tomorrow, calendar: calendar), 0)
        log.toggle("boat", now: tomorrow, calendar: calendar)
        XCTAssertEqual(log.doneAmount("boat", now: tomorrow, calendar: calendar), 19)
        XCTAssertEqual(log.target("boat"), 20)
        // Yesterday's tick can no longer be taken back by today's untick.
        log.toggle("boat", now: tomorrow, calendar: calendar)
        XCTAssertEqual(log.target("boat"), 19)
    }

    func testSurvivesCoding() throws {
        var log = StretchLog()
        log.toggle("towel", now: t0, calendar: calendar)
        let copy = try JSONDecoder().decode(StretchLog.self, from: JSONEncoder().encode(log))
        XCTAssertEqual(copy, log)
    }
}
