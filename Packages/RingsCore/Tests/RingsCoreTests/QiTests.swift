import XCTest
@testable import RingsCore

/// Treatise rules of the Qi ring: Su Wen 1/17/18/23/39, Nan Jing 14.
final class PulseBreathTests: XCTestCase {
    func testRatioIsBeatsPerBreathCycle() {
        XCTAssertEqual(PulseBreath.ratio(heartRate: 60, respiratoryRate: 15)!, 4, accuracy: 0.0001)
        XCTAssertNil(PulseBreath.ratio(heartRate: 60, respiratoryRate: nil))
        XCTAssertNil(PulseBreath.ratio(heartRate: 60, respiratoryRate: 0))
        XCTAssertNil(PulseBreath.ratio(heartRate: 400, respiratoryRate: 15)) // sensor garbage
    }

    func testPingRenFourToFiveBeatsKeepsAllQi() {
        // Su Wen 18: 一呼脈再動，一吸脈亦再動，呼吸定息脈五動 → 平人
        XCTAssertEqual(PulseBreath.factor(ratio: 4), 1)
        XCTAssertEqual(PulseBreath.factor(ratio: 5), 1)
        XCTAssertEqual(PulseBreath.grade(ratio: 4.5), .ping)
    }

    func testSlowPulseIsNotPenalised() {
        // Low pulse conserves Qi: 48 bpm at 14 breaths = 3.4 beats per cycle → no loss.
        XCTAssertEqual(PulseBreath.factor(ratio: 48.0 / 14), 1)
        XCTAssertEqual(PulseBreath.factor(ratio: 2.5), 1)
    }

    func testShaoQiOnlyAtTwoBeatsPerCycle() {
        // Su Wen 18: 一呼脈一動，一吸脈一動，曰少氣
        XCTAssertEqual(PulseBreath.factor(ratio: 2), 0.7, accuracy: 0.0001)
        XCTAssertEqual(PulseBreath.factor(ratio: 1.5), 0.7, accuracy: 0.0001)
        XCTAssertEqual(PulseBreath.grade(ratio: 2), .shaoQi)
    }

    func testLiJingAtThreeBeatsPerExhale() {
        // Nan Jing 14: 一呼…三至曰離經 → 6 per cycle
        XCTAssertEqual(PulseBreath.factor(ratio: 6), 0.8, accuracy: 0.0001)
        XCTAssertEqual(PulseBreath.factor(ratio: 5.5), 0.9, accuracy: 0.0001)
        XCTAssertEqual(PulseBreath.grade(ratio: 6), .liJing)
    }

    func testDuoJingAtFourBeatsPerExhale() {
        // Nan Jing 14: 四至曰奪精 → 8 per cycle
        XCTAssertEqual(PulseBreath.factor(ratio: 8), 0.5, accuracy: 0.0001)
        XCTAssertEqual(PulseBreath.factor(ratio: 10), 0.5, accuracy: 0.0001)
        XCTAssertEqual(PulseBreath.factor(ratio: 7), 0.65, accuracy: 0.0001)
        XCTAssertEqual(PulseBreath.grade(ratio: 8), .duoJing)
    }

    func testWithoutBreathingRateEightyBpmIsTheLimit() {
        // 5 beats × 16 breaths/min = 80 bpm
        XCTAssertEqual(PulseBreath.factor(heartRateOnly: 50), 1)
        XCTAssertEqual(PulseBreath.factor(heartRateOnly: 80), 1)
        XCTAssertLessThan(PulseBreath.factor(heartRateOnly: 85), 1)
        XCTAssertEqual(PulseBreath.factor(heartRateOnly: 96), 0.8, accuracy: 0.0001)
        XCTAssertEqual(PulseBreath.factor(heartRateOnly: 128), 0.5, accuracy: 0.0001)
    }
}

