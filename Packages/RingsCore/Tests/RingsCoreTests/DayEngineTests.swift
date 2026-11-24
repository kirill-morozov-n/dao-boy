import XCTest
@testable import RingsCore

final class DayEngineTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return c
    }()

    private var dayStart: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 12))! }
    private func at(_ hour: Double) -> Date { dayStart.addingTimeInterval(hour * 3600) }

    private let settings = UserSettings(maxHeartRate: 200, sleepNeed: 8 * 3600, mindfulGoalMinutes: 20)

    /// One HR sample per minute in `bpm` for `minutes`, starting at `hour`.
    private func block(_ hour: Double, minutes: Int, bpm: Double) -> [HeartRateSample] {
        (0..<minutes).map { HeartRateSample(date: at(hour).addingTimeInterval(Double($0) * 60), bpm: bpm) }
    }

    func testAppleHealthOnlyDay() {
        var hr: [HeartRateSample] = []
        for h in stride(from: 0.0, to: 12.0, by: 0.25) { hr.append(HeartRateSample(date: at(h), bpm: 60)) } // covered all morning
        hr += block(8, minutes: 60, bpm: 185)   // z5
        let health = HealthDay(
            heartRate: hr,
            hrv: 58, restingHeartRate: 54,
            sleep: SleepSummary(start: at(-1), end: at(6.7), asleep: 7.7 * 3600, inBed: 7.7 * 3600),
            practices: [PracticeInterval(start: at(7.1), end: at(7.1).addingTimeInterval(300), kind: .breathing)]
        )
        let history = MetricHistory(strainRaw: [], hrvSDNN: Array(repeating: 52, count: 14), hrvRMSSD: [], restingHR: Array(repeating: 57, count: 14))
        let day = DayEngine.compute(dayStart: dayStart, now: at(12), health: health, whoop: nil, history: history, settings: settings)

        XCTAssertEqual(day.strain.source, .appleHealth)
        XCTAssertEqual(day.strain.zoneSource, .appleHealth)
        XCTAssertGreaterThanOrEqual(day.strain.zones.minutes[5], 59)
        XCTAssertNil(day.strain.whoopStrain)
        XCTAssertEqual(day.energy.source, .appleHealth)
        XCTAssertEqual(day.energy.hrvKind, .sdnn)
        XCTAssertEqual(day.energy.hrvBaseline, 52)
        XCTAssertNotNil(day.energy.score)
        XCTAssertEqual(day.mindfulness.minutes, 5)
        XCTAssertEqual(day.mindfulness.score, 25)
        XCTAssertGreaterThan(day.strain.confidence, 0.9)
    }

    func testWhoopTakesPriorityForStrainAndEnergy() {
        let whoop = WhoopDay(
            date: "2026-11-12",
            cycle: WhoopCycle(start: at(-1), end: nil, strain: 13.6, kilojoule: 9000, averageHeartRate: 72, maxHeartRate: 171, scored: true),
            recovery: WhoopRecovery(score: 80, hrvRmssd: 58, restingHeartRate: 54, spo2: 96, skinTempCelsius: 33.4, calibrating: false),
            sleep: WhoopSleep(start: at(-1.3), end: at(6.7), inBedMs: 8 * 3_600_000, awakeMs: 18 * 60_000, lightMs: 4 * 3_600_000, deepMs: 3_600_000, remMs: 2 * 3_600_000, performancePct: 86, efficiencyPct: 96, respiratoryRate: 15.2, needMs: 8 * 3_600_000),
            workouts: [WhoopWorkout(id: "w1", start: at(9), end: at(10), sport: "running", strain: 9.1, averageHeartRate: 150, maxHeartRate: 175, zoneMs: [0, 42, 28, 14, 6, 2].map { $0 * 60_000 })]
        )
        let history = MetricHistory(strainRaw: [], hrvSDNN: [], hrvRMSSD: Array(repeating: 52, count: 14), restingHR: Array(repeating: 57, count: 14))
        let day = DayEngine.compute(dayStart: dayStart, now: at(14), health: HealthDay(), whoop: whoop, history: history, settings: settings)

        XCTAssertEqual(day.strain.score, 68)
        XCTAssertEqual(day.strain.whoopStrain, 13.6)
        XCTAssertEqual(day.strain.source, .whoop)
        // No Apple Watch heart rate → zones from WHOOP workouts
        XCTAssertEqual(day.strain.zoneSource, .whoop)
        XCTAssertEqual(day.strain.zones.minutes, [0, 42, 28, 14, 6, 2])
        XCTAssertEqual(day.strain.confidence, 1)
        XCTAssertEqual(day.energy.score, 80)
        XCTAssertEqual(day.energy.source, .whoop)
        XCTAssertEqual(day.energy.hrvKind, .rmssd)
        XCTAssertEqual(day.energy.hrv, 58)
        XCTAssertEqual(day.energy.hrvBaseline, 52)
        XCTAssertEqual(day.energy.restingHeartRate, 54)
        XCTAssertEqual(day.energy.sleepQuality!, 0.86, accuracy: 0.0001)
        XCTAssertEqual(day.energy.sleepAsleep!, 8 * 3600 - 18 * 60, accuracy: 0.1)
        XCTAssertEqual(day.energy.respiratoryRate, 15.2)
    }

    func testEmptyDayHasZeroRingsAndNoConfidence() {
        let day = DayEngine.compute(dayStart: dayStart, now: at(10), health: HealthDay(), whoop: nil, history: MetricHistory(), settings: settings)
        XCTAssertEqual(day.strain.score, 0)
        XCTAssertEqual(day.strain.source, .none)
        XCTAssertNil(day.energy.score)
        XCTAssertEqual(day.energy.confidence, 0)
        XCTAssertEqual(day.mindfulness.score, 0)
    }

    func testPracticesOutsideTheDayAreIgnored() {
        let health = HealthDay(practices: [
            PracticeInterval(start: at(-2), end: at(-1.5), kind: .meditation),
            PracticeInterval(start: at(23.9), end: at(24.4), kind: .meditation), // only 6 min fall inside today
        ])
        let day = DayEngine.compute(dayStart: dayStart, now: at(25), health: health, whoop: nil, history: MetricHistory(), settings: settings)
        XCTAssertEqual(day.mindfulness.minutes, 6)
    }

    func testHRVWeekEndsWithToday() {
        let history = MetricHistory(strainRaw: [], hrvSDNN: [49, 55, 47, 60, 52, 51, 40, 40], hrvRMSSD: [], restingHR: [])
        let day = DayEngine.compute(dayStart: dayStart, now: at(10), health: HealthDay(hrv: 58), whoop: nil, history: history, settings: settings)
        // last 6 days of history + today
        XCTAssertEqual(day.energy.hrvWeek, [47, 60, 52, 51, 40, 40, 58])
    }

    func testSnapshotRoundTripsThroughJSON() throws {
        let day = DayEngine.compute(dayStart: dayStart, now: at(10), health: HealthDay(hrv: 58), whoop: nil, history: MetricHistory(), settings: settings)
        let snapshot = DaySnapshot(metrics: day, appearance: Appearance(palette: .mono, scanlines: false), whoopConnected: false, settings: settings)
        let data = try JSONEncoder.rings.encode(snapshot)
        let decoded = try JSONDecoder.rings.decode(DaySnapshot.self, from: data)
        XCTAssertEqual(decoded, snapshot)
    }

    func testWhoopSummaryDecodesBackendJSON() throws {
        let json = """
        {"connected":true,"maxHeartRate":192,"days":[{"date":"2026-11-12",
         "cycle":{"start":"2026-11-11T23:10:00.000Z","end":null,"strain":13.6,"kilojoule":9000,"averageHeartRate":72,"maxHeartRate":171,"scored":true},
         "recovery":{"score":80,"hrvRmssd":58.2,"restingHeartRate":54,"spo2":null,"skinTempCelsius":null,"calibrating":false},
         "sleep":null,
         "workouts":[{"id":"a","start":"2026-11-12T06:00:00Z","end":"2026-11-12T07:00:00Z","sport":"running","strain":9.1,"averageHeartRate":150,"maxHeartRate":175,"zoneMs":[0,1,2,3,4,5]}]}]}
        """
        let summary = try JSONDecoder.rings.decode(WhoopSummary.self, from: Data(json.utf8))
        XCTAssertEqual(summary.maxHeartRate, 192)
        XCTAssertEqual(summary.days.first?.cycle?.strain, 13.6)
        XCTAssertEqual(summary.days.first?.recovery?.hrvRmssd, 58.2)
        XCTAssertNil(summary.days.first?.sleep)
        XCTAssertEqual(summary.days.first?.workouts.first?.zoneMs.count, 6)
    }
}
