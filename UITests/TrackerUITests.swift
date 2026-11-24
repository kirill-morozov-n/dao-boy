import XCTest

/// Taps through the iPhone app in the simulator.
///
/// `-RingsUITest` gives every run its own strength log and settings and keeps Apple Health, WHOOP, the watch and
/// notification prompts out of the way (`Shared/AppShared/TestHooks.swift`). The Apple Health round trip is tested
/// separately on the real phone by `scripts/e2e-device.sh`, and here by `HealthUITests`.
class RingsUITestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func launch(_ extra: [String] = [], reset: Bool = true) {
        app.launchArguments = ["-RingsUITest", "-RingsRest", "4"] + (reset ? ["-RingsReset"] : []) + extra
        app.launch()
    }

    func element(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func button(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func assertShown(_ text: String, timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element(text).waitForExistence(timeout: timeout), "«\(text)» is not on screen", file: file, line: line)
    }

    func assertGone(_ text: String, timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line) {
        let gone = NSPredicate(format: "exists == false")
        let result = XCTWaiter().wait(for: [expectation(for: gone, evaluatedWith: element(text))], timeout: timeout)
        XCTAssertEqual(result, .completed, "«\(text)» is still on screen", file: file, line: line)
    }

    func tap(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = button(text)
        XCTAssertTrue(target.waitForExistence(timeout: 8), "no button «\(text)»", file: file, line: line)
        if !target.isHittable { app.swipeUp() }
        target.tap()
    }

    func back() { app.buttons["Назад"].firstMatch.tap() }

    func openTraining() {
        assertShown("ПРАКТИКА")
        tap("СИЛОВАЯ:")
        assertShown("ИСТОРИЯ")
    }

    func startWorkout() {
        openTraining()
        tap("НАЧАТЬ ТРЕНИРОВКУ")
        assertShown("ПЛАН")
    }
}

final class TrainingUITests: RingsUITestCase {
    func testProgrammeDaysPlacesAndIntroWeeks() {
        launch()
        openTraining()
        tap("A · ПН")
        tap("ЗАЛ")
        assertShown("Жим ногами")
        assertShown("3×8–12")
        assertShown("Pallof press")
        tap("ДОМ")
        assertGone("Жим ногами")
        tap("B · СР")
        tap("C · ПТ")
        tap("ЗАЛ")
        tap("A · ПН")
        assertShown("Жим ногами")
        app.switches.firstMatch.tap()
        assertShown("2×8–12") // intro weeks: two sets instead of three
        XCTAssertFalse(element("3×8–12").exists)
    }

    func testWorkoutSetsRestEditorAndFinish() {
        launch()
        openTraining()
        tap("A · ПН")
        tap("ЗАЛ")
        tap("НАЧАТЬ ТРЕНИРОВКУ")
        assertShown("ЦЕЛЬ 3×8–12")
        assertShown("0/17")
        assertShown("БЕЗ ЧАСОВ")

        // set 1 through the editor: 2 × +2,5 кг, reps 8 → 10
        tap("Подход 1:")
        assertShown("ПОДХОД 1")
        tap("ВЕС, КГ: больше")
        tap("ВЕС, КГ: больше")
        tap("ПОВТОРЫ: больше")
        tap("ПОВТОРЫ: больше")
        tap("ПОВТОРЫ: больше")
        tap("ПОДХОД СДЕЛАН")
        assertShown("Подход 1 выполнен")
        assertShown("1/17")
        assertShown("5×10")
        assertShown("Подход 2: 5 кг") // the weight carried over to the next set

        // rest timer
        assertShown("ОТДЫХ")
        tap("+30")
        tap("ПРОПУСК")
        assertGone("ОТДЫХ")

        tap("Отметить подход 2")
        assertShown("ОТДЫХ")
        assertGone("ОТДЫХ", timeout: 10) // the 4-second rest ends by itself
        assertShown("2/17")

        // untick and tick again
        tap("Подход 2 выполнен")
        assertShown("1/17")
        tap("Отметить подход 2")
        tap("ПРОПУСК")

        tap("+ ПОДХОД")
        assertShown("Отметить подход 4")
        assertShown("2/18")
        tap("− ПОДХОД")
        assertGone("Отметить подход 4")

        // the last set of the exercise moves on to the next one
        tap("Отметить подход 3")
        assertShown("Жим от груди в тренажёре")
        assertShown("2/7 · ЦЕЛЬ")
        tap("ПРОПУСК")
        tap("ПРЕД.")
        assertShown("1/7 · ЦЕЛЬ")
        tap("СЛЕД.")
        assertShown("2/7 · ЦЕЛЬ")

        tap("ЗАВЕРШИТЬ")
        assertShown("Завершить тренировку?")
        tap("Завершить и сохранить")
        assertShown("ТРЕНИРОВКА ЗАПИСАНА")
        assertShown("подходов")
        assertShown("КАК ЭТО ПОПАДАЕТ В WHOOP")
        tap("ГОТОВО")
        assertShown("НАЧАТЬ ТРЕНИРОВКУ")

        tap("ИСТОРИЯ")
        assertShown("ТРЕНИРОВОК: 1")
    }

