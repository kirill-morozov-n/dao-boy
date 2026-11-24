import XCTest
@testable import RingsCore

final class SessionMergeTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_795_000_000)
    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }
    private let sessionId = UUID()

    private func ours(_ from: Double, _ to: Double) -> WorkoutSummary {
        WorkoutSummary(start: at(from), end: at(to), title: "Силовая", source: .appleHealth,
                       origin: .rings, detail: "A · ЗАЛ", sessionId: sessionId, kcal: 210)
    }

    private func whoop(_ from: Double, _ to: Double, title: String = "Силовая") -> WorkoutSummary {
        WorkoutSummary(start: at(from), end: at(to), title: title, strain: 8.4, averageHeartRate: 121, maxHeartRate: 158,
                       source: .whoop, origin: .whoop)
    }

    // MARK: Same session

    func testSameSessionNeedsHalfOfTheShorter() {
        XCTAssertTrue(SessionMerge.sameSession(at(0), at(60), at(0), at(60)))
        XCTAssertTrue(SessionMerge.sameSession(at(0), at(60), at(30), at(90)))
        XCTAssertFalse(SessionMerge.sameSession(at(0), at(60), at(31), at(91)))
        XCTAssertTrue(SessionMerge.sameSession(at(0), at(120), at(50), at(70)), "a short record inside a long one")
        XCTAssertFalse(SessionMerge.sameSession(at(0), at(60), at(60), at(120)), "back to back")
        XCTAssertFalse(SessionMerge.sameSession(at(0), at(0), at(0), at(60)), "empty record")
    }

    // MARK: Workouts

    func testImportedCopyBecomesOneRow() {
        let merged = SessionMerge.workouts(health: [ours(0, 55)], whoop: [whoop(0, 55, title: "Активность")])
        XCTAssertEqual(merged.count, 1)
        let row = merged[0]
        XCTAssertEqual(row.source, .whoop)
        XCTAssertEqual(row.strain, 8.4)
        XCTAssertEqual(row.averageHeartRate, 121)
        XCTAssertEqual(row.title, "Силовая")
        XCTAssertEqual(row.detail, "A · ЗАЛ")
        XCTAssertEqual(row.sessionId, sessionId)
        XCTAssertEqual(row.origin, .rings)
        XCTAssertEqual(row.kcal, 210)
    }

    func testWhoopAutoDetectedBoundsStillMatch() {
        let merged = SessionMerge.workouts(health: [ours(0, 55)], whoop: [whoop(6, 49)])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].start, at(6))
        XCTAssertEqual(merged[0].sessionId, sessionId)
    }

    func testAdjacentSessionsStaySeparate() {
        let run = WorkoutSummary(start: at(60), end: at(100), title: "Бег", source: .appleHealth, origin: .other)
        let merged = SessionMerge.workouts(health: [run, ours(0, 55)], whoop: [whoop(0, 55)])
        XCTAssertEqual(merged.map(\.title), ["Силовая", "Бег"])
        XCTAssertEqual(merged.map(\.source), [.whoop, .appleHealth])
    }

    func testForeignHealthWorkoutKeepsWhoopTitle() {
        let watch = WorkoutSummary(start: at(0), end: at(40), title: "Ходьба", averageHeartRate: 99, source: .appleHealth, origin: .other)
        let merged = SessionMerge.workouts(health: [watch], whoop: [whoop(0, 40, title: "Бег")])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].title, "Бег")
        XCTAssertNil(merged[0].sessionId)
        XCTAssertEqual(merged[0].origin, .whoop)
        XCTAssertEqual(merged[0].averageHeartRate, 121)
    }

    func testHealthDuplicatesWithoutWhoopPreferOurs() {
        // Offline: WHOOP's copy in Apple Health is read back next to our own record.
        let copy = WorkoutSummary(start: at(1), end: at(54), title: "Силовая", averageHeartRate: 120, maxHeartRate: 150,
                                  source: .appleHealth, origin: .whoop)
        let merged = SessionMerge.workouts(health: [copy, ours(0, 55)], whoop: [])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].origin, .rings)
        XCTAssertEqual(merged[0].sessionId, sessionId)
        XCTAssertEqual(merged[0].averageHeartRate, 120, "the pulse of the dropped copy is kept")
        XCTAssertEqual(merged[0].start, at(0))
    }

    func testHealthDuplicatesPreferTheOneWithPulse() {
        let plain = WorkoutSummary(start: at(0), end: at(50), title: "Силовая", source: .appleHealth, origin: .other)
        let measured = WorkoutSummary(start: at(0), end: at(48), title: "Силовая", averageHeartRate: 117, source: .appleHealth, origin: .other)
        let merged = SessionMerge.workouts(health: [plain, measured], whoop: [])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].end, at(48))
    }

    func testOneWhoopWorkoutTakesOnlyOneLocal() {
        let merged = SessionMerge.workouts(health: [ours(0, 30), ours(100, 130)], whoop: [whoop(0, 30)])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged.map(\.source), [.whoop, .appleHealth])
    }

    func testNothingToMerge() {
        XCTAssertTrue(SessionMerge.workouts(health: [], whoop: []).isEmpty)
        XCTAssertEqual(SessionMerge.workouts(health: [], whoop: [whoop(10, 20), whoop(0, 5)]).map(\.start), [at(0), at(10)])
    }

    // MARK: Practices

    func testOurOwnPracticeKeepsItsKindAndBreathAndTakesWhoopPulse() {
        let mine = PracticeInterval(start: at(0), end: at(20), kind: .breathing, breathsPerMinute: 6, kindIsExplicit: true)
        let theirs = PracticeInterval(start: at(1), end: at(19), kind: .meditation, averageHeartRate: 58)
        let merged = SessionMerge.practices(health: [mine], whoop: [theirs])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].kind, .breathing)
        XCTAssertEqual(merged[0].breathsPerMinute, 6)
        XCTAssertEqual(merged[0].averageHeartRate, 58)
        XCTAssertEqual(merged[0].start, at(0))
        XCTAssertEqual(merged[0].end, at(20))
    }

    func testGuessedKindYieldsToWhoopButMeasurementsSurvive() {
        // A mind-and-body workout from another app: Apple Health only lets us guess «qigong».
        let guessed = PracticeInterval(start: at(0), end: at(20), kind: .qigong, breathsPerMinute: 7, hrvSDNN: 61)
        let theirs = PracticeInterval(start: at(1), end: at(19), kind: .meditation, averageHeartRate: 58)
        let merged = SessionMerge.practices(health: [guessed], whoop: [theirs])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].kind, .meditation)
        XCTAssertEqual(merged[0].start, at(1))
        XCTAssertEqual(merged[0].breathsPerMinute, 7)
        XCTAssertEqual(merged[0].hrvSDNN, 61)
        XCTAssertEqual(merged[0].averageHeartRate, 58)
    }

    func testTwoGuessedRecordsOfOneWhoopPracticeCountOnce() {
        let sample = PracticeInterval(start: at(0), end: at(20), kind: .meditation)
        let workout = PracticeInterval(start: at(0), end: at(20), kind: .qigong)
        let theirs = PracticeInterval(start: at(0), end: at(20), kind: .yoga, averageHeartRate: 70)
        XCTAssertEqual(SessionMerge.practices(health: [sample, workout], whoop: [theirs]).map(\.kind), [.yoga])
    }

    func testUnmatchedPracticesPassThroughInOrder() {
        let mine = PracticeInterval(start: at(100), end: at(120), kind: .meditation)
        let theirs = PracticeInterval(start: at(0), end: at(30), kind: .yoga, averageHeartRate: 80)
        let merged = SessionMerge.practices(health: [mine], whoop: [theirs])
        XCTAssertEqual(merged.map(\.kind), [.yoga, .meditation])
    }

    func testLocalPulseSurvivesWhenWhoopHasNone() {
        let mine = PracticeInterval(start: at(0), end: at(20), kind: .qigong, averageHeartRate: 64)
        let theirs = PracticeInterval(start: at(0), end: at(20), kind: .qigong)
        XCTAssertEqual(SessionMerge.practices(health: [mine], whoop: [theirs]).first?.averageHeartRate, 64)
    }

    // MARK: Through DayEngine

    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return c
    }()

    func testDayListsAStrengthSessionOnceAndKeepsMeditationOutOfWorkouts() {
        let dayStart = calendar.date(from: DateComponents(year: 2026, month: 11, day: 12))!
        func h(_ hour: Double) -> Date { dayStart.addingTimeInterval(hour * 3600) }
        let health = HealthDay(
            practices: [PracticeInterval(start: h(7), end: h(7).addingTimeInterval(1200), kind: .meditation, breathsPerMinute: 5.5)],
            workouts: [WorkoutSummary(start: h(18), end: h(19), title: "Силовая", source: .appleHealth,
                                      origin: .rings, detail: "B · ДОМ", sessionId: sessionId)])
        let whoop = WhoopDay(
            date: "2026-11-12",
            cycle: WhoopCycle(start: h(-1), end: nil, strain: 11, kilojoule: 8000, averageHeartRate: 70, maxHeartRate: 160, scored: true),
            recovery: nil, sleep: nil,
            workouts: [
                WhoopWorkout(id: "m", start: h(7), end: h(7).addingTimeInterval(1200), sport: "meditation", strain: 0.4,
                             averageHeartRate: 57, maxHeartRate: 66, zoneMs: [1_200_000, 0, 0, 0, 0, 0]),
                WhoopWorkout(id: "s", start: h(18), end: h(19), sport: "weightlifting", strain: 8.2,
                             averageHeartRate: 118, maxHeartRate: 152, zoneMs: [0, 1_800_000, 1_800_000, 0, 0, 0]),
            ])
        let settings = UserSettings(maxHeartRate: 190, sleepNeed: 8 * 3600, mindfulGoalMinutes: 20)
        let day = DayEngine.compute(dayStart: dayStart, now: h(20), health: health, whoop: whoop,
                                    history: MetricHistory(), settings: settings, calendar: calendar)

        XCTAssertEqual(day.strain.workouts.count, 1)
        XCTAssertEqual(day.strain.workouts[0].detail, "B · ДОМ")
        XCTAssertEqual(day.strain.workouts[0].strain, 8.2)
        XCTAssertEqual(day.strain.workouts[0].source, .whoop)
        // The whole WHOOP day still feeds the zones.
        XCTAssertEqual(day.strain.zones.minutes[0], 20)
        XCTAssertEqual(day.mindfulness.minutes, 20)
        XCTAssertEqual(day.mindfulness.sessions.count, 1)
        XCTAssertEqual(day.mindfulness.sessions[0].heartRate, 57)
        XCTAssertNotNil(day.mindfulness.sessions[0].beatsPerBreath, "our breathing pace survived the merge")
    }
}
