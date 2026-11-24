#if DEBUG
import AVFoundation
import HealthKit
import RingsCore
import SwiftUI
import UIKit

/// End-to-end scenarios that run inside the app on a real iPhone (see `scripts/e2e-device.sh`).
///
/// Xcode cannot attach to this iOS version, so nothing can drive the app from outside. The scenarios therefore run
/// in the app itself against the real things — Apple Health, the audio session, the file store, navigation — and
/// write a report that the script pulls back over USB. Everything a scenario writes to Apple Health it deletes again;
/// the strength log and settings it uses are a separate test copy (`TestHooks`).
@MainActor
final class E2ERunner {
    static let shared = E2ERunner()

    struct CaseResult: Codable {
        var name: String
        var passed: Bool
        var checks: [String]
        var seconds: Double
    }

    private let training = TrainingModel.shared
    private let meditation = MeditationTimer.shared
    private let health = HealthReader.shared
    private let selection = TestHooks.e2e ?? "all"
    private let base = TestHooks.runConfigURL.deletingLastPathComponent()
    private var results: [CaseResult] = []
    private var current: CaseResult?
    private var log: [String] = []
    private var started = false

    private var reportURL: URL { base.appendingPathComponent(TestHooks.value("-RingsReport") ?? "report.json") }
    private var shots: URL { base.appendingPathComponent("shots", isDirectory: true) }
    private static let leftActiveKey = "e2eLeftActive"