final class LifestyleRuleTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return c
    }()

    private func night(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    func testRegularSleepKeepsQi() {
        // 起居有常: midpoints within a few minutes of 03:00, across midnight-safe values.
        let midpoints = (1...7).map { night($0, 3, $0 % 2 == 0 ? 5 : 55) }.map { $0.addingTimeInterval(0) }
        let spread = SleepRegularity.spread(midpoints: midpoints, calendar: calendar)!
        XCTAssertLessThan(spread, 30 * 60)
        XCTAssertEqual(SleepRegularity.factor(spread: spread), 1)
    }

    func testMidnightWrapIsHandled() {
        // 23:50 and 00:10 are 20 minutes apart, not 23 hours.
        let spread = SleepRegularity.spread(midpoints: [night(1, 23, 50), night(3, 0, 10), night(3, 23, 50), night(5, 0, 10)],
                                            calendar: calendar)!
        XCTAssertEqual(spread, 10 * 60, accuracy: 1)
    }

    func testIrregularSleepCostsUpToFifteenPercent() {
        XCTAssertEqual(SleepRegularity.factor(spread: 60 * 60), 0.925, accuracy: 0.0001)
        XCTAssertEqual(SleepRegularity.factor(spread: 90 * 60), 0.85, accuracy: 0.0001)
        XCTAssertEqual(SleepRegularity.factor(spread: 4 * 3600), 0.85, accuracy: 0.0001)
        XCTAssertNil(SleepRegularity.spread(midpoints: [night(1, 3, 0), night(2, 3, 0)], calendar: calendar))
    }

    func testWhoopConsistency() {
        XCTAssertEqual(SleepRegularity.factor(whoopConsistencyPct: 85), 1)
        XCTAssertEqual(SleepRegularity.factor(whoopConsistencyPct: 60), 0.925, accuracy: 0.0001)
        XCTAssertEqual(SleepRegularity.factor(whoopConsistencyPct: 30), 0.85, accuracy: 0.0001)
    }

    func testLongLyingHurtsQi() {
        // Su Wen 23: 久臥傷氣
        let need: TimeInterval = 8 * 3600
        XCTAssertEqual(LongLying.factor(inBed: 9 * 3600, need: need), 1)
        XCTAssertEqual(LongLying.factor(inBed: 10 * 3600, need: need), 0.925, accuracy: 0.0001)
        XCTAssertEqual(LongLying.factor(inBed: 12 * 3600, need: need), 0.85, accuracy: 0.0001)
    }

    func testOverworkConsumesQi() {
        // Su Wen 39: 勞則氣耗
        XCTAssertEqual(Overwork.factor(load: 0.8), 1)
        XCTAssertEqual(Overwork.factor(load: 1.25), 0.95, accuracy: 0.0001)
        XCTAssertEqual(Overwork.factor(load: 2), 0.9, accuracy: 0.0001)
        XCTAssertEqual(Overwork.factor(whoopStrain: 12), 1)
        XCTAssertEqual(Overwork.factor(whoopStrain: 17.5), 0.95, accuracy: 0.0001)
        XCTAssertEqual(Overwork.factor(whoopStrain: 21), 0.9, accuracy: 0.0001)
    }

    func testNoDataMeansNoLoss() {
        XCTAssertEqual(QiFactors().product, 1)
    }
}

final class NightWindowTests: XCTestCase {
    func testUsesSleepWindowPlusMinusHalfHour() {
        let dayStart = Date(timeIntervalSince1970: 1_800_000_000)
        let sleep = SleepSummary(start: dayStart.addingTimeInterval(-2 * 3600), end: dayStart.addingTimeInterval(6 * 3600),
                                 asleep: 7.5 * 3600, inBed: 8 * 3600)
        let samples = [
            TimedValue(date: dayStart.addingTimeInterval(-2.4 * 3600), value: 70), // inside −30 min padding
            TimedValue(date: dayStart.addingTimeInterval(3 * 3600), value: 50),
            TimedValue(date: dayStart.addingTimeInterval(14 * 3600), value: 20),   // daytime, ignored
        ]
        XCTAssertEqual(NightWindow.value(samples: samples, sleep: sleep, dayStart: dayStart,
                                         end: dayStart.addingTimeInterval(86_400))!, 60, accuracy: 0.0001)
    }

