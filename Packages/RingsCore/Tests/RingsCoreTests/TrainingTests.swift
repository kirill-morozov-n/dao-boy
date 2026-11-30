import XCTest
@testable import RingsCore

final class TrainingTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_795_000_000)
    private func day(_ n: Double) -> Date { t0.addingTimeInterval(n * 86_400) }
    private let programme = Programme.seed

    private func session(_ day: TrainingDay = .a, _ location: TrainingLocation = .gym, intro: Bool = false,
                         history: [TrainingSession] = [], at date: Date? = nil) -> TrainingSession {
        .start(day: day, location: location, intro: intro, programme: programme, history: history, now: date ?? t0)
    }

    /// Fills and ticks every set of one exercise.
    private func log(_ s: inout TrainingSession, _ slot: String, weight: Double?, _ values: [Int], at date: Date) {
        let seconds = s.exercises.first { $0.slotId == slot }?.measure == .seconds
        for (index, value) in values.enumerated() {
            s.setValues(slotId: slot, setIndex: index, weight: weight, reps: seconds ? nil : value,
                        seconds: seconds ? value : nil, now: date)
            s.setDone(slotId: slot, setIndex: index, at: date)
        }
    }

    // MARK: Seed

    func testSeedHasEveryVariantWithTheRightSize() {
        let order: [(TrainingDay, TrainingLocation)] = [(.a, .gym), (.a, .home), (.b, .gym), (.b, .home), (.c, .gym), (.c, .home)]
        let variants = order.map { programme.variant($0.0, $0.1) }
        XCTAssertFalse(variants.contains { $0 == nil })
        XCTAssertEqual(variants.map { $0!.slots.count }, [7, 7, 7, 8, 8, 8])
        XCTAssertEqual(variants.map { $0!.slots.reduce(0) { $0 + $1.sets } }, [17, 17, 15, 17, 19, 19])
        XCTAssertEqual(programme.variants.count, 6)
    }

    func testSeedIdsAreUniqueAndResolve() {
        let slots = programme.variants.flatMap(\.slots)
        XCTAssertEqual(slots.count, 45)
        XCTAssertEqual(Set(slots.map(\.id)).count, 45)
        XCTAssertEqual(programme.exercises.count, 44)
        XCTAssertEqual(Set(programme.exercises.map(\.id)).count, 44)
        for slot in slots {
            XCTAssertNotNil(programme.exercise(slot.exerciseId), slot.id)
            XCTAssertLessThan(slot.min, slot.max, slot.id)
            XCTAssertTrue((2...3).contains(slot.sets), slot.id)
        }
    }

    func testSeedKeepsTheExactNames() {
        func names(_ day: TrainingDay, _ location: TrainingLocation) -> [String] {
            programme.variant(day, location)!.slots.map { programme.exercise($0.exerciseId)!.name }
        }
        XCTAssertEqual(names(.a, .gym), [
            "Жим ногами", "Жим от груди в тренажёре", "Горизонтальная тяга с упором", "Сгибание ног сидя",
            "Подъём гантелей в стороны", "Подъём на носки", "Pallof press",
        ])
        XCTAssertEqual(names(.b, .home), [
            "Гоблет-присед", "Румынская тяга на одной ноге", "Тяга гантели одной рукой к бедру",
            "Пуловер с гантелью поперёк дивана", "Жим гантелей над головой сидя", "Разведение гантелей лёжа на полу",
            "Обратные разведения в наклоне", "Перенос гантели по квартире",
        ])
        XCTAssertEqual(names(.c, .gym).first, "Обратные выпады / односторонний жим ногами")
        XCTAssertEqual(names(.c, .home).last, "Подъём на носок одной ногой")
        XCTAssertEqual(names(.a, .home)[3], "Сгибание ног лёжа на полотенце")
        XCTAssertEqual(names(.c, .home)[4], "Сгибание ног на полотенце")
    }

    func testSeedTargetsAndFlags() {
        func slot(_ id: String) -> (ExerciseSlot, Exercise) {
            let slot = programme.variants.flatMap(\.slots).first { $0.id == id }!
            return (slot, programme.exercise(slot.exerciseId)!)
        }
        let (press, pressExercise) = slot("a.gym.2")
        XCTAssertEqual([press.sets, press.min, press.max], [3, 6, 10])
        XCTAssertEqual(pressExercise.load, .weighted)
        XCTAssertNil(pressExercise.perSide)

        let (plank, plankExercise) = slot("a.home.7")
        XCTAssertEqual([plank.sets, plank.min, plank.max], [2, 20, 45])
        XCTAssertEqual(plankExercise.measure, .seconds)
        XCTAssertEqual(plankExercise.load, .bodyweight)
        XCTAssertEqual(plankExercise.perSide, .side)

        XCTAssertEqual(slot("a.gym.7").1.perSide, .side)
        XCTAssertEqual(slot("a.home.1").1.perSide, .leg)
        XCTAssertEqual(slot("a.home.3").1.perSide, .arm)
        XCTAssertEqual(slot("a.home.2").1.load, .bodyweight)
        XCTAssertEqual(slot("b.gym.7").1.measure, .seconds)
        XCTAssertEqual(slot("b.gym.2").0.max, 10)
        XCTAssertEqual(slot("b.home.3").0.sets, 3)
        // «Подъём на носки» is one exercise in A and C, so both days share its history.
        XCTAssertEqual(slot("a.gym.6").0.exerciseId, slot("c.gym.8").0.exerciseId)
        XCTAssertEqual(programme.exercises.filter { $0.measure == .seconds }.count, 3)
    }

    func testDayMetadata() {
        XCTAssertEqual(TrainingDay.allCases.map(\.letter), ["A", "B", "C"])
        XCTAssertEqual(TrainingDay.allCases.map(\.weekdayTitle), ["ПН", "СР", "ПТ"])
        XCTAssertEqual(TrainingDay.c.next, .a)
        XCTAssertEqual(TrainingLocation.gym.title, "ЗАЛ")
        XCTAssertEqual(TrainingLocation.home.met, 4)
    }

    // MARK: Session

    func testNewSessionMirrorsTheProgramme() {
        let s = session(.c, .gym)
        XCTAssertEqual(s.title, "C · ЗАЛ")
        XCTAssertEqual(s.exercises.count, 8)
        XCTAssertEqual(s.setCount, 19)
        XCTAssertEqual(s.doneSetCount, 0)
        XCTAssertEqual(s.exercises[0].targetSets, 3)
        XCTAssertEqual(s.exercises[0].sets, Array(repeating: LoggedSet(), count: 3))
        XCTAssertFalse(s.isFinished)
    }

    func testIntroSessionHasAtMostTwoSets() {
        let s = session(.a, .gym, intro: true)
        XCTAssertEqual(s.exercises.map(\.sets.count), [2, 2, 2, 2, 2, 2, 2])
        XCTAssertEqual(s.exercises[0].targetSets, 2)
        XCTAssertEqual(TrainingProgress.introSets(3), 2)
        XCTAssertEqual(TrainingProgress.introSets(1), 1)
        XCTAssertEqual(TrainingProgress.introSets(0), 1)
    }

    func testSetDoneIsIdempotentAndBumpsRev() {
        var s = session()
        let rev = s.rev
        XCTAssertTrue(s.setDone(slotId: "a.gym.1", setIndex: 0, at: t0.addingTimeInterval(60)))
        XCTAssertEqual(s.rev, rev + 1)
        XCTAssertFalse(s.setDone(slotId: "a.gym.1", setIndex: 0, at: t0.addingTimeInterval(90)))
        XCTAssertEqual(s.rev, rev + 1)
        XCTAssertEqual(s.exercises[0].sets[0].doneAt, t0.addingTimeInterval(60))
        XCTAssertEqual(s.lastActivityAt, t0.addingTimeInterval(60))
        XCTAssertFalse(s.setDone(slotId: "nope", setIndex: 0, at: t0))
        XCTAssertFalse(s.setDone(slotId: "a.gym.1", setIndex: 9, at: t0))
    }

    func testTickWithoutNumbersRecordsTheBottomOfTheRange() {
        var s = session(.a, .home)
        s.setDone(slotId: "a.home.2", setIndex: 0, at: t0)
        XCTAssertEqual(s.exercises[1].sets[0].reps, 8)
        s.setDone(slotId: "a.home.7", setIndex: 0, at: t0)
        XCTAssertEqual(s.exercises[6].sets[0].seconds, 20)
        XCTAssertNil(s.exercises[6].sets[0].reps)
    }

    func testUntickClearsTheTime() {
        var s = session()
        s.setDone(slotId: "a.gym.1", setIndex: 0, at: t0)
        XCTAssertTrue(s.setDone(slotId: "a.gym.1", setIndex: 0, done: false, at: t0))
        XCTAssertFalse(s.exercises[0].sets[0].done)
        XCTAssertNil(s.exercises[0].sets[0].doneAt)
    }

    func testEnteredWeightCarriesToLaterOpenSets() {
        var s = session()
        s.setValues(slotId: "a.gym.1", setIndex: 0, weight: 100, reps: 10, seconds: nil, now: t0)
        XCTAssertEqual(s.exercises[0].sets.map(\.weight), [100, 100, 100])
        XCTAssertEqual(s.exercises[0].sets.map(\.reps), [10, nil, nil])
        s.setDone(slotId: "a.gym.1", setIndex: 2, at: t0)
        s.setValues(slotId: "a.gym.1", setIndex: 0, weight: 110, reps: 8, seconds: nil, now: t0)
        XCTAssertEqual(s.exercises[0].sets.map(\.weight), [110, 110, 100])
        s.setValues(slotId: "a.gym.1", setIndex: 1, weight: 0, reps: -3, seconds: nil, now: t0)
        XCTAssertNil(s.exercises[0].sets[1].weight)
        XCTAssertEqual(s.exercises[0].sets[1].reps, 0)
    }

    func testAddAndRemoveSets() {
        var s = session()
        s.setValues(slotId: "a.gym.4", setIndex: 1, weight: 40, reps: 12, seconds: nil, now: t0)
        s.addSet(slotId: "a.gym.4", now: t0)
        XCTAssertEqual(s.exercises[3].sets.count, 3)
        XCTAssertEqual(s.exercises[3].sets[2].weight, 40)
        s.removeLastSet(slotId: "a.gym.4", now: t0)
        XCTAssertEqual(s.exercises[3].sets.count, 2)
        s.setDone(slotId: "a.gym.4", setIndex: 1, at: t0)
        s.removeLastSet(slotId: "a.gym.4", now: t0)
        XCTAssertEqual(s.exercises[3].sets.count, 2, "a done set is never removed")
    }

    func testFinishKeepsOnlyDoneSets() {
        var s = session()
        log(&s, "a.gym.1", weight: 100, [10, 9], at: t0.addingTimeInterval(600))
        s.finish(at: t0.addingTimeInterval(3000))
        XCTAssertEqual(s.exercises[0].sets.count, 2)
        XCTAssertEqual(s.exercises[1].sets.count, 0)
        XCTAssertEqual(s.endedAt, t0.addingTimeInterval(3000))
        XCTAssertEqual(s.duration, 3000)
        XCTAssertTrue(s.isFinished)
        let rev = s.rev
        s.finish(at: t0.addingTimeInterval(9000))
        XCTAssertEqual(s.rev, rev)
        XCTAssertEqual(s.endedAt, t0.addingTimeInterval(3000))
    }

    func testNextOpenExerciseWrapsAround() {
        var s = session()
        XCTAssertEqual(s.nextOpenExercise(from: 0), 0)
        log(&s, "a.gym.1", weight: 100, [10, 10, 10], at: t0)
        XCTAssertEqual(s.nextOpenExercise(from: 0), 1)
        XCTAssertEqual(s.nextOpenExercise(from: 6), 6)
        log(&s, "a.gym.7", weight: 10, [10, 10], at: t0)
        XCTAssertEqual(s.nextOpenExercise(from: 6), 1)
        for exercise in s.exercises {
            for index in exercise.sets.indices { s.setDone(slotId: exercise.slotId, setIndex: index, at: t0) }
        }
        XCTAssertNil(s.nextOpenExercise(from: 0))
    }

    func testNoteIsTrimmed() {
        var s = session(.c, .gym)
        s.setNote(slotId: "c.gym.1", note: "  выпады ", now: t0)
        XCTAssertEqual(s.exercises[0].note, "выпады")
        s.setNote(slotId: "c.gym.1", note: "   ", now: t0)
        XCTAssertNil(s.exercises[0].note)
    }

    // MARK: Prefill

    func testNewSessionIsPrefilledFromTheLastTime() {
        var first = session(at: day(0))
        log(&first, "a.gym.1", weight: 100, [12, 10, 9], at: day(0))
        log(&first, "a.gym.4", weight: 40, [12], at: day(0))
        first.finish(at: day(0).addingTimeInterval(3600))

        let second = session(history: [first], at: day(7))
        XCTAssertEqual(second.exercises[0].sets.map(\.weight), [100, 100, 100])
        XCTAssertEqual(second.exercises[0].sets.map(\.reps), [12, 10, 9])
        XCTAssertFalse(second.exercises[0].sets.contains(where: \.done))
        // Fewer sets last time → the last one repeats.
        XCTAssertEqual(second.exercises[3].sets.map(\.reps), [12, 12])
        XCTAssertEqual(second.exercises[1].sets, Array(repeating: LoggedSet(), count: 3))
    }

    func testPrefillCrossesDaysForASharedExercise() {
        var a = session(.a, .gym, at: day(0))
        log(&a, "a.gym.6", weight: 60, [15, 14], at: day(0))
        a.finish(at: day(0).addingTimeInterval(3600))
        let c = session(.c, .gym, history: [a], at: day(4))
        XCTAssertEqual(c.exercises[7].sets.map(\.weight), [60, 60])
        XCTAssertEqual(c.exercises[7].sets.map(\.reps), [15, 14])
    }

    // MARK: Progress

    func testEpley() {
        XCTAssertEqual(TrainingProgress.epley(weight: 100, reps: 10)!, 133.333, accuracy: 0.001)
        XCTAssertEqual(TrainingProgress.epley(weight: 50, reps: 10)!, 66.667, accuracy: 0.001)
        XCTAssertEqual(TrainingProgress.epley(weight: 80, reps: 1), 80)
        XCTAssertNil(TrainingProgress.epley(weight: nil, reps: 10))
        XCTAssertNil(TrainingProgress.epley(weight: 0, reps: 10))
        XCTAssertNil(TrainingProgress.epley(weight: 50, reps: 0))
        XCTAssertNil(TrainingProgress.epley(weight: 50, reps: nil))
    }

    func testE1RMOnlyForWeightedRepExercises() {
        var s = session(.a, .home)
        log(&s, "a.home.1", weight: 20, [12, 10, 10], at: t0)
        log(&s, "a.home.2", weight: nil, [20, 15, 12], at: t0)
        log(&s, "a.home.7", weight: nil, [40, 30], at: t0)
        XCTAssertEqual(TrainingProgress.e1RM(s.exercises[0])!, 28, accuracy: 0.001)
        XCTAssertNil(TrainingProgress.e1RM(s.exercises[1]))
        XCTAssertNil(TrainingProgress.e1RM(s.exercises[6]))
    }

    func testBestSetPerKind() {
        var s = session(.a, .home)
        // 22.5×8 → 28.5 beats 20×12 → 28.0
        s.setValues(slotId: "a.home.1", setIndex: 0, weight: 20, reps: 12, seconds: nil, now: t0)
        s.setDone(slotId: "a.home.1", setIndex: 0, at: t0)
        s.setValues(slotId: "a.home.1", setIndex: 1, weight: 22.5, reps: 8, seconds: nil, now: t0)
        s.setDone(slotId: "a.home.1", setIndex: 1, at: t0)
        XCTAssertEqual(TrainingProgress.bestSet(s.exercises[0])?.weight, 22.5)

        log(&s, "a.home.2", weight: nil, [14, 18, 12], at: t0)
        XCTAssertEqual(TrainingProgress.bestSet(s.exercises[1])?.reps, 18)
        log(&s, "a.home.7", weight: nil, [25, 40], at: t0)
        XCTAssertEqual(TrainingProgress.bestSet(s.exercises[6])?.seconds, 40)
        XCTAssertNil(TrainingProgress.bestSet(s.exercises[2]), "undone sets do not count")
    }

    func testBestOverHistoryAndSeries() {
        var one = session(at: day(0))
        log(&one, "a.gym.1", weight: 100, [10, 10, 10], at: day(0))
        one.finish(at: day(0).addingTimeInterval(3600))
        var two = session(history: [one], at: day(7))
        log(&two, "a.gym.1", weight: 105, [10, 9, 8], at: day(7))
        two.finish(at: day(7).addingTimeInterval(3600))
        var three = session(history: [one, two], at: day(14))
        log(&three, "a.gym.1", weight: 100, [8, 8, 8], at: day(14))
        three.finish(at: day(14).addingTimeInterval(3600))
        let all = [three, one, two]

        let best = TrainingProgress.best(exerciseId: "leg-press", in: all)
        XCTAssertEqual(best?.set.weight, 105)
        XCTAssertEqual(best?.set.reps, 10)
        XCTAssertEqual(best?.date, day(7))
        XCTAssertNil(TrainingProgress.best(exerciseId: "hack-squat", in: all))

        let series = TrainingProgress.series(exerciseId: "leg-press", in: all)
        XCTAssertEqual(series.map(\.date), [day(0), day(7), day(14)])
        XCTAssertEqual(series[1].value, 140, accuracy: 0.001)
        XCTAssertEqual(TrainingProgress.sessions(with: "leg-press", in: all).map(\.session.id), [three.id, two.id, one.id])

        let last = TrainingProgress.last(exerciseId: "leg-press", before: day(14), in: all)
        XCTAssertEqual(last?.session.id, two.id)
        XCTAssertNil(TrainingProgress.last(exerciseId: "leg-press", before: day(0), in: all))
    }

    func testSeriesForBodyweightAndTimed() {
        var s = session(.a, .home)
        log(&s, "a.home.2", weight: nil, [14, 18], at: t0)
        log(&s, "a.home.7", weight: nil, [25, 40], at: t0)
        s.finish(at: t0.addingTimeInterval(1800))
        XCTAssertEqual(TrainingProgress.series(exerciseId: "push-up", in: [s]).map(\.value), [18])
        XCTAssertEqual(TrainingProgress.series(exerciseId: "side-plank", in: [s]).map(\.value), [40])
    }

    func testTopOfRange() {
        var s = session()
        log(&s, "a.gym.1", weight: 100, [12, 12, 12], at: t0)
        XCTAssertTrue(TrainingProgress.topOfRange(s.exercises[0], intro: false))
        XCTAssertFalse(TrainingProgress.topOfRange(s.exercises[0], intro: true))
        XCTAssertEqual(TrainingProgress.advice(for: s.exercises[0]), .addWeight)

        log(&s, "a.gym.2", weight: 50, [10, 10, 9], at: t0)
        XCTAssertFalse(TrainingProgress.topOfRange(s.exercises[1], intro: false))
        log(&s, "a.gym.3", weight: 50, [12, 13], at: t0)
        XCTAssertFalse(TrainingProgress.topOfRange(s.exercises[2], intro: false), "one set is still open")

        var home = session(.a, .home)
        log(&home, "a.home.2", weight: nil, [20, 22, 20], at: t0)
        XCTAssertTrue(TrainingProgress.topOfRange(home.exercises[1], intro: false))
        XCTAssertEqual(TrainingProgress.advice(for: home.exercises[1]), .harderVariant)
        log(&home, "a.home.7", weight: nil, [45, 45], at: t0)
        XCTAssertTrue(TrainingProgress.topOfRange(home.exercises[6], intro: false))
    }

    func testSuggestedDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow")!
        func date(_ d: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: d, hour: 12))! }
        XCTAssertEqual(TrainingProgress.suggestedDay(today: date(23), last: .c, calendar: calendar), .a)   // Monday
        XCTAssertEqual(TrainingProgress.suggestedDay(today: date(25), last: nil, calendar: calendar), .b)  // Wednesday
        XCTAssertEqual(TrainingProgress.suggestedDay(today: date(27), last: .a, calendar: calendar), .c)   // Friday
        XCTAssertEqual(TrainingProgress.suggestedDay(today: date(24), last: .a, calendar: calendar), .b)   // Tuesday
        XCTAssertEqual(TrainingProgress.suggestedDay(today: date(28), last: nil, calendar: calendar), .a)  // Saturday
    }

    func testIntroSuggestionAfterABreak() {
        XCTAssertFalse(TrainingProgress.shouldSuggestIntro(lastSessionEnd: nil, now: t0))
        XCTAssertFalse(TrainingProgress.shouldSuggestIntro(lastSessionEnd: day(-13), now: t0))
        XCTAssertTrue(TrainingProgress.shouldSuggestIntro(lastSessionEnd: day(-14), now: t0))
    }

    // MARK: Text

    func testText() {
        XCTAssertEqual(TrainingText.weight(50), "50")
        XCTAssertEqual(TrainingText.weight(52.5), "52,5")
        XCTAssertEqual(TrainingText.weight(1.25), "1,25")
        XCTAssertEqual(TrainingText.target(sets: 3, min: 8, max: 12, measure: .reps, perSide: nil), "3×8–12")
        XCTAssertEqual(TrainingText.target(sets: 2, min: 20, max: 45, measure: .seconds, perSide: .side), "2×20–45 с на сторону")
        XCTAssertEqual(TrainingText.target(sets: 3, min: 8, max: 15, measure: .reps, perSide: .leg), "3×8–15 на ногу")

        var s = session(.a, .home)
        XCTAssertEqual(TrainingText.set(s.exercises[0].sets[0], in: s.exercises[0]), "—")
        XCTAssertEqual(TrainingText.sets(s.exercises[0]), "—")
        log(&s, "a.home.1", weight: 20, [12, 10, 10], at: t0)
        XCTAssertEqual(TrainingText.sets(s.exercises[0]), "20×12, 10, 10")
        log(&s, "a.home.2", weight: nil, [20, 15, 12], at: t0)
        XCTAssertEqual(TrainingText.sets(s.exercises[1]), "20, 15, 12")
        log(&s, "a.home.7", weight: nil, [40, 30], at: t0)
        XCTAssertEqual(TrainingText.sets(s.exercises[6]), "40 с, 30 с")
        XCTAssertEqual(TrainingText.set(LoggedSet(weight: 10, reps: 12), in: s.exercises[1]), "+10×12")

        var b = session(.b, .gym)
        log(&b, "b.gym.7", weight: 24, [40, 35], at: t0)
        XCTAssertEqual(TrainingText.sets(b.exercises[6]), "24 кг · 40 с, 24 кг · 35 с")
    }

    // MARK: Codable

    func testSessionRoundTrips() throws {
        var s = session()
        log(&s, "a.gym.1", weight: 102.5, [10, 9, 8], at: t0.addingTimeInterval(300))
        s.health = .savedByWatch
        s.kcal = 210
        s.finish(at: t0.addingTimeInterval(3600))
        let decoded = try JSONDecoder.rings.decode(TrainingSession.self, from: JSONEncoder.rings.encode(s))
        XCTAssertEqual(decoded, s)
    }

    func testSessionDecodesWithoutLaterKeys() throws {
        let json = """
        {"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","day":"b","location":"home","startedAt":"2026-11-25T07:00:00Z"}
        """
        let s = try JSONDecoder.rings.decode(TrainingSession.self, from: Data(json.utf8))
        XCTAssertEqual(s.day, .b)
        XCTAssertEqual(s.health, .none)
        XCTAssertFalse(s.intro)
        XCTAssertEqual(s.rev, 1)
        XCTAssertEqual(s.lastActivityAt, s.startedAt)
        XCTAssertTrue(s.exercises.isEmpty)
    }

    func testSettingsDecodeTolerantly() throws {
        let s = try JSONDecoder().decode(TrainingSettings.self, from: Data(#"{"restSeconds":90}"#.utf8))
        XCTAssertEqual(s.restSeconds, 90)
        XCTAssertEqual(s.location, .gym)
        XCTAssertEqual(s.meditationMinutes, 20)
        XCTAssertFalse(s.whoopHintDismissed)
    }

    func testOldWorkoutSummaryStillDecodes() throws {
        let json = #"{"start":"2026-11-12T06:00:00Z","end":"2026-11-12T07:00:00Z","title":"Бег","source":"appleHealth"}"#
        let w = try JSONDecoder.rings.decode(WorkoutSummary.self, from: Data(json.utf8))
        XCTAssertEqual(w.title, "Бег")
        XCTAssertNil(w.origin)
        XCTAssertNil(w.sessionId)
        XCTAssertNil(w.kcal)
    }

    func testProgrammeRoundTrips() throws {
        let decoded = try JSONDecoder.rings.decode(Programme.self, from: JSONEncoder.rings.encode(programme))
        XCTAssertEqual(decoded, programme)
    }

    // MARK: Live state for the watch

    func testLiveStateDescribesTheCurrentSet() {
        var s = session()
        s.setValues(slotId: "a.gym.2", setIndex: 0, weight: 50, reps: 8, seconds: nil, now: t0)
        s.setDone(slotId: "a.gym.2", setIndex: 0, at: t0)
        let rest = t0.addingTimeInterval(120)
        let state = LiveWorkoutState.make(session: s, exerciseIndex: 1, restEndsAt: rest, restTotal: 120)
        XCTAssertEqual(state.title, "A · ЗАЛ")
        XCTAssertEqual(state.exerciseName, "Жим от груди в тренажёре")
        XCTAssertEqual(state.targetText, "3×6–10")
        XCTAssertEqual(state.slotId, "a.gym.2")
        XCTAssertEqual([state.exerciseIndex, state.exerciseCount, state.setIndex, state.setCount], [1, 7, 1, 3])
        XCTAssertEqual(state.plannedText, "50 кг")
        XCTAssertEqual([state.doneSets, state.totalSets], [1, 17])
        XCTAssertEqual(state.nextName, "Горизонтальная тяга с упором")
        XCTAssertEqual(state.restEndsAt, rest)
        XCTAssertFalse(state.allDone)
        XCTAssertEqual(state.rev, s.rev)

        let last = LiveWorkoutState.make(session: s, exerciseIndex: 99, restEndsAt: nil, restTotal: nil)
        XCTAssertEqual(last.exerciseIndex, 6)
        XCTAssertNil(last.nextName)
        XCTAssertEqual(last.plannedText, "")
    }

    func testWatchTickIsShownBeforeThePhoneAnswers() {
        let s = session()
        let state = LiveWorkoutState.make(session: s, exerciseIndex: 0, restEndsAt: nil, restTotal: nil, restSeconds: 90)
        let ticked = state.tickedLocally(at: t0)
        XCTAssertEqual([ticked.setIndex, ticked.doneSets], [1, 1])
        XCTAssertEqual(ticked.restEndsAt, t0.addingTimeInterval(90))
        XCTAssertEqual(ticked.restTotal, 90)
        XCTAssertEqual(ticked.rev, state.rev, "the phone's answer (a higher rev) must still replace it")
        // Nothing left to tick in this exercise.
        var complete = state
        complete.setIndex = complete.setCount
        XCTAssertEqual(complete.tickedLocally(at: t0), complete)
        var finished = state
        finished.phase = .finished
        XCTAssertEqual(finished.tickedLocally(at: t0), finished)
        // The last set of the session starts no rest.
        var last = state
        last.doneSets = last.totalSets - 1
        XCTAssertNil(last.tickedLocally(at: t0).restEndsAt)
        XCTAssertTrue(last.tickedLocally(at: t0).allDone)
    }

    /// The same state drives the Lock Screen Live Activity: it needs the start of the rest for its progress bar
    /// and must be Hashable to be the activity's content.
    func testLiveStateForTheLockScreen() throws {
        let s = session()
        let rest = t0.addingTimeInterval(120)
        let resting = LiveWorkoutState.make(session: s, exerciseIndex: 0, restEndsAt: rest, restTotal: 90)
        XCTAssertEqual(resting.restStartedAt, t0.addingTimeInterval(30))
        XCTAssertNil(LiveWorkoutState.make(session: s, exerciseIndex: 0, restEndsAt: nil, restTotal: nil).restStartedAt)
        // Without a total the bar starts at the end, never after it.
        XCTAssertEqual(LiveWorkoutState.make(session: s, exerciseIndex: 0, restEndsAt: rest, restTotal: nil).restStartedAt, rest)
        XCTAssertEqual(LiveWorkoutState.make(session: s, exerciseIndex: 0, restEndsAt: rest, restTotal: -5).restStartedAt, rest)

        let decoded = try JSONDecoder.rings.decode(LiveWorkoutState.self, from: JSONEncoder.rings.encode(resting))
        XCTAssertEqual(decoded, resting)
        XCTAssertEqual(Set([resting, decoded]).count, 1)
    }

    func testLiveStateOrdering() {
        var s = session()
        let old = LiveWorkoutState.make(session: s, exerciseIndex: 0, restEndsAt: nil, restTotal: nil)
        XCTAssertTrue(old.supersedes(nil))
        XCTAssertFalse(old.supersedes(old))
        s.setDone(slotId: "a.gym.1", setIndex: 0, at: t0)
        let newer = LiveWorkoutState.make(session: s, exerciseIndex: 0, restEndsAt: nil, restTotal: nil)
        XCTAssertTrue(newer.supersedes(old))
        XCTAssertFalse(old.supersedes(newer))
        // The end of a session always gets through, whatever the counter says.
        var finished = old
        finished.phase = .finished
        XCTAssertTrue(finished.supersedes(newer))
        let another = LiveWorkoutState.make(session: session(.b, .gym, at: day(1)), exerciseIndex: 0, restEndsAt: nil, restTotal: nil)
        XCTAssertTrue(another.supersedes(newer))
        XCTAssertFalse(newer.supersedes(another))
    }

    func testWatchEventsRoundTrip() throws {
        let id = UUID()
        let events: [WatchWorkoutEvent] = [
            .setDone(sessionId: id, slotId: "a.gym.1", setIndex: 2, at: t0),
            .skipRest(sessionId: id),
            .recording(sessionId: id, since: t0),
            .saved(sessionId: id, kcal: 214, averageHeartRate: 118, maxHeartRate: 151),
            .failed(sessionId: id, reason: "нет доступа"),
            .endedOnWatch(sessionId: id, at: t0),
        ]
        for event in events {
            let decoded = SyncKeys.decode(WatchWorkoutEvent.self, from: SyncKeys.encode(event))
            XCTAssertEqual(decoded, event)
            XCTAssertEqual(decoded?.sessionId, id)
        }
        XCTAssertNil(SyncKeys.decode(WatchWorkoutEvent.self, from: "text"))
        XCTAssertNil(SyncKeys.decode(WatchWorkoutEvent.self, from: nil))
    }
}