    func start() {
        guard !started else { return }
        started = true
        try? FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            await pause(1)
            if selection == "shots" {
                // One launch, pictures only: how the screens look on this phone.
                await run("workout_flow", workoutFlow)
                await run("screens_and_links", screensAndLinks)
                await run("meditation_timer", meditationTimer)
                training.discard()
            } else if selection == "persist" {
                await run("restart_restores_workout", restartRestoresWorkout)
                await run("background_gong", backgroundGong)
            } else {
                await run("programme", programme)
                await run("settings_survive_new_keys", settingsDecode)
                await run("history_and_progress", historyAndProgress)
                await run("workout_flow", workoutFlow)
                await run("screens_and_links", screensAndLinks)
                await run("meditation_timer", meditationTimer)
                await run("meditation_stop_and_restore", meditationStopAndRestore)
                await run("workout_to_apple_health", workoutToHealth)
                await run("empty_and_discarded", emptyAndDiscarded)
                await run("leave_active_for_restart", leaveActive)
            }
            finish()
        }
    }

    // MARK: Infrastructure

    private func run(_ name: String, _ body: () async -> Void) async {
        let began = Date()
        current = CaseResult(name: name, passed: true, checks: [], seconds: 0)
        say("---- \(name)")
        await body()
        current?.seconds = Date().timeIntervalSince(began)
        if let current { results.append(current) }
        current = nil
    }

    private func check(_ ok: Bool, _ message: String) {
        current?.checks.append((ok ? "✓ " : "✗ ") + message)
        if !ok { current?.passed = false }
        say((ok ? "  ok   " : "  FAIL ") + message)
    }

    private func note(_ message: String) {
        current?.checks.append("· " + message)
        say("  note " + message)
    }

    private func say(_ line: String) {
        log.append(line)
        NSLog("E2E %@", line)
    }

    private func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
    }

    @discardableResult
    private func waitUntil(_ timeout: Double, _ condition: () async -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if await condition() { return true }
            await pause(0.2)
        }
        return await condition()
    }

    private func shot(_ name: String) async {
        await pause(0.8)
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else {
            check(false, "screenshot \(name): no window")
            return
        }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let url = shots.appendingPathComponent("\(name).png")
        try? image.pngData()?.write(to: url)
        check(FileManager.default.fileExists(atPath: url.path), "screenshot \(name)")
    }

    private func finish() {
        let passed = results.filter(\.passed).count
        say("==== E2E: \(passed)/\(results.count) passed ====")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        try? log.joined(separator: "\n").write(to: reportURL.deletingPathExtension().appendingPathExtension("log"),
                                                atomically: true, encoding: .utf8)
        chainNextRun()
        try? encoder.encode(results).write(to: reportURL, options: .atomic)
        exit(0)
    }

    /// `run.json` may carry the arguments of the next launch; after the last one the test state is removed.
    private func chainNextRun() {
        let config = TestHooks.runConfigURL
        guard let data = try? Data(contentsOf: config),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let next = object["next"] as? [String],
              let nextData = try? JSONSerialization.data(withJSONObject: ["args": next]) else {
            try? FileManager.default.removeItem(at: config)
            if let directory = TestHooks.trainingDirectory { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
            TestHooks.defaults.removePersistentDomain(forName: "rings.test.\(TestHooks.stateName)")
            return
        }
        try? nextData.write(to: config, options: .atomic)
    }

    private var firstSlot: String { training.active?.exercises.first?.slotId ?? "" }

    // MARK: Scenarios

    private func programme() async {
        let counts = TrainingDay.allCases.flatMap { day in
            TrainingLocation.allCases.map { training.programme.variant(day, $0)?.slots.count ?? 0 }
        }
        check(counts.sorted() == [7, 7, 7, 8, 8, 8], "programme has 7/7/7/8/8/8 exercises (got \(counts))")
        check(training.programme.variant(.a, .gym)?.slots.first.flatMap { training.programme.exercise($0.exerciseId) }?.name == "Жим ногами",
              "A · ЗАЛ starts with «Жим ногами»")
        check(TestHooks.trainingDirectory.map { training.store.directory == $0 } ?? false,
              "the test uses its own log folder, not the real one")
    }

    private func settingsDecode() async {
        let old = Data(#"{"onboardingDone":true,"sleepNeedHours":7.5}"#.utf8)
        let decoded = try? JSONDecoder().decode(AppSettings.self, from: old)
        check(decoded?.onboardingDone == true && decoded?.sleepNeedHours == 7.5, "settings saved by an older version still load")
        check(decoded?.mindfulGoalMinutes == AppSettings().mindfulGoalMinutes, "missing keys take their defaults")
        let oldTraining = try? JSONDecoder().decode(TrainingSettings.self, from: Data(#"{"restSeconds":90}"#.utf8))
        check(oldTraining?.restSeconds == 90 && oldTraining?.meditationMinutes == 20, "training settings tolerate missing keys")
    }

    private func historyAndProgress() async {
        check(training.sessions.count == 3, "three seeded sessions are loaded from disk (got \(training.sessions.count))")
        let id = "leg-press"
        let exerciseId = training.sessions.last?.exercises.first?.exerciseId ?? id
        let series = TrainingProgress.series(exerciseId: exerciseId, in: training.sessions)
        check(series.count == 3 && series.map(\.value) == series.map(\.value).sorted(), "progress series has 3 rising points")
        let best = TrainingProgress.best(exerciseId: exerciseId, in: training.sessions)
        check(best?.set.weight == 105 && best?.set.reps == 12, "best set is 105×12")
        if let last = training.sessions.last, let exercise = last.exercises.first {
            check(TrainingProgress.topOfRange(exercise, intro: false), "last session reached the top of the range")
            check(!TrainingProgress.advice(for: exercise).text.isEmpty, "advice text: \(TrainingProgress.advice(for: exercise).text)")
        } else {
            check(false, "seeded session has exercises")
        }
        check(training.suggestsIntro == false, "no intro weeks suggested 2 days after the last session")
    }

    private func workoutFlow() async {
        if training.active != nil { training.discard() }
        training.settings.restSeconds = 3
        training.start(day: .a, location: .gym, intro: false)
        guard let session = training.active else { return check(false, "session started") }
        check(session.exercises.count == 7, "A · ЗАЛ session has 7 exercises")
        check(session.exercises[0].sets.count == 3, "first exercise has 3 sets")
        check(session.exercises[0].sets[0].weight == 105 && session.exercises[0].sets[0].reps == 12,
              "sets are prefilled from last time (105×12)")
        check(session.exercises[1].sets[0].weight == nil, "an exercise never done before starts empty")
        check(training.store.loadActive()?.id == session.id, "the running session is on disk")

        let slot = firstSlot
        training.setValues(slotId: slot, setIndex: 0, weight: 107.5, reps: 8, seconds: nil)
        check(training.active?.exercises[0].sets[1].weight == 107.5, "a new weight carries to the later open sets")
        check(training.active?.exercises[0].sets[1].reps == 12, "…but their reps stay")

        training.toggleSet(slotId: slot, setIndex: 0)
        check(training.active?.exercises[0].sets[0].done == true, "set 1 ticked")
        check(training.restEndsAt != nil, "rest timer started")
        let end = training.restEndsAt ?? Date()
        training.adjustRest(by: 30)
        check((training.restEndsAt ?? end).timeIntervalSince(end) > 29, "+30 moves the end of the rest")
        training.adjustRest(by: -30)
        training.skipRest()
        check(training.restEndsAt == nil, "skip ends the rest")

        training.toggleSet(slotId: slot, setIndex: 1)
        check(training.restEndsAt != nil, "rest started after set 2")
        let ended = await waitUntil(6) { self.training.restEndsAt == nil }
        check(ended, "a 3-second rest ends by itself")

        training.toggleSet(slotId: slot, setIndex: 0)
        check(training.active?.exercises[0].sets[0].done == false, "a tick can be removed")
        training.toggleSet(slotId: slot, setIndex: 0)
        training.skipRest()

        training.addSet(slotId: slot)
        check(training.active?.exercises[0].sets.count == 4, "+ подход adds a set")
        training.removeLastSet(slotId: slot)
        check(training.active?.exercises[0].sets.count == 3, "− подход removes it")

        check(training.exerciseIndex == 0, "still on the first exercise")
        training.toggleSet(slotId: slot, setIndex: 2)
        check(training.exerciseIndex == 1, "after the last set the next exercise is shown")
        training.skipRest()
        check(training.active?.doneSetCount == 3, "3 sets done")
        if let exercise = training.active?.exercises.first {
            check(TrainingProgress.e1RM(exercise) != nil, "estimated 1RM is available")
        }
        let reloaded = TrainingFileStore(directory: training.store.directory).loadActive()
        check(reloaded?.doneSetCount == 3 && reloaded?.exercises[0].sets[0].weight == 107.5, "every change is on disk")
    }

    private func screensAndLinks() async {
        let navigator = Navigator.shared
        navigator.path = []
        await shot("01-dashboard")
        check(navigator.open(URL(string: "trackerrings://training")!) && navigator.path == [.training], "trackerrings://training opens Силовая")
        await shot("02-training-active")
        navigator.path = [.training, .workout]
        await shot("03-workout")
        training.showExercise(0)
        await shot("04-workout-first-exercise")
        navigator.path = [.training, .trainingHistory]
        await shot("05-history")
        if let seeded = training.sessions.last {
            navigator.path = [.training, .trainingHistory, .session(seeded.id)]
            await shot("06-session")
            navigator.path = [.training, .exercise(seeded.exercises[0].exerciseId)]
            await shot("07-exercise-progress")
        }
        check(navigator.open(URL(string: "trackerrings://meditation")!) && navigator.path == [.meditation], "trackerrings://meditation opens the timer")
        await shot("08-meditation")
        check(navigator.open(URL(string: "trackerrings://stretch")!) && navigator.path == [.stretch], "trackerrings://stretch opens the stretching")
        await shot("19-stretch")
        let stretch = StretchModel.shared
        let before = stretch.log.target("butterfly")
        stretch.toggle("butterfly")
        check(stretch.doneToday == 1 && stretch.log.target("butterfly") == before + 1, "a ticked stretch is one second longer next time")
        await shot("20-stretch-ticked")
        stretch.toggle("butterfly")
        check(stretch.doneToday == 0 && stretch.log.target("butterfly") == before, "unticking takes the second back")
        navigator.path = [.settings]
        await shot("09-settings")
        for (route, name) in [(PhoneRoute.strain, "15-strain"), (.energy, "16-energy"), (.mind, "17-mind"), (.trainingHistory, "18-history-list")] {
            navigator.path = [route]
            await shot(name)
        }
        check(navigator.open(URL(string: "trackerrings://today")!) && navigator.path.isEmpty, "trackerrings://today returns to the rings")
        check(!navigator.open(URL(string: "trackerrings://whoop?x=1")!), "the WHOOP sign-in link is left to its sheet")
    }

    private func meditationTimer() async {
        TestHooks.meditationSeconds = 6
        defer { TestHooks.meditationSeconds = nil }
        meditation.start(minutes: 10)
        guard let run = meditation.run else { return check(false, "timer started") }
        check(abs(run.remaining(now: Date()) - 6) < 1, "test run is 6 s long")
        check(training.store.loadMeditation()?.id == run.id, "the run is on disk")
        await pause(1)
        check(meditation.audioRunning, "audio engine is running (keeps the app alive when locked)")
        check(AVAudioSession.sharedInstance().category == .playback, "audio session category is playback")
        Navigator.shared.path = [.meditation]
        await shot("10-meditation-running")
        let ended = await waitUntil(10) { self.meditation.run == nil }
        let late = Date().timeIntervalSince(run.plannedEnd)
        check(ended && late < 1.5, "the timer ended on time (\(String(format: "%.2f", late)) s after the planned end)")
        check(meditation.finishedMinutes == 1, "one minute recorded (got \(String(describing: meditation.finishedMinutes)))")
        check(training.store.loadMeditation() == nil, "the finished run is removed from disk")
        await shot("11-meditation-finished")
        let written = await waitUntil(10) { await !self.health.mindfulSessions(syncId: run.id).isEmpty }
        check(written, "the session is in Apple Health as mindful minutes")
        check(meditation.pendingCount == 0, "nothing left in the write queue")
        await meditation.flushPending()
        let count = await health.mindfulSessions(syncId: run.id).count
        check(count == 1, "writing again does not add a second record (got \(count))")
        await health.deleteMindfulSession(syncId: run.id)
        let cleaned = await health.mindfulSessions(syncId: run.id).isEmpty
        check(cleaned, "test record removed from Apple Health")
        Navigator.shared.path = []
        meditation.finishedMinutes = nil
    }

    private func meditationStopAndRestore() async {
        meditation.start(minutes: 5)
        check(meditation.run != nil, "a 5-minute timer started")
        await pause(2)
        meditation.stop()
        check(meditation.run == nil && meditation.finishedMinutes == nil, "stopped after 2 s: nothing recorded")
        check(meditation.pendingCount == 0, "…and nothing queued for Apple Health")
        await pause(0.5)
        check(!meditation.audioRunning, "audio is released after an early stop")

        // The app died while a timer ran: the run is still on disk at the next launch.
        let saved = MeditationRun(start: Date().addingTimeInterval(-120), minutes: 10)
        training.store.saveMeditation(saved)
        meditation.restore()
        check(meditation.run?.id == saved.id, "a running timer is picked up after a restart")
        check((meditation.run?.remaining(now: Date()) ?? 0) > 470, "…with the time that is really left")
        meditation.stop()
        check(meditation.finishedMinutes == 2, "stopping it records the 2 minutes that passed")
        let written = await waitUntil(10) { await !self.health.mindfulSessions(syncId: saved.id).isEmpty }
        check(written, "…in Apple Health")
        await health.deleteMindfulSession(syncId: saved.id)
        let cleaned = await health.mindfulSessions(syncId: saved.id).isEmpty
        check(cleaned, "test record removed from Apple Health")
        meditation.finishedMinutes = nil
    }

    private func workoutToHealth() async {
        guard let session = training.active else { return check(false, "the session from workout_flow is still running") }
        let status = health.store.authorizationStatus(for: .workoutType())
        check(status == .sharingAuthorized, "the app may write workouts to Apple Health (status \(status.rawValue))")
        // Apple Health refuses workouts shorter than a minute.
        let wait = 63 - Date().timeIntervalSince(session.startedAt)
        if wait > 0 {
            note("waiting \(Int(wait)) s so that the session is a minute long")
            await pause(wait)
        }
        training.finish()
        check(training.active == nil, "session closed")
        check(training.justFinished?.id == session.id, "summary is shown")
        check(training.sessions.count == 4, "the session is in the log")
        check(training.store.loadSessions().contains { $0.id == session.id } && training.store.loadActive() == nil, "…and on disk")
        check(training.session(session.id)?.exercises.allSatisfy { $0.sets.allSatisfy(\.done) } == true, "only done sets are kept")
        let saved = await waitUntil(20) { self.training.session(session.id)?.health == .savedByPhone }
        check(saved, "marked as written by the iPhone (state: \(String(describing: training.session(session.id)?.health)))")
        var workouts = await health.strengthWorkouts(sessionId: session.id)
        check(workouts.count == 1, "exactly one workout in Apple Health (got \(workouts.count))")
        if let workout = workouts.first {
            check(workout.workoutActivityType == .traditionalStrengthTraining, "it is a strength workout")
            check(workout.metadata?[HealthReader.workoutDetailKey] as? String == "A · ЗАЛ", "it carries «A · ЗАЛ»")
            check(abs(workout.duration - (training.session(session.id)?.duration ?? 0)) < 2, "its length matches the log")
            let kcal = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            note("energy in the workout: \(kcal.map { String(format: "%.1f kcal", $0) } ?? "none (no body mass in Health or no permission)")")
        }
        await training.writeToHealth(session.id)
        workouts = await health.strengthWorkouts(sessionId: session.id)
        check(workouts.count == 1, "writing again does not create a duplicate (got \(workouts.count))")
        await training.reconcile()
        workouts = await health.strengthWorkouts(sessionId: session.id)
        check(workouts.count == 1, "the launch-time reconcile leaves one record")

        await AppModel.shared.refresh()
        let rows = AppModel.shared.metrics.strain.workouts.filter { $0.sessionId == session.id }
        check(rows.count == 1, "the day's workout list shows it once, read back from Apple Health (got \(rows.count))")
        check(rows.first?.detail == "A · ЗАЛ", "…with its title")
        Navigator.shared.path = [.strain]
        await shot("12-strain-with-workout")
        Navigator.shared.path = [.training, .trainingHistory, .session(session.id)]
        await shot("13-finished-session")

        training.justFinished = nil
        training.deleteSession(session.id)
        check(training.session(session.id) == nil, "deleted from the log")
        let gone = await waitUntil(15) { await self.health.strengthWorkouts(sessionId: session.id).isEmpty }
        check(gone, "…and its record is removed from Apple Health")
        Navigator.shared.path = []
    }

    private func emptyAndDiscarded() async {
        let before = training.sessions.count
        training.start(day: .b, location: .home, intro: true)
        check(training.active?.exercises.count == 8, "B · ДОМ has 8 exercises")
        check(training.active?.exercises.allSatisfy { $0.sets.count <= 2 } == true, "intro weeks: at most 2 sets each")
        training.finish()
        check(training.active == nil && training.sessions.count == before, "finishing with no sets saves nothing")
        check(training.justFinished == nil, "…and shows no summary")

        training.start(day: .c, location: .gym, intro: false)
        check(training.active?.exercises.count == 8, "C · ЗАЛ has 8 exercises")
        training.toggleSet(slotId: firstSlot, setIndex: 0)
        training.discard()
        check(training.active == nil && training.sessions.count == before, "a discarded session leaves no trace")
        check(training.store.loadActive() == nil && training.restEndsAt == nil, "…on disk either, and the rest timer is gone")
    }

    private func leaveActive() async {
        training.start(day: .b, location: .gym, intro: false)
        guard let session = training.active else { return check(false, "session started") }
        training.setValues(slotId: firstSlot, setIndex: 0, weight: 42.5, reps: 9, seconds: nil)
        training.toggleSet(slotId: firstSlot, setIndex: 0)
        training.toggleSet(slotId: firstSlot, setIndex: 1)
        TestHooks.defaults.set(session.id.uuidString, forKey: Self.leftActiveKey)
        check(training.active?.doneSetCount == 2, "left a session with 2 done sets for the restart check")
    }

    // MARK: Second launch

    private func restartRestoresWorkout() async {
        let expected = TestHooks.defaults.string(forKey: Self.leftActiveKey)
        check(expected != nil, "the first launch left a session id")
        check(training.active?.id.uuidString == expected, "the session survived the restart")
        check(training.active?.doneSetCount == 2, "…with its 2 done sets")
        check(training.active?.exercises.first?.sets.first?.weight == 42.5, "…and its weights")
        check(training.sessions.count == 3, "the log is intact (got \(training.sessions.count))")
        Navigator.shared.path = [.training]
        await shot("14-training-after-restart")
        training.discard()
        Navigator.shared.path = []
    }

    /// Needs a person: lock the screen right after opening the app. Passes with a note if the screen stayed on.
    private func backgroundGong() async {
        TestHooks.meditationSeconds = 40
        defer { TestHooks.meditationSeconds = nil }
        meditation.start(minutes: 10)
        guard let run = meditation.run else { return check(false, "timer started") }
        Navigator.shared.path = [.meditation]
        var sawBackground = false
        var runningInBackground = false
        // Sampled inside the loop: once the gong sounds the person unlocks the phone, so the state after the
        // loop says nothing about where the app was when the timer fired.
        var lastState = UIApplication.shared.applicationState
        while meditation.run != nil, Date().timeIntervalSince(run.plannedEnd) < 60 {
            lastState = UIApplication.shared.applicationState
            if lastState == .background {
                sawBackground = true
                runningInBackground = meditation.audioRunning
            }
            await pause(0.1)
        }
        let late = Date().timeIntervalSince(run.plannedEnd)
        let stateAtEnd = lastState
        if sawBackground {
            check(runningInBackground, "audio kept running with the screen locked")
            check(late < 2, "the gong came on time with the screen locked (\(String(format: "%.2f", late)) s late)")
            check(stateAtEnd != .active, "the screen was still locked a moment before the gong (state \(stateAtEnd.rawValue))")
        } else {
            note("the screen was not locked during the 40 s — background behaviour NOT verified")
            check(late < 2, "the timer ended on time in the foreground (\(String(format: "%.2f", late)) s late)")
        }
        // Apple Health is locked together with the phone: the record is queued and written after unlock.
        let active = await waitUntil(180) { UIApplication.shared.applicationState == .active }
        // A person's step, not the app's: without it the checks below still tell whether the record got through.
        if !active { note("the app was not brought back to the front within 3 minutes") }
        await meditation.flushPending()
        let written = await waitUntil(15) { await !self.health.mindfulSessions(syncId: run.id).isEmpty }
        check(written, "the session reached Apple Health after unlocking")
        check(meditation.pendingCount == 0, "the write queue is empty")
        await health.deleteMindfulSession(syncId: run.id)
        let cleaned = await health.mindfulSessions(syncId: run.id).isEmpty
        check(cleaned, "test record removed from Apple Health")
        Navigator.shared.path = []
    }
}
#endif