    func testFallsBackToWholeDay() {
        let dayStart = Date(timeIntervalSince1970: 1_800_000_000)
        let samples = [TimedValue(date: dayStart.addingTimeInterval(14 * 3600), value: 20),
                       TimedValue(date: dayStart.addingTimeInterval(15 * 3600), value: 40)]
        let sleep = SleepSummary(start: dayStart.addingTimeInterval(-2 * 3600), end: dayStart.addingTimeInterval(6 * 3600),
                                 asleep: 7.5 * 3600, inBed: 8 * 3600)
        XCTAssertEqual(NightWindow.value(samples: samples, sleep: sleep, dayStart: dayStart,
                                         end: dayStart.addingTimeInterval(86_400))!, 30, accuracy: 0.0001)
        XCTAssertNil(NightWindow.value(samples: [], sleep: nil, dayStart: dayStart, end: dayStart.addingTimeInterval(86_400)))
    }

    func testDawnWindowIsLastTwoHoursOfSleep() {
        let dayStart = Date(timeIntervalSince1970: 1_800_000_000)
        let sleep = SleepSummary(start: dayStart.addingTimeInterval(-2 * 3600), end: dayStart.addingTimeInterval(6 * 3600),
                                 asleep: 7.5 * 3600, inBed: 8 * 3600)
        let window = NightWindow.dawn(sleep: sleep)
        XCTAssertEqual(window.start, dayStart.addingTimeInterval(4 * 3600))
        XCTAssertEqual(window.end, dayStart.addingTimeInterval(6 * 3600))
    }
}

final class PracticeQiTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return c
    }()
    private var dayStart: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 18))! }
    private func at(_ h: Int, _ m: Int) -> Date { dayStart.addingTimeInterval(Double(h * 3600 + m * 60)) }

    func testOneCircuitOfQiIsTwoKe() {
        // Ling Shu 15: 二百七十息…一周於身，下水二刻 — 2/100 of a day.
        XCTAssertEqual(PracticeQi.circuit, 28.8 * 60, accuracy: 0.001)
    }

    func testFullCircuitAddsFifteenPercent() {
        let session = [PracticeInterval(start: at(7, 0), end: at(7, 0).addingTimeInterval(PracticeQi.circuit), kind: .qigong)]
        let effective = PracticeQi.effective(session, dayStart: dayStart)
        XCTAssertEqual(PracticeQi.factor(effective: effective.counted), 1.15, accuracy: 0.0001)
        XCTAssertEqual(PracticeQi.factor(effective: 2 * PracticeQi.circuit), 1.15, accuracy: 0.0001) // capped
        XCTAssertEqual(PracticeQi.factor(effective: PracticeQi.circuit / 2), 1.075, accuracy: 0.0001)
        XCTAssertEqual(PracticeQi.factor(effective: 0), 1)
    }

    func testBreathPracticeAfterNoonDoesNotCount() {
        // Baopuzi 釋滯: 從日中至夜半六時為死炁，死炁之時，行炁無益也.
        let effective = PracticeQi.effective([
            PracticeInterval(start: at(11, 50), end: at(12, 10), kind: .breathing),
            PracticeInterval(start: at(19, 0), end: at(19, 30), kind: .qigong),
        ], dayStart: dayStart)
        XCTAssertEqual(effective.counted, 10 * 60, accuracy: 0.001)
        XCTAssertEqual(effective.skipped, 40 * 60, accuracy: 0.001)
    }

    func testMeditationTaiChiYogaCountAllDay() {
        // Su Wen 1: 恬惔虛无，真氣從之; Zhuangzi 15: 熊經鳥申，為壽而已.
        let effective = PracticeQi.effective([
            PracticeInterval(start: at(20, 0), end: at(20, 20), kind: .meditation),
            PracticeInterval(start: at(18, 0), end: at(18, 10), kind: .taiChi),
            PracticeInterval(start: at(20, 10), end: at(20, 25), kind: .yoga), // overlaps meditation
        ], dayStart: dayStart)
        XCTAssertEqual(effective.counted, 35 * 60, accuracy: 0.001)
        XCTAssertEqual(effective.skipped, 0)
    }
}

