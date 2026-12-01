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

        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 5))
        sleep(1)
        snap("04-today-after-logging")

        app.buttons["Settings"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        sleep(1)
        snap("05-settings")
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