    func testRunningWorkoutSurvivesAppRestart() {
        launch()
        startWorkout()
        tap("Отметить подход 1")
        assertShown("1/17")
        app.terminate()

        launch(reset: false)
        assertShown("ИДЁТ · 1/17")
        tap("СИЛОВАЯ:")
        assertShown("ИДЁТ ТРЕНИРОВКА")
        tap("ПРОДОЛЖИТЬ")
        assertShown("Подход 1 выполнен")
        back()
        tap("УДАЛИТЬ")
        tap("Удалить")
        assertShown("НАЧАТЬ ТРЕНИРОВКУ")
    }

    func testFinishingWithNoSetsSavesNothing() {
        launch()
        startWorkout()
        tap("ЗАВЕРШИТЬ")
        assertShown("сохранять нечего")
        tap("Завершить и сохранить")
        assertShown("НАЧАТЬ ТРЕНИРОВКУ")
        tap("ИСТОРИЯ")
        assertShown("Журнал пуст")
    }

    func testHistoryProgressPrefillAndDeleting() {
        launch(["-RingsSeed", "history"])
        assertShown("A ·") // the dashboard row shows the last session
        openTraining()
        tap("ИСТОРИЯ")
        assertShown("ТРЕНИРОВОК: 3")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "A · ЗАЛ")).firstMatch.tap()
        assertShown("УПРАЖНЕНИЯ")
        assertShown("105×12, 12, 12")
        tap("Жим ногами")
        assertShown("ЛУЧШИЙ ПОДХОД")
        assertShown("105×12")
        assertShown("147")
        assertShown("ПРИБАВЬ ВЕС")
        assertShown("График")
        assertShown("100×8, 8, 8")
        back()

        tap("Удалить тренировку")
        tap("Удалить")
        assertShown("ТРЕНИРОВОК: 2")
        back()

        // a new session of the same day starts from the last results
        tap("A · ПН")
        tap("ЗАЛ")
        tap("НАЧАТЬ ТРЕНИРОВКУ")
        assertShown("Прошлый раз")
        assertShown("Подход 1: 105×10")
        tap("ЗАВЕРШИТЬ")
        tap("Удалить без сохранения")

        // the whole log from Settings
        app.terminate()
        launch(["-RingsRoute", "settings"], reset: false)
        for _ in 0..<6 where !button("Удалить журнал силовых тренировок").isHittable { app.swipeUp() }
        tap("Удалить журнал силовых тренировок")
        tap("Удалить 2 тренировок")
        app.terminate()
        launch(["-RingsRoute", "history"], reset: false)
        assertShown("Журнал пуст")
    }
}

final class MeditationUITests: RingsUITestCase {
    private func openMeditation() {
        assertShown("ПРАКТИКА")
        tap("МЕДИТАЦИЯ:")
        assertShown("ДЛИТЕЛЬНОСТЬ")
    }

