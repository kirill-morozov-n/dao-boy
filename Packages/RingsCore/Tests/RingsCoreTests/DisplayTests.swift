import XCTest
@testable import RingsCore

final class DisplayTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return c
    }()

    func testLitCellsRoundToNearestCell() {
        XCTAssertEqual(Display.litCells(percent: 68, count: 20), 14)
        XCTAssertEqual(Display.litCells(percent: 45, count: 10), 5) // 4.5 → 5 (JS Math.round)
        XCTAssertEqual(Display.litCells(percent: 0, count: 20), 0)
        XCTAssertEqual(Display.litCells(percent: 130, count: 20), 20)
    }

    func testWhoopStrainUsesDecimalComma() {
        XCTAssertEqual(Display.whoopStrain(13.6), "13,6")
        XCTAssertEqual(Display.whoopStrain(7), "7,0")
    }

    func testSleepDurationIsHoursColonMinutes() {
        XCTAssertEqual(Display.duration(7 * 3600 + 42 * 60), "7:42")
        XCTAssertEqual(Display.duration(5 * 60), "0:05")
    }

    func testTimerIsMinutesColonSeconds() {
        XCTAssertEqual(Display.timer(0), "0:00")
        XCTAssertEqual(Display.timer(125.9), "2:05")
    }

    func testTrendArrow() {
        XCTAssertEqual(Display.arrow(58, baseline: 52), "▲")
        XCTAssertEqual(Display.arrow(54, baseline: 57), "▼")
        XCTAssertEqual(Display.arrow(52, baseline: 52), "")
        XCTAssertEqual(Display.arrow(52, baseline: nil), "")
    }

    func testHRVBarsMatchPrototypeScale() {
        // prototype: height = (v − 40) / 25 for baseline 52 → base line at 48 %
        let heights = Display.hrvBarHeights([49, 55, 47, 60, 52, 51, 58], baseline: 52)
        XCTAssertEqual(heights[0], 0.36, accuracy: 0.0001)
        XCTAssertEqual(heights[3], 0.80, accuracy: 0.0001)
        XCTAssertEqual(Display.hrvBaselineLevel, 0.48, accuracy: 0.0001)
    }

    func testHRVBarsHandleMissingDaysAndOutliers() {
        let heights = Display.hrvBarHeights([nil, 10, 200], baseline: 52)
        XCTAssertEqual(heights, [0, Display.minBarHeight, 1])
    }

    func testZoneBarWidthsAreRelativeToLongestZone() {
        let widths = Display.zoneWidths(ZoneMinutes(minutes: [300, 42, 28, 14, 6, 2]))
        XCTAssertEqual(widths.count, 5)
        XCTAssertEqual(widths[0], 1, accuracy: 0.0001)
        XCTAssertEqual(widths[1], 28.0 / 42, accuracy: 0.0001)
        XCTAssertEqual(Display.zoneWidths(.zero), [0, 0, 0, 0, 0])
    }

    func testWeekdayAndDayLabels() {
        let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 10))!
        XCTAssertEqual(Display.weekday(date, calendar: calendar), "ЧТ")
        XCTAssertEqual(Display.dayMonth(date, calendar: calendar), "12 НОЯ")
        XCTAssertEqual(Display.clock(date, calendar: calendar), "10:00")
    }
}

final class BreathingTests: XCTestCase {
    func testInhaleIsFourSecondsExhaleSix() {
        XCTAssertTrue(Breathing.state(elapsed: 0).isInhale)
        XCTAssertTrue(Breathing.state(elapsed: 3.9).isInhale)
        XCTAssertFalse(Breathing.state(elapsed: 4.1).isInhale)
        XCTAssertFalse(Breathing.state(elapsed: 9.9).isInhale)
        XCTAssertTrue(Breathing.state(elapsed: 10.1).isInhale)
    }

    func testScaleEasesBetweenHalfAndFull() {
        XCTAssertEqual(Breathing.state(elapsed: 0).scale, 0.5, accuracy: 0.0001)
        XCTAssertEqual(Breathing.state(elapsed: 2).scale, 0.75, accuracy: 0.0001)
        XCTAssertEqual(Breathing.state(elapsed: 4).scale, 1, accuracy: 0.0001)
        XCTAssertEqual(Breathing.state(elapsed: 7).scale, 0.75, accuracy: 0.0001)
        XCTAssertEqual(Breathing.state(elapsed: 9.999).scale, 0.5, accuracy: 0.001)
    }

    func testLabels() {
        XCTAssertEqual(Breathing.state(elapsed: 1).label, "ВДОХ")
        XCTAssertEqual(Breathing.state(elapsed: 5).label, "ВЫДОХ")
    }

    func testAddedMinutesAreWholeMinutesElapsed() {
        XCTAssertEqual(Breathing.addedMinutes(elapsed: 59), 0)
        XCTAssertEqual(Breathing.addedMinutes(elapsed: 61), 1)
    }
}