final class DayEngineQiTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return c
    }()
    private var dayStart: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 18))! }

    private func health(dawnHR: Double, dawnRR: Double, practices: [PracticeInterval] = []) -> HealthDay {
        HealthDay(hrv: 52, restingHeartRate: 57,
                  sleep: SleepSummary(start: dayStart.addingTimeInterval(-1.5 * 3600), end: dayStart.addingTimeInterval(6.5 * 3600),
                                      asleep: 7.6 * 3600, inBed: 8 * 3600),
                  practices: practices, respiratoryRate: 14, dawnHeartRate: dawnHR, dawnRespiratoryRate: dawnRR)
    }

    private let history = MetricHistory(hrvSDNN: Array(repeating: 52, count: 30), restingHR: Array(repeating: 57, count: 30))

    private func energy(_ day: HealthDay, history: MetricHistory? = nil, whoop: WhoopDay? = nil) -> EnergyResult {
        DayEngine.compute(dayStart: dayStart, now: dayStart.addingTimeInterval(20 * 3600), health: day, whoop: whoop,
                          history: history ?? self.history, settings: .default, calendar: calendar).energy
    }

    func testCalmDawnPulseKeepsQi() {
        let result = energy(health(dawnHR: 54, dawnRR: 13)) // 4.15 beats per breath → 平
        XCTAssertEqual(result.qi?.pulseBreathGrade, .ping)
        XCTAssertEqual(result.qi?.pulseBreath, 1)
    }

    func testFastDawnPulseCostsQi() {
        let calm = energy(health(dawnHR: 54, dawnRR: 13)).score!
        let fast = energy(health(dawnHR: 84, dawnRR: 12)) // 7 beats per breath
        XCTAssertEqual(fast.qi?.pulseBreathGrade, .liJing)
        XCTAssertLessThan(fast.score!, calm)
    }

    func testMorningQigongRaisesQi() {
        let without = energy(health(dawnHR: 54, dawnRR: 13)).score!
        let morning = [PracticeInterval(start: dayStart.addingTimeInterval(7 * 3600), end: dayStart.addingTimeInterval(7.5 * 3600), kind: .qigong)]
        let with = energy(health(dawnHR: 54, dawnRR: 13, practices: morning))
        XCTAssertEqual(with.qi?.practice ?? 0, 1.15, accuracy: 0.0001)
        XCTAssertGreaterThan(with.score!, without)
    }

    func testYesterdayOverworkAndIrregularSleepCostQi() {
        var tired = history
        tired.strainRaw = [500, 500, 500, 1500]
        tired.yesterdayStrainRaw = 1500 // goal = 500·1.25 = 625 → load 2.4
        tired.sleepMidpoints = (1...6).map { dayStart.addingTimeInterval(Double(-$0) * 86_400 + Double($0 % 2 == 0 ? 1 : 5) * 3600) }
        let base = energy(health(dawnHR: 54, dawnRR: 13)).score!
        let result = energy(health(dawnHR: 54, dawnRR: 13), history: tired)
        XCTAssertEqual(result.qi?.overwork ?? 0, 0.9, accuracy: 0.0001)
        XCTAssertLessThan(result.qi?.regularity ?? 1, 1)
        XCTAssertLessThan(result.score!, base)
    }

    func testWhoopRecoveryIsMultipliedByTreatiseFactors() {
        let sleep = WhoopSleep(start: dayStart.addingTimeInterval(-1.5 * 3600), end: dayStart.addingTimeInterval(6.5 * 3600),
                               inBedMs: 11 * 3600_000, awakeMs: 30 * 60_000, lightMs: nil, deepMs: nil, remMs: nil,
                               performancePct: 90, efficiencyPct: 95, respiratoryRate: 14, needMs: 8 * 3600_000,
                               consistencyPct: 85)
        let whoop = WhoopDay(date: "2026-11-18", cycle: nil,
                             recovery: WhoopRecovery(score: 80, hrvRmssd: 60, restingHeartRate: 56, spo2: nil, skinTempCelsius: nil, calibrating: false),
                             sleep: sleep, workouts: [])
        let result = energy(health(dawnHR: 54, dawnRR: 13), whoop: whoop)
        XCTAssertEqual(result.source, .whoop)
        XCTAssertEqual(result.qi?.sleepConsistencyPct, 85)
        XCTAssertEqual(result.qi?.longLying ?? 0, 0.85, accuracy: 0.0001) // 11 h in bed, need 8 h → 久臥
        XCTAssertEqual(result.score, 68) // 80 × 0.85
    }
}

