import Foundation
import RingsCore

/// Switches for automated tests (DEBUG builds only; in a release build every switch is off).
///
/// Arguments come from the launch arguments (simulator UI tests) or, on a real iPhone where an app cannot be
/// launched with arguments, from `Documents/e2e/run.json` written over USB by `scripts/e2e-device.sh`.
/// A test run never touches the real strength log or settings: it gets its own folder and its own defaults.
enum TestHooks {
    static var runConfigURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("e2e/run.json")
    }

    static let args: [String] = {
        #if DEBUG
        var all = ProcessInfo.processInfo.arguments
        if let data = try? Data(contentsOf: runConfigURL),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let extra = object["args"] as? [String] {
            all += extra
        }
        return all
        #else
        return []
        #endif
    }()

    static func contains(_ flag: String) -> Bool { args.contains(flag) }

    static func value(_ flag: String) -> String? {
        guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    /// Simulator UI tests.
    static let uiTest = contains("-RingsUITest")
    /// In-app scenarios on a device: `-RingsE2E all|<case,…>`.
    static let e2e = value("-RingsE2E")
    static let isolated = uiTest || e2e != nil
    static let stateName = value("-RingsState") ?? "ui"

    /// UI tests run without Apple Health unless asked; the device run always uses the real one.
    static let healthEnabled = !uiTest || contains("-RingsHealth")
    /// A test session must not start a real workout on the user's watch unless the run is about the watch.
    static let watchEnabled = !isolated || contains("-RingsWatch")
    static let notificationsEnabled = !uiTest

    static let restSeconds = value("-RingsRest").flatMap(Int.init)
    /// Length of a meditation run in seconds. The run is back-dated by a minute so that it is long enough to record.
    static var meditationSeconds = value("-RingsMeditationSeconds").flatMap(Double.init)

    static let defaults: UserDefaults = {
        guard isolated else { return .standard }
        let suite = "rings.test.\(stateName)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        if contains("-RingsReset") { defaults.removePersistentDomain(forName: suite) }
        return defaults
    }()

    static let trainingDirectory: URL? = {
        guard isolated else { return nil }
        let base = e2e != nil
            ? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("e2e")
            : FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("state-\(stateName)/Training", isDirectory: true)
        if contains("-RingsReset") { try? FileManager.default.removeItem(at: directory) }
        if value("-RingsSeed") == "history" { seedHistory(into: directory) }
        return directory
    }()

    /// UI tests on the watch start from a clean slate (the watch app keeps its state in the standard defaults).
    static let watchReset: Void = {
        guard uiTest, contains("-RingsReset"), let id = Bundle.main.bundleIdentifier else { return }
        UserDefaults.standard.removePersistentDomain(forName: id)
    }()

    /// The state the iPhone would send for a fresh «A · ЗАЛ» session — lets the watch screen be tested alone.
    static var workoutFixture: LiveWorkoutState? {
        guard contains("-RingsWorkoutFixture") else { return nil }
        var session = TrainingSession.start(day: .a, location: .gym, intro: false, programme: .seed, history: [], now: Date())
        guard let first = session.exercises.first else { return nil }
        for index in first.sets.indices {
            session.setValues(slotId: first.slotId, setIndex: index, weight: 50, reps: 10, seconds: nil, now: Date())
        }
        return .make(session: session, exerciseIndex: 0, restEndsAt: nil, restTotal: nil, restSeconds: restSeconds ?? 120)
    }

    /// A meditation run for tests: `seconds` long from now, started a minute ago.
    static func shortened(_ run: MeditationRun, now: Date = Date()) -> MeditationRun {
        guard let seconds = meditationSeconds else { return run }
        var short = run
        short.start = now.addingTimeInterval(-MeditationRun.minimumRecorded)
        short.plannedEnd = now.addingTimeInterval(seconds)
        return short
    }

    /// Three «A · ЗАЛ» sessions over two weeks; the last one reaches the top of the range in the first exercise.
    static func seedHistory(into directory: URL, now: Date = Date()) {
        let store = TrainingFileStore(directory: directory)
        guard store.loadSessions().isEmpty else { return }
        let plan: [(daysAgo: Double, weight: Double, reps: [Int])] = [(14, 100, [8, 8, 8]), (7, 105, [10, 10, 9]), (2, 105, [12, 12, 12])]
        var history: [TrainingSession] = []
        for item in plan {
            let start = now.addingTimeInterval(-item.daysAgo * 86_400)
            var session = TrainingSession.start(day: .a, location: .gym, intro: false, programme: .seed, history: history, now: start)
            guard let first = session.exercises.first else { return }
            for (index, reps) in item.reps.enumerated() {
                let at = start.addingTimeInterval(Double(index + 1) * 180)
                session.setValues(slotId: first.slotId, setIndex: index, weight: item.weight, reps: reps, seconds: nil, now: at)
                _ = session.setDone(slotId: first.slotId, setIndex: index, at: at)
            }
            session.finish(at: start.addingTimeInterval(45 * 60))
            session.health = .savedByWatch // settled: nothing to write to Apple Health for a fixture
            try? store.save(session)
            history.append(session)
        }
    }
}