    func testStoppedEarlyRecordsNothing() {
        launch()
        openMeditation()
        tap("10 минут")
        tap("НАЧАТЬ · 10 МИН")
        assertShown("Осталось 10 минут")
        assertShown("ЗАВЕРШИТЬ")
        tap("ЗАВЕРШИТЬ")
        assertShown("ДЛИТЕЛЬНОСТЬ")
        XCTAssertFalse(element("записано в Здоровье").exists, "a few seconds must not be recorded")
        back()
        assertShown("ТАЙМЕР · 10 МИН") // the dashboard remembers the chosen length
    }

    func testTimerRunsToTheEnd() {
        launch(["-RingsMeditationSeconds", "5"])
        openMeditation()
        tap("НАЧАТЬ")
        assertShown("ЗАВЕРШИТЬ")
        assertShown("записано в Здоровье", timeout: 15)
        assertShown("НАЧАТЬ")
    }

    func testRunningTimerSurvivesAppRestart() {
        launch()
        openMeditation()
        tap("30 минут")
        tap("НАЧАТЬ · 30 МИН")
        assertShown("ЗАВЕРШИТЬ")
        app.terminate()

        launch(reset: false)
        assertShown("ИДЁТ ДО")
        tap("МЕДИТАЦИЯ:")
        assertShown("Осталось 30 минут")
        tap("ЗАВЕРШИТЬ")
        assertShown("ДЛИТЕЛЬНОСТЬ")
    }

    func testTimerButtonOnTheMindfulnessScreen() {
        launch(["-RingsRoute", "mind"])
        tap("ТАЙМЕР МЕДИТАЦИИ")
        assertShown("ДЛИТЕЛЬНОСТЬ")
    }
}

final class AppUITests: RingsUITestCase {
    func testDeepLinks() {
        launch()
        assertShown("ПРАКТИКА")
        XCUIDevice.shared.system.open(URL(string: "trackerrings://training")!)
        assertShown("НАЧАТЬ ТРЕНИРОВКУ", timeout: 15)
        XCUIDevice.shared.system.open(URL(string: "trackerrings://meditation")!)
        assertShown("ДЛИТЕЛЬНОСТЬ", timeout: 15)
        XCUIDevice.shared.system.open(URL(string: "trackerrings://today")!)
        assertShown("ПРАКТИКА", timeout: 15)
    }

    func testOldSettingsDoNotBringOnboardingBack() {
        launch(["-RingsLegacySettings"])
        assertShown("ПРАКТИКА")
    }

    func testSettingsShowTheWhoopRouteAndRestLength() {
        launch(["-RingsRoute", "settings"])
        for _ in 0..<6 where !element("КАК ЭТО ПОПАДАЕТ В WHOOP").exists { app.swipeUp() }
        assertShown("КАК ЭТО ПОПАДАЕТ В WHOOP")
        assertShown("Отдых между подходами")
    }
}

/// The real HealthKit of the simulator: a finished session must come back from Apple Health exactly once.
final class HealthUITests: RingsUITestCase {
    private func allowHealthAccess() {
        let sheet = XCUIApplication(bundleIdentifier: "com.apple.HealthUI.HealthPrivacyService")
        for host in [app!, sheet, XCUIApplication(bundleIdentifier: "com.apple.springboard")] {
            let all = host.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", ["Turn On All", "Включить все"])).firstMatch
            guard all.waitForExistence(timeout: 6) else { continue }
            all.tap()
            host.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", ["Allow", "Разрешить"])).firstMatch.tap()
            return
        }
    }

    func testFinishedWorkoutComesBackFromAppleHealthOnce() {
        launch(["-RingsHealth"])
        allowHealthAccess()
        startWorkout()
        tap("Отметить подход 1")
        tap("ПРОПУСК")
        // Apple Health refuses workouts shorter than a minute.
        Thread.sleep(forTimeInterval: 63)
        tap("ЗАВЕРШИТЬ")
        tap("Завершить и сохранить")
        assertShown("ТРЕНИРОВКА ЗАПИСАНА")
        assertShown("В ЗДОРОВЬЕ · IPHONE", timeout: 20)
        tap("ГОТОВО")
        back()
        tap("НАГРУЗКА")
        for _ in 0..<4 where !element("ЗАЛ").exists { app.swipeUp() }
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "· A · ЗАЛ"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 15), "the workout is not in the day's list")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "· A · ЗАЛ")).count, 1, "the workout is listed more than once")
    }
}