final class QiRuleDisplayTests: XCTestCase {
    func testRulesShowValueAndEffect() {
        var f = QiFactors()
        f.pulseBreathRatio = 6
        f.pulseBreath = PulseBreath.factor(ratio: 6)
        f.practiceCounted = 29 * 60
        f.practiceSkipped = 20 * 60
        f.practice = 1.15
        let rules = f.rules
        XCTAssertEqual(rules.count, 5)
        XCTAssertEqual(rules[0].value, "6,0 離經")
        XCTAssertEqual(rules[0].effect, "−20%")
        XCTAssertEqual(rules[1].value, "—")
        XCTAssertEqual(rules[1].effect, "0%")
        XCTAssertEqual(rules[4].value, "29 мин (+20 после 12:00)")
        XCTAssertEqual(rules[4].effect, "+15%")
    }
}

final class WhoopPracticeTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return c
    }()
    private var dayStart: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 18))! }

    private func workout(_ sport: String?, from h: Double, minutes: Double) -> WhoopWorkout {
        let start = dayStart.addingTimeInterval(h * 3600)
        return WhoopWorkout(id: UUID().uuidString, start: start, end: start.addingTimeInterval(minutes * 60), sport: sport,
                            strain: 3, averageHeartRate: 70, maxHeartRate: 90, zoneMs: [])
    }

    func testPracticeSportsMapToKinds() {
        XCTAssertEqual(workout("meditation", from: 7, minutes: 10).practiceKind, .meditation)
        XCTAssertEqual(workout("Yoga", from: 7, minutes: 10).practiceKind, .yoga)
        XCTAssertEqual(workout("hot yoga", from: 7, minutes: 10).practiceKind, .yoga)
        XCTAssertEqual(workout("Tai Chi", from: 7, minutes: 10).practiceKind, .taiChi)
        XCTAssertEqual(workout("qigong", from: 7, minutes: 10).practiceKind, .qigong)
        XCTAssertEqual(workout("Breathwork", from: 7, minutes: 10).practiceKind, .breathing)
        XCTAssertNil(workout("running", from: 7, minutes: 10).practiceKind)
        XCTAssertNil(workout(nil, from: 7, minutes: 10).practiceKind)
    }

    func testWhoopPracticeRaisesQiAndFillsMindfulness() {
        let whoop = WhoopDay(date: "2026-11-18", cycle: nil, recovery: nil, sleep: nil,
                             workouts: [workout("meditation", from: 7, minutes: 30), workout("running", from: 9, minutes: 40)])
        let health = HealthDay(hrv: 52, restingHeartRate: 57)
        let history = MetricHistory(hrvSDNN: Array(repeating: 52, count: 30), restingHR: Array(repeating: 57, count: 30))
        let metrics = DayEngine.compute(dayStart: dayStart, now: dayStart.addingTimeInterval(20 * 3600), health: health, whoop: whoop,
                                        history: history, settings: .default, calendar: calendar)
        XCTAssertEqual(metrics.mindfulness.minutes, 30)
        XCTAssertEqual(metrics.energy.qi?.practice ?? 0, 1.15, accuracy: 0.0001)
    }

    func testSameSessionInWhoopAndHealthIsCountedOnce() {
        let start = dayStart.addingTimeInterval(7 * 3600)
        let health = HealthDay(practices: [PracticeInterval(start: start, end: start.addingTimeInterval(20 * 60), kind: .yoga)])
        let whoop = WhoopDay(date: "2026-11-18", cycle: nil, recovery: nil, sleep: nil, workouts: [workout("yoga", from: 7, minutes: 20)])
        let metrics = DayEngine.compute(dayStart: dayStart, now: dayStart.addingTimeInterval(20 * 3600), health: health, whoop: whoop,
                                        history: MetricHistory(), settings: .default, calendar: calendar)
        XCTAssertEqual(metrics.mindfulness.minutes, 20)
    }
}

