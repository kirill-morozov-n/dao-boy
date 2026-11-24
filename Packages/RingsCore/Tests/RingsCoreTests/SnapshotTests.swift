import Foundation
import XCTest
@testable import RingsCore

final class SnapshotTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return calendar
    }()

    private func snapshot(computedAt: Date) -> DaySnapshot {
        let dayStart = calendar.startOfDay(for: computedAt)
        let metrics = DayEngine.compute(dayStart: dayStart, now: computedAt, health: HealthDay(), whoop: nil,
                                        history: MetricHistory(), settings: .default, calendar: calendar)
        return DaySnapshot(metrics: metrics, appearance: Appearance(), whoopConnected: false)
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    func testPhoneSnapshotFromTwoHoursAgoTodayIsCurrent() {
        let phone = snapshot(computedAt: date(13, 8))
        XCTAssertTrue(phone.isCurrent(now: date(13, 10), calendar: calendar))
    }

    func testPhoneSnapshotOlderThanSixHoursIsNotCurrent() {
        let phone = snapshot(computedAt: date(13, 8))
        XCTAssertFalse(phone.isCurrent(now: date(13, 14, 1), calendar: calendar))
    }

    func testYesterdaysPhoneSnapshotIsNotCurrentAfterMidnight() {
        let phone = snapshot(computedAt: date(12, 23, 30))
        XCTAssertFalse(phone.isCurrent(now: date(13, 0, 10), calendar: calendar))
    }
}
