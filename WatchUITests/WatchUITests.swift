import XCTest

/// Taps through the watch app in the simulator. The strength screen is fed a fixture (`-RingsWorkoutFixture`)
/// instead of a live session from the iPhone.
final class WatchUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ extra: [String]) {
        app.launchArguments = ["-RingsUITest", "-RingsReset", "-RingsDemo"] + extra
        app.launch()
    }

    private func element(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func assertShown(_ text: String, timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element(text).waitForExistence(timeout: timeout), "«\(text)» is not on screen", file: file, line: line)
    }

    private func assertGone(_ text: String, timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line) {
        let gone = NSPredicate(format: "exists == false")
        let result = XCTWaiter().wait(for: [expectation(for: gone, evaluatedWith: element(text))], timeout: timeout)
        XCTAssertEqual(result, .completed, "«\(text)» is still on screen", file: file, line: line)
    }

    func testRingsAndDetailScreens() {
        launch([])
        assertShown("ДАО-БОЙ")
        element("НАГРУЗКА").tap()
        assertShown("ПУЛЬСОВЫЕ ЗОНЫ")
        element("Назад").tap()
        element("ОСОЗНАННОСТЬ").tap()
        assertShown("ДЫХАНИЕ")
        assertShown("ТАЙМЕР")
    }

    func testWorkoutSetsRestAndFinish() {
        launch(["-RingsWorkoutFixture", "-RingsRest", "4", "-RingsRoute", "workout"])
        assertShown("Жим ногами")
        assertShown("ПОДХОД 1/3")
        assertShown("50×10")
        assertShown("цель 3×8–12")

        element("ПОДХОД ГОТОВ").tap()
        assertShown("ПОДХОД 2/3")
        assertShown("ОТДЫХ")
        element("ПРОПУСК").tap()
        assertGone("ОТДЫХ")

        element("ПОДХОД ГОТОВ").tap()
        assertShown("ПОДХОД 3/3")
        assertShown("ОТДЫХ")
        assertGone("ОТДЫХ", timeout: 10) // a 4-second rest ends by itself
        assertShown("ПОДХОД ГОТОВ")

        element("ПОДХОД ГОТОВ").tap()
        assertShown("ВСЕ ПОДХОДЫ")

        app.buttons["Завершить тренировку"].tap()
        assertShown("Завершить тренировку?")
        app.buttons["Завершить"].firstMatch.tap()
        assertShown("подходов")
        assertShown("ГОТОВО")
    }

    func testWorkoutScreenWithoutSession() {
        launch(["-RingsRoute", "workout"])
        assertShown("запускается на iPhone")
    }

    func testMeditationTimerRunsToTheEnd() {
        launch(["-RingsRoute", "meditation", "-RingsMeditationSeconds", "4"])
        assertShown("20")
        app.buttons["Больше"].tap()
        assertShown("30")
        app.buttons["Меньше"].tap()
        app.buttons["Меньше"].tap()
        assertShown("15")
        element("НАЧАТЬ").tap()
        assertShown("ЗАВЕРШИТЬ")
        assertShown("записано: 1 мин", timeout: 15)
        assertShown("НАЧАТЬ")
    }

    func testMeditationStoppedEarlyRecordsNothing() {
        launch(["-RingsRoute", "meditation"])
        element("НАЧАТЬ").tap()
        assertShown("ЗАВЕРШИТЬ")
        element("ЗАВЕРШИТЬ").tap()
        assertShown("НАЧАТЬ")
        XCTAssertFalse(element("записано").exists, "a few seconds must not be recorded")
    }
}