/// WHOOP is read first; Apple Health only fills gaps.
final class WhoopFirstTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Moscow")!
        return c
    }()
    private var dayStart: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 18))! }
    private func at(_ h: Double) -> Date { dayStart.addingTimeInterval(h * 3600) }

    private func compute(health: HealthDay, whoop: WhoopDay?) -> DayMetrics {
        DayEngine.compute(dayStart: dayStart, now: at(20), health: health, whoop: whoop,
                          history: MetricHistory(hrvSDNN: Array(repeating: 52, count: 30), restingHR: Array(repeating: 57, count: 30)),
                          settings: .default, calendar: calendar)
    }

    func testWhoopPracticeWinsOverlappingHealthRecord() {
        // Same session: WHOOP says meditation (counts all day), Health says qigong (would not count after noon).
        let health = HealthDay(practices: [PracticeInterval(start: at(19), end: at(19.5), kind: .qigong)])
        let whoop = WhoopDay(date: "2026-11-18", cycle: nil, recovery: nil, sleep: nil,
                             workouts: [WhoopWorkout(id: "m", start: at(19), end: at(19.5), sport: "meditation", strain: 1,
                                                     averageHeartRate: 60, maxHeartRate: 70, zoneMs: [])])
        let metrics = compute(health: health, whoop: whoop)
        XCTAssertEqual(metrics.mindfulness.sessions.map(\.kind), [.meditation])
        XCTAssertEqual(metrics.energy.qi?.practiceSkipped ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(metrics.energy.qi?.practice ?? 0, 1.15, accuracy: 0.0001)
    }

    func testNonOverlappingHealthPracticeStillCounts() {
        let health = HealthDay(practices: [PracticeInterval(start: at(8), end: at(8.25), kind: .breathing)])
        let whoop = WhoopDay(date: "2026-11-18", cycle: nil, recovery: nil, sleep: nil,
                             workouts: [WhoopWorkout(id: "y", start: at(19), end: at(19.5), sport: "yoga", strain: 2,
                                                     averageHeartRate: 80, maxHeartRate: 95, zoneMs: [])])
        XCTAssertEqual(compute(health: health, whoop: whoop).mindfulness.minutes, 45)
    }

    func testWhoopZonesWinWhenWhoopScoredTheDay() {
        // Apple Watch worn all day (full coverage), but WHOOP scored the cycle → WHOOP workouts give the zones.
        let samples = stride(from: 0.0, to: 20, by: 0.25).map { HeartRateSample(date: at($0), bpm: 70) }
        let whoop = WhoopDay(date: "2026-11-18",
                             cycle: WhoopCycle(start: at(-1), end: nil, strain: 12, kilojoule: 8000, averageHeartRate: 70, maxHeartRate: 160, scored: true),
                             recovery: nil, sleep: nil,
                             workouts: [WhoopWorkout(id: "r", start: at(9), end: at(10), sport: "running", strain: 9,
                                                     averageHeartRate: 150, maxHeartRate: 170, zoneMs: [0, 10, 20, 20, 10, 0].map { $0 * 60_000 })])
        let strain = compute(health: HealthDay(heartRate: samples), whoop: whoop).strain
        XCTAssertEqual(strain.zoneSource, .whoop)
        XCTAssertEqual(strain.zones.minutes, [0, 10, 20, 20, 10, 0])
    }

    func testWhoopSleepUsedBeforeRecoveryIsScored() {
        let whoopSleep = WhoopSleep(start: at(-1), end: at(7), inBedMs: 8 * 3_600_000, awakeMs: 20 * 60_000, lightMs: nil, deepMs: nil, remMs: nil,
                                    performancePct: 91, efficiencyPct: 96, respiratoryRate: 13, needMs: 8 * 3_600_000)
        let appleSleep = SleepSummary(start: at(-0.5), end: at(5), asleep: 5 * 3600, inBed: 5.5 * 3600)
        let whoop = WhoopDay(date: "2026-11-18", cycle: nil, recovery: nil, sleep: whoopSleep, workouts: [])
        let energy = compute(health: HealthDay(hrv: 52, restingHeartRate: 57, sleep: appleSleep), whoop: whoop).energy
        XCTAssertEqual(energy.sleepQuality ?? 0, 0.91, accuracy: 0.0001)
        XCTAssertEqual(energy.sleepAsleep ?? 0, 8 * 3600 - 20 * 60, accuracy: 0.1)
        XCTAssertEqual(energy.respiratoryRate, 13)
    }
}
