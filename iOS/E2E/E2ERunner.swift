#if DEBUG
import ActivityKit
import AVFoundation
import HealthKit
import RingsCore
import SwiftUI
import UIKit
import UserNotifications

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

    /// A Live Activity's Lock Screen view drawn into the screenshots (the Lock Screen itself cannot be captured).
    private func picture<V: View>(_ name: String, _ view: V) {
        let renderer = ImageRenderer(content: view.frame(width: 360).environment(\.colorScheme, .dark))
        renderer.scale = 3
        let url = shots.appendingPathComponent("\(name).png")
        try? renderer.uiImage?.pngData()?.write(to: url)
        check(FileManager.default.fileExists(atPath: url.path), "picture \(name)")
    }

    // MARK: Live Activities

    private let live = LiveActivities.shared

    /// Live Activities can be switched off for the app in Settings; then the Lock Screen checks only leave a note.
    private func liveActivitiesOn() -> Bool {
        if live.enabled { return true }
        note("Live Activities are off (Settings → Дао-Бой) — the Lock Screen timer is NOT checked")
        return false
    }

    private func meditationActivity(_ id: UUID) -> Activity<MeditationActivityAttributes>? {
        Activity<MeditationActivityAttributes>.activities.first { $0.attributes.run.id == id }
    }

    private func workoutActivity(_ id: UUID) -> Activity<WorkoutActivityAttributes>? {
        Activity<WorkoutActivityAttributes>.activities.first { $0.attributes.sessionId == id }
    }

    private func zip<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
        guard let a, let b else { return nil }
        return (a, b)
    }

    private var liveError: String { live.lastError.map { " (\($0))" } ?? "" }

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
        if liveActivitiesOn() {
            check(workoutActivity(session.id)?.activityState == .active, "the session is on the Lock Screen (Live Activity)\(liveError)")
        }

        let slot = firstSlot
        training.setValues(slotId: slot, setIndex: 0, weight: 107.5, reps: 8, seconds: nil)
        check(training.active?.exercises[0].sets[1].weight == 107.5, "a new weight carries to the later open sets")
        check(training.active?.exercises[0].sets[1].reps == 12, "…but their reps stay")

        training.toggleSet(slotId: slot, setIndex: 0)
        check(training.active?.exercises[0].sets[0].done == true, "set 1 ticked")
        check(training.restEndsAt != nil, "rest timer started")
        if live.enabled {
            await live.settle()
            let shown = workoutActivity(session.id)?.content.state
            let restShown = zip(shown?.restEndsAt, training.restEndsAt).map { abs($0.timeIntervalSince($1)) < 0.01 } ?? false
            check(shown?.doneSets == 1 && restShown, "the Lock Screen shows the set and the rest")
            if let shown { picture("30-live-workout-rest", WorkoutActivityView(state: shown, palette: .colored)) }
        }
        let end = training.restEndsAt ?? Date()
        training.adjustRest(by: 30)
        check((training.restEndsAt ?? end).timeIntervalSince(end) > 29, "+30 moves the end of the rest")
        training.adjustRest(by: -30)
        training.skipRest()
        check(training.restEndsAt == nil, "skip ends the rest")
        if live.enabled {
            await live.settle()
            check(workoutActivity(session.id)?.content.state.restEndsAt == nil, "…on the Lock Screen too")
        }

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
        if live.enabled {
            await live.settle()
            let shown = workoutActivity(session.id)?.content.state
            check(shown?.doneSets == 3 && shown?.exerciseIndex == 1, "the Lock Screen follows to the next exercise")
            if let shown { picture("31-live-workout", WorkoutActivityView(state: shown, palette: .colored)) }
        }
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
        if training.active != nil {
            check(navigator.open(LiveActivityLinks.workout) && navigator.path == [.training, .workout],
                  "the Lock Screen link of a running session opens the session")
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
        let bundled = Bundle.main.url(forResource: "rings-gong-v1", withExtension: "wav").flatMap { try? Data(contentsOf: $0) }
        check(bundled == GongSynth.wav(), "the gong for the alarm ships in the app and is the synthesised one")
        await checkAlarmSet(run.id)
        if liveActivitiesOn() {
            check(meditationActivity(run.id)?.activityState == .active, "the timer is on the Lock Screen (Live Activity)\(liveError)")
            picture("32-live-meditation", MeditationActivityView(run: run, palette: .colored, state: .init(), stale: false))
        }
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
        await checkEndSignal(run.id)
        if live.enabled {
            await live.settle()
            let card = meditationActivity(run.id)
            check(card.map { $0.activityState != .active && $0.content.state.recordedMinutes == 1 } == true,
                  "the Lock Screen says «окончена · 1 мин»")
            if let card {
                picture("33-live-meditation-done", MeditationActivityView(run: run, palette: .colored, state: card.content.state, stale: false))
                await card.end(nil, dismissalPolicy: .immediate) // a test card is not left on the Lock Screen
            }
        }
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

    /// Right after the start: the end is in the system's alarms (AlarmKit), so it is heard like the Clock timer.
    private func checkAlarmSet(_ id: UUID) async {
        let set = await waitUntil(5) { self.meditation.alarmScheduled }
        if set {
            check(MeditationAlarm.isScheduled(id), "the end is a system alarm — heard in silent mode and at zero media volume")
        } else if MeditationAlarm.denied {
            note("alarms are turned off for Дао-Бой (Settings → Дао-Бой) — the end falls back to the app's gong and a notification")
        } else {
            check(false, "the end is a system alarm (state \(MeditationAlarm.state(id) ?? "none"), error \(MeditationAlarm.lastError ?? "none"))")
        }
    }

    /// Right after the end (the audio session is still active, so the volume is the one the timer saw). With the
    /// system alarm it alone rings. Without one the gong is trusted only when it can be heard; at zero media volume
    /// the backup notification must stay and ring.
    private func checkEndSignal(_ id: UUID) async {
        let volume = AVAudioSession.sharedInstance().outputVolume
        let percent = Int((volume * 100).rounded())
        let center = UNUserNotificationCenter.current()
        let allowed = await center.notificationSettings().authorizationStatus == .authorized
        let pending = await center.pendingNotificationRequests().contains { $0.identifier == MeditationTimer.notificationId }
        if meditation.lastEndSignal == .alarm {
            let ringing = await waitUntil(5) { MeditationAlarm.state(id) == "alerting" }
            check(ringing, "the system alarm is ringing (media volume \(percent)%)")
            check(!pending && !meditation.lastGongMuted, "…alone: no backup notification, no gong of the app's own on top")
            await pause(3)
            MeditationAlarm.stop(id)
            let stopped = await waitUntil(5) { MeditationAlarm.state(id) == nil }
            check(stopped, "the test alarm is stopped and gone")
        } else if GongSynth.audible(atVolume: volume) {
            check(!meditation.lastGongMuted && !pending,
                  "media volume \(percent)%: the gong is heard, the backup notification is taken back")
        } else {
            note("media volume is at zero — the gong itself is NOT heard; checking the notification takes over")
            check(meditation.lastGongMuted, "the timer knows its gong was silent (says so on the screen)")
            if allowed {
                check(pending, "the backup notification stays to signal the end (banner, vibration)")
            } else {
                note("notifications are not allowed for Дао-Бой — at zero volume nothing would signal the end")
            }
            center.removePendingNotificationRequests(withIdentifiers: [MeditationTimer.notificationId])
        }
    }

    private func meditationStopAndRestore() async {
        meditation.start(minutes: 5)
        check(meditation.run != nil, "a 5-minute timer started")
        let early = meditation.run?.id
        await pause(2)
        let alarmed = meditation.alarmScheduled
        meditation.stop()
        check(meditation.run == nil && meditation.finishedMinutes == nil, "stopped after 2 s: nothing recorded")
        if alarmed, let early {
            check(MeditationAlarm.state(early) == nil, "…and its alarm is taken back: it will not ring")
        }
        if live.enabled, let early {
            await live.settle()
            check(meditationActivity(early).map { $0.activityState == .active } != true, "…and the Lock Screen timer is gone at once")
        }
        check(meditation.pendingCount == 0, "…and nothing queued for Apple Health")
        await pause(0.5)
        check(!meditation.audioRunning, "audio is released after an early stop")

        // The app died while a timer ran: the run is still on disk at the next launch.
        let saved = MeditationRun(start: Date().addingTimeInterval(-120), minutes: 10)
        training.store.saveMeditation(saved)
        meditation.restore()
        check(meditation.run?.id == saved.id, "a running timer is picked up after a restart")
        check((meditation.run?.remaining(now: Date()) ?? 0) > 470, "…with the time that is really left")
        if live.enabled {
            check(meditationActivity(saved.id)?.activityState == .active, "…and its Lock Screen timer is there\(liveError)")
        }
        if alarmed {
            let set = await waitUntil(5) { self.meditation.alarmScheduled }
            check(set && MeditationAlarm.isScheduled(saved.id), "…and its end is in the system alarms")
        }
        meditation.stop()
        if alarmed {
            check(MeditationAlarm.state(saved.id) == nil, "stopping it takes the alarm back")
        }
        check(meditation.finishedMinutes == 2, "stopping it records the 2 minutes that passed")
        let written = await waitUntil(10) { await !self.health.mindfulSessions(syncId: saved.id).isEmpty }
        check(written, "…in Apple Health")
        await health.deleteMindfulSession(syncId: saved.id)
        let cleaned = await health.mindfulSessions(syncId: saved.id).isEmpty
        check(cleaned, "test record removed from Apple Health")
        meditation.finishedMinutes = nil

        // A Lock Screen timer whose session is gone (the app was killed and its run lost) goes at the next launch.
        if live.enabled {
            let stray = MeditationRun(start: Date(), minutes: 5)
            let orphan = try? Activity.request(attributes: MeditationActivityAttributes(run: stray, palette: .colored),
                                               content: ActivityContent(state: .init(), staleDate: nil), pushType: nil)
            check(orphan != nil, "a stray Lock Screen timer was put up for the check")
            meditation.restore()
            await live.settle()
            check(orphan.map { $0.activityState == .active } != true, "a Lock Screen timer without a session is taken away at launch")
        }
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
        let discarded = training.active?.id
        training.discard()
        check(training.active == nil && training.sessions.count == before, "a discarded session leaves no trace")
        if live.enabled, let discarded {
            await live.settle()
            check(workoutActivity(discarded).map { $0.activityState == .active } != true, "…and is gone from the Lock Screen")
        }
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
        if live.enabled, let id = training.active?.id {
            check(workoutActivity(id)?.activityState == .active, "the session is still on the Lock Screen after the restart\(liveError)")
            check(Activity<WorkoutActivityAttributes>.activities.filter { $0.activityState == .active }.count == 1,
                  "…exactly once")
        }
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
        let alarm = meditation.lastEndSignal == .alarm
        if alarm {
            check(MeditationAlarm.state(run.id) == "alerting", "the end rang as a system alarm (screen locked: \(sawBackground))")
        } else if meditation.lastGongMuted {
            note("media volume was at zero — the end was signalled by the notification (banner, vibration), not the gong")
        }
        if live.enabled {
            await live.settle()
            let card = meditationActivity(run.id)
            check(card?.content.state.recordedMinutes == Int((run.planned / 60).rounded()),
                  "the gong turned the Lock Screen timer into «окончена» (screen locked: \(sawBackground))")
            await card?.end(nil, dismissalPolicy: .immediate)
        }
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
        if alarm {
            MeditationAlarm.stop(run.id) // in case «Стоп» was not pressed
        }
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
