import XCTest

/// Walks the main screens on demo data and saves a screenshot of each.
/// CI sets SCREENSHOT_DIR (via TEST_RUNNER_SCREENSHOT_DIR) and uploads the PNGs.
final class ScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testMainScreens() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-today", "2026-12-01"]
        app.launch()

        XCTAssertTrue(app.buttons["Log a drink"].waitForExistence(timeout: 10))
        snap("01-today")

        app.buttons["Log a drink"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        sleep(1)
        snap("02-log")

        // Log one of The Usual and check the confirmation appears.
        let usual = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add '")).firstMatch
        XCTAssertTrue(usual.waitForExistence(timeout: 5))
        usual.tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 5))
        snap("03-logged")

        // Press and hold one of The Usual to change it from now on.
        usual.press(forDuration: 1.2)
        let change = app.buttons["Change size or strength"]
        if change.waitForExistence(timeout: 5) {
            change.tap()
            XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 5))
            sleep(1)
            snap("09-edit-usual")
            app.buttons["Cancel"].tap()
            sleep(1)
        }

        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 5))
        sleep(1)
        snap("04-today-after-logging")

        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        sleep(1)
        snap("05-settings")
        app.buttons["Done"].tap()

        XCTAssertTrue(app.buttons["History"].waitForExistence(timeout: 5))
        app.buttons["History"].tap()
        XCTAssertTrue(app.buttons["Previous year"].waitForExistence(timeout: 5))
        sleep(1)
        snap("06-history")

        // Tap a logged drink to edit it.
        let entry = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Edit '")).firstMatch
        if entry.waitForExistence(timeout: 3) {
            entry.tap()
            XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 5))
            sleep(1)
            snap("10-edit-entry")
            app.buttons["Cancel"].tap()
            sleep(1)
        }

        // Add to the selected day opens Log a drink.
        let addToDay = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add a drink to '")).firstMatch
        if addToDay.waitForExistence(timeout: 3) {
            addToDay.tap()
            XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
            app.buttons["Close"].tap()
        }

        app.buttons["Trends"].tap()
        XCTAssertTrue(app.staticTexts["projected"].waitForExistence(timeout: 5))
        sleep(1)
        snap("07-trends")
        app.swipeUp()
        sleep(1)
        snap("08-trends-scrolled")
    }

    func testFirstLaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-today", "2026-12-01", "-onboarding"]
        app.launch()

        XCTAssertTrue(app.buttons["Next"].waitForExistence(timeout: 10))
        sleep(1)
        snap("11-first-launch-plan")
        app.buttons["Next"].tap()

        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 5))
        sleep(1)
        snap("12-first-launch-check-ins")
        // Choose None so the test isn't interrupted by the notification permission prompt.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'None'")).firstMatch.tap()
        app.buttons["Start"].tap()
        XCTAssertTrue(app.buttons["Log a drink"].waitForExistence(timeout: 10))
    }

    func testWeeklyCheckIn() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-today", "2026-12-01", "-checkin"]
        app.launch()

        XCTAssertTrue(app.staticTexts["This week"].waitForExistence(timeout: 10))
        sleep(1)
        snap("13-check-in-week")
    }

    private func snap(_ name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? shot.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }
}
