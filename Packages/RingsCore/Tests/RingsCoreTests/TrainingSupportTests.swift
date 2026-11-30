import XCTest
@testable import RingsCore

final class TrainingSupportTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_795_000_000)

    // MARK: Health write validation

    func testWorkoutValidation() {
        XCTAssertNoThrow(try HealthWrite.validateWorkout(start: now.addingTimeInterval(-3600), end: now, now: now))
        func problem(_ start: Date, _ end: Date) -> HealthWrite.Problem? {
            do { try HealthWrite.validateWorkout(start: start, end: end, now: now); return nil }
            catch { return error as? HealthWrite.Problem }
        }
        XCTAssertEqual(problem(now, now.addingTimeInterval(-10)), .endBeforeStart)
        XCTAssertEqual(problem(now.addingTimeInterval(-30), now), .tooShort)
        XCTAssertEqual(problem(now.addingTimeInterval(-7 * 3600), now), .tooLong)
        XCTAssertEqual(problem(now, now.addingTimeInterval(3600)), .inFuture)
        XCTAssertEqual(problem(now.addingTimeInterval(-31 * 86_400), now.addingTimeInterval(-31 * 86_400 + 3600)), .tooOld)
        XCTAssertEqual(problem(Date(timeIntervalSinceReferenceDate: .nan), now), .notFinite)
        XCTAssertEqual(problem(now.addingTimeInterval(-3600), Date(timeIntervalSinceReferenceDate: .infinity)), .notFinite)
        // A few seconds of clock difference between the watch and the phone are fine.
        XCTAssertNil(problem(now.addingTimeInterval(-3600), now.addingTimeInterval(30)))
    }

    func testMindfulValidation() {
        XCTAssertNoThrow(try HealthWrite.validateMindful(start: now.addingTimeInterval(-600), end: now, now: now))
        XCTAssertThrowsError(try HealthWrite.validateMindful(start: now, end: now, now: now))
        XCTAssertThrowsError(try HealthWrite.validateMindful(start: now.addingTimeInterval(-2 * 86_400), end: now, now: now))
    }

    func testEnergyValidation() {
        XCTAssertNoThrow(try HealthWrite.validate(kcal: 0))
        XCTAssertNoThrow(try HealthWrite.validate(kcal: 480))
        XCTAssertThrowsError(try HealthWrite.validate(kcal: -1))
        XCTAssertThrowsError(try HealthWrite.validate(kcal: 5001))
        XCTAssertThrowsError(try HealthWrite.validate(kcal: .nan))
    }

    func testEstimatedKcal() {
        // (5 − 1) × 80 kg × 1 h
        XCTAssertEqual(HealthWrite.estimatedKcal(met: 5, bodyMassKg: 80, duration: 3600)!, 320, accuracy: 0.001)
        XCTAssertEqual(HealthWrite.estimatedKcal(met: 4, bodyMassKg: 80, duration: 1800)!, 120, accuracy: 0.001)
        XCTAssertNil(HealthWrite.estimatedKcal(met: 5, bodyMassKg: nil, duration: 3600))
        XCTAssertNil(HealthWrite.estimatedKcal(met: 5, bodyMassKg: 5, duration: 3600))
        XCTAssertNil(HealthWrite.estimatedKcal(met: 5, bodyMassKg: 80, duration: 0))
        XCTAssertNil(HealthWrite.estimatedKcal(met: 1, bodyMassKg: 80, duration: 3600))
    }

    // MARK: Gong

    func testGongWavHeader() {
        let wav = GongSynth.wav(sampleRate: 8000, seconds: 1)
        XCTAssertEqual(wav.count, 44 + 8000 * 2)
        XCTAssertEqual(String(decoding: wav[0..<4], as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: wav[8..<16], as: UTF8.self), "WAVEfmt ")
        XCTAssertEqual(String(decoding: wav[36..<40], as: UTF8.self), "data")
        func u32(_ offset: Int) -> UInt32 { wav[offset..<offset + 4].enumerated().reduce(0) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) } }
        func u16(_ offset: Int) -> UInt16 { UInt16(wav[offset]) | UInt16(wav[offset + 1]) << 8 }
        XCTAssertEqual(u32(4), UInt32(36 + 16_000))
        XCTAssertEqual(u16(20), 1, "PCM")
        XCTAssertEqual(u16(22), 1, "mono")
        XCTAssertEqual(u32(24), 8000)
        XCTAssertEqual(u32(28), 16_000)
        XCTAssertEqual(u16(34), 16)
        XCTAssertEqual(u32(40), 16_000)
    }

    func testGongIsLoudEnoughNeverClipsAndFades() {
        let samples = GongSynth.samples(sampleRate: 8000, seconds: 4)
        XCTAssertEqual(samples.count, 32_000)
        let peak = samples.map { abs($0) }.max()!
        XCTAssertEqual(peak, 0.89, accuracy: 0.001)
        XCTAssertEqual(samples.first, 0)
        XCTAssertLessThan(abs(samples.last!), 0.01)
        func energy(_ range: Range<Int>) -> Float { range.reduce(0) { $0 + samples[$1] * samples[$1] } }
        XCTAssertGreaterThan(energy(0..<8000), energy(24_000..<32_000) * 4, "it decays")
        XCTAssertTrue(GongSynth.samples(seconds: 0).isEmpty)
    }

    func testGongIsNotHeardAtZeroMediaVolume() {
        // iOS 27, 2026-11-27: media volume 0 since the morning alarm — the gong played and nobody heard it.
        XCTAssertFalse(GongSynth.audible(atVolume: 0))
        XCTAssertFalse(GongSynth.audible(atVolume: 0.001))
        XCTAssertTrue(GongSynth.audible(atVolume: 1.0 / 16), "the lowest step of the volume buttons")
        XCTAssertTrue(GongSynth.audible(atVolume: 1))
    }

    func testEndSignalPrefersTheSystemAlarm() {
        // iOS 27, 2026-11-30: silent switch on, media volume 0 — only a system alarm (AlarmKit) is heard, like the Clock timer.
        XCTAssertEqual(MeditationEndSignal.choose(alarmScheduled: true, audioRunning: true, volume: 0), .alarm)
        XCTAssertEqual(MeditationEndSignal.choose(alarmScheduled: true, audioRunning: false, volume: 1), .alarm)
        XCTAssertEqual(MeditationEndSignal.choose(alarmScheduled: true, audioRunning: true, volume: 1), .alarm,
                       "never both: the alarm already plays the gong")
        XCTAssertEqual(MeditationEndSignal.choose(alarmScheduled: false, audioRunning: true, volume: 0.5), .gong)
        XCTAssertEqual(MeditationEndSignal.choose(alarmScheduled: false, audioRunning: true, volume: 0), .notification)
        XCTAssertEqual(MeditationEndSignal.choose(alarmScheduled: false, audioRunning: false, volume: 1), .notification)
    }

    // MARK: Meditation clock

    func testMeditationRun() {
        let run = MeditationRun(start: now, minutes: 20)
        XCTAssertEqual(run.planned, 1200)
        XCTAssertEqual(run.remaining(now: now.addingTimeInterval(300)), 900)
        XCTAssertEqual(run.remaining(now: now.addingTimeInterval(5000)), 0)
        XCTAssertEqual(run.progress(now: now.addingTimeInterval(600)), 0.5)
        XCTAssertEqual(run.progress(now: now.addingTimeInterval(-10)), 0)
        XCTAssertFalse(run.isOver(now: now.addingTimeInterval(1199)))
        XCTAssertTrue(run.isOver(now: now.addingTimeInterval(1200)))
        XCTAssertEqual(MeditationRun(start: now, minutes: 0).planned, 60)
    }

    func testMeditationRecordedEnd() {
        let run = MeditationRun(start: now, minutes: 20)
        XCTAssertNil(run.recordedEnd(stoppedAt: now.addingTimeInterval(59)), "under a minute is not a session")
        XCTAssertEqual(run.recordedEnd(stoppedAt: now.addingTimeInterval(420)), now.addingTimeInterval(420))
        // Found hours later (the app was killed): the session is as long as it was planned.
        XCTAssertEqual(run.recordedEnd(stoppedAt: now.addingTimeInterval(9000)), now.addingTimeInterval(1200))
        XCTAssertNil(run.recordedEnd(stoppedAt: now.addingTimeInterval(-50)))
    }

    func testMeditationRunRoundTrips() throws {
        let run = MeditationRun(start: now, minutes: 15)
        XCTAssertEqual(try JSONDecoder.rings.decode(MeditationRun.self, from: JSONEncoder.rings.encode(run)), run)
    }

    // MARK: File store

    private func makeStore() -> TrainingFileStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("rings-tests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return TrainingFileStore(directory: directory)
    }

    private func session(_ day: TrainingDay, at date: Date) -> TrainingSession {
        var s = TrainingSession.start(day: day, location: .gym, intro: false, programme: .seed, history: [], now: date)
        s.setDone(slotId: s.exercises[0].slotId, setIndex: 0, at: date)
        return s
    }

    func testStoreSavesAndLoadsSessionsOldestFirst() throws {
        let store = makeStore()
        XCTAssertTrue(store.loadSessions().isEmpty)
        let late = session(.b, at: now.addingTimeInterval(86_400))
        let early = session(.a, at: now)
        try store.save(late)
        try store.save(early)
        XCTAssertEqual(store.loadSessions(), [early, late])
        // Saving again replaces, never duplicates.
        var changed = early
        changed.kcal = 300
        try store.save(changed)
        XCTAssertEqual(store.loadSessions(), [changed, late])
        store.delete(late.id)
        XCTAssertEqual(store.loadSessions(), [changed])
    }

    func testStoreSkipsUnreadableFilesWithoutDeletingThem() throws {
        let store = makeStore()
        try store.save(session(.a, at: now))
        let broken = store.directory.appendingPathComponent("sessions/broken.json")
        try Data("{".utf8).write(to: broken)
        XCTAssertEqual(store.loadSessions().count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: broken.path))
    }

    func testActiveSessionSurvivesANewStoreInstance() {
        let store = makeStore()
        XCTAssertNil(store.loadActive())
        let active = session(.c, at: now)
        store.saveActive(active)
        XCTAssertEqual(TrainingFileStore(directory: store.directory).loadActive(), active)
        XCTAssertTrue(store.loadSessions().isEmpty, "the session in progress is not history yet")
        store.saveActive(nil)
        XCTAssertNil(store.loadActive())
    }

    func testMeditationInProgressIsPersisted() {
        let store = makeStore()
        let run = MeditationRun(start: now, minutes: 10)
        store.saveMeditation(run)
        XCTAssertEqual(TrainingFileStore(directory: store.directory).loadMeditation(), run)
        store.saveMeditation(nil)
        XCTAssertNil(store.loadMeditation())
    }

    func testDeleteAllLeavesAWorkingStore() throws {
        let store = makeStore()
        try store.save(session(.a, at: now))
        store.saveActive(session(.b, at: now))
        store.deleteAll()
        XCTAssertTrue(store.loadSessions().isEmpty)
        XCTAssertNil(store.loadActive())
        try store.save(session(.c, at: now))
        XCTAssertEqual(store.loadSessions().count, 1)
    }
}
