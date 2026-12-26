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

        // Drinks opens on History.
        XCTAssertTrue(app.buttons["Previous year"].waitForExistence(timeout: 10))
        sleep(1)
        snap("00-opens-on-history")
        app.buttons["Today"].tap()
        XCTAssertTrue(app.buttons["Log a drink"].waitForExistence(timeout: 5))
        sleep(1)
        snap("01-today")

        app.buttons["Log a drink"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        sleep(1)
        snap("02-log")

        // Mark today a dry day: the panel closes, and Today shows it.
        app.buttons["Dry day"].tap()
        XCTAssertTrue(app.buttons["Log a drink"].waitForExistence(timeout: 5))
        sleep(1)
        snap("02b-today-dry-day")
        app.buttons["Log a drink"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        sleep(1)
        snap("02a-dry-day")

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

        // History starts on today, so Add a drink adds to today; it opens Log a drink.
        let addToDay = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add a drink to '")).firstMatch
        if addToDay.waitForExistence(timeout: 3) {
            XCTAssertTrue(addToDay.label.contains("December 1"), "History should start on today, not \(addToDay.label)")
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

        // Meditation, from (made-up) Apple Health sessions, and its plan.
        app.buttons["Meditate"].tap()
        XCTAssertTrue(app.buttons["Previous year"].waitForExistence(timeout: 5))
        sleep(1)
        snap("40-meditation")
        let makePlan = app.buttons["Make a plan"]
        let plan = makePlan.exists ? makePlan : app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Plan this'")).firstMatch
        if plan.waitForExistence(timeout: 3) {
            plan.tap()
            XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 5))
            app.buttons["More"].tap()
            sleep(1)
            snap("41-meditation-plan")
            app.buttons["Save"].tap()
            sleep(1)
            snap("42-meditation-with-plan")
        }
        // The page doesn't scroll: a swipe on the year picks days, and the details follow.
        app.swipeUp()
        sleep(1)
        snap("43-meditation-swiped")
        // The year's running total against the plan.
        app.buttons["Trend"].tap()
        XCTAssertTrue(app.staticTexts["hours projected"].waitForExistence(timeout: 5)
                      || app.staticTexts["sessions projected"].waitForExistence(timeout: 2))
        sleep(1)
        snap("44-meditation-trend")
        app.swipeUp()
        sleep(1)
        snap("45-meditation-trend-scrolled")

        // Sleep, from (made-up) Apple Health nights with Oura scores: a year of nights by score, the
        // plans, then the trend by year, all time, week and month against them.
        app.buttons["Sleep"].tap()
        XCTAssertTrue(app.buttons["Trend"].waitForExistence(timeout: 5))
        sleep(1)
        snap("50-sleep-nights")
        let planLink = app.buttons["SleepPlanLink"]
        if planLink.waitForExistence(timeout: 3) {
            planLink.tap()
            XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 5))
            sleep(1)
            snap("51-sleep-plans")
            app.buttons["Save"].tap()
            sleep(1)
        }
        app.buttons["Trend"].tap()
        XCTAssertTrue(app.buttons["Year"].waitForExistence(timeout: 5))
        app.buttons["Year"].tap()
        sleep(1)
        snap("52-sleep-trend-year")
        app.buttons["All time"].tap()
        sleep(1)
        snap("53-sleep-trend-all-time")
        app.buttons["Week"].tap()
        sleep(1)
        snap("54-sleep-trend-week")
        app.buttons["Month"].tap()
        sleep(1)
        snap("55-sleep-trend-month")

        // Activity, from (made-up) Apple Watch days in Apple Health: a year of active days, the trend
        // against the three plans by year, week, month and all time, then the plans.
        app.buttons["Activity"].tap()
        XCTAssertTrue(app.buttons["Trend"].waitForExistence(timeout: 5))
        sleep(1)
        snap("56-activity-days")
        app.buttons["Trend"].tap()
        XCTAssertTrue(app.buttons["Year"].waitForExistence(timeout: 5))
        app.buttons["Year"].tap()
        sleep(1)
        snap("57-activity-trend-year")
        app.buttons["Week"].tap()
        sleep(1)
        snap("57a-activity-trend-week")
        app.buttons["Month"].tap()
        sleep(1)
        snap("57b-activity-trend-month")
        app.buttons["All time"].tap()
        sleep(1)
        snap("57c-activity-trend-all-time")
        app.buttons["Plans"].tap()
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 5))
        sleep(1)
        snap("58-activity-plans")
        // The active day and the Oura activity score that marks as many days.
        app.swipeUp()
        sleep(2)
        snap("58a-activity-plans-active-day")
        let cancel = app.buttons["Cancel"]
        for _ in 0..<3 where cancel.exists && !cancel.isHittable {
            app.swipeDown()
            sleep(1)
        }
        if cancel.exists && cancel.isHittable { cancel.tap() }
        sleep(1)

        // Weight, from (made-up) Withings weigh-ins in Apple Health: the plan first, then the year of
        // weigh-ins against it and the weekly trend.
        app.buttons["Weight"].tap()
        XCTAssertTrue(app.buttons["Trend"].waitForExistence(timeout: 5))
        sleep(1)
        snap("60-weight-no-plan")
        let weightPlan = app.buttons["WeightPlanLink"]
        if weightPlan.waitForExistence(timeout: 3) {
            weightPlan.tap()
            XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 5))
            sleep(1)
            snap("61-weight-plan")
            // A most-days plan: at or under 185 lb on 75% of days.
            app.buttons["At or under it most days"].tap()
            for _ in 0..<6 { app.buttons["Goal weight: raise"].tap() }
            sleep(1)
            snap("61a-weight-plan-most-days")
            app.buttons["Save"].tap()
            sleep(1)
        }
        snap("62-weight-weigh-ins")
        let dotSizes = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Dot sizes'")).firstMatch
        if dotSizes.waitForExistence(timeout: 3) {
            dotSizes.tap()
            XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 5))
            sleep(1)
            snap("62a-weight-dot-sizes")
            app.buttons["Cancel"].tap()
            sleep(1)
        }
        app.buttons["Trend"].tap()
        sleep(1)
        snap("63-weight-trend-month")
        app.buttons["Week"].tap()
        sleep(1)
        snap("64-weight-trend-week")
        app.buttons["Year"].tap()
        sleep(1)
        snap("65-weight-trend-year")
        app.buttons["All time"].tap()
        sleep(1)
        snap("66-weight-trend-all-time")
    }

    /// The new first launch on prefilled sample answers, down the step-by-step path to Today on a plan.
    func testFirstLaunch() throws {
        let app = launchFirstLaunch()
        answerTheQuestions(app)

        tap(app, "No", snap: "16-safety")
        tap(app, "Next", snap: "17-approach")
        tap(app, "See my plan", snap: "18-plan-type")
        tap(app, "Review and adjust the plan", snap: "19-plan-summary")
        XCTAssertTrue(app.buttons["Start this plan"].waitForExistence(timeout: 5))
        sleep(1)
        snap("20-plan-adjust")
        // The plan over next year (Jan 1 to Dec 31) and the rest of this year, then back.
        XCTAssertTrue(app.buttons["2027"].waitForExistence(timeout: 3))
        app.buttons["2027"].tap()
        sleep(1)
        snap("20a-plan-next-year")
        app.buttons["Rest of 2026"].tap()
        sleep(1)
        snap("20b-plan-rest-of-year")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'To '")).firstMatch.tap()
        sleep(1)
        app.buttons["One more dry day"].firstMatch.tap()
        sleep(1)
        snap("21-plan-adjust-more-dry")
        app.swipeUp()
        sleep(1)
        snap("22-plan-adjust-scrolled")
        app.buttons["Start this plan"].tap()

        finishCheckIns(app)
        snap("23-today-on-a-plan")

        // Tap the plan on Today to adjust it; Back leads to choosing another kind of plan.
        let plan = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Your plan'")).firstMatch
        if plan.waitForExistence(timeout: 3) {
            plan.tap()
            XCTAssertTrue(app.buttons["Save changes"].waitForExistence(timeout: 5))
            sleep(1)
            snap("23a-adjust-plan")
            app.buttons["Back"].tap()
            XCTAssertTrue(app.staticTexts["What would you like to do?"].waitForExistence(timeout: 5))
            sleep(1)
            snap("23b-adjust-change-kind")
            app.buttons["Close"].tap()
            XCTAssertTrue(app.buttons["Log a drink"].waitForExistence(timeout: 5))
        }
    }

    /// The clear-rules path: a custom rule typed in plain words, a habit rule, then Today.
    func testRulesPlan() throws {
        let app = launchFirstLaunch()
        answerTheQuestions(app, snaps: false)

        tap(app, "No")
        let rules = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Clear rules'")).firstMatch
        XCTAssertTrue(rules.waitForExistence(timeout: 5))
        rules.tap()
        tap(app, "Next")
        XCTAssertTrue(app.buttons["Review and adjust the rules"].waitForExistence(timeout: 5))
        // A text field that grows is a text view underneath.
        let change = app.textViews.firstMatch.waitForExistence(timeout: 3) ? app.textViews.firstMatch : app.textFields.firstMatch
        if change.exists {
            change.tap()
            change.typeText("No drinking during Lent")
        }
        sleep(1)
        snap("24-rules-summary")
        app.buttons["Review and adjust the rules"].tap()
        XCTAssertTrue(app.buttons["Start with these rules"].waitForExistence(timeout: 5))
        sleep(1)
        snap("25-rules")
        XCTAssertTrue(app.buttons["2027"].waitForExistence(timeout: 3))
        app.buttons["2027"].tap()
        sleep(1)
        snap("25a-rules-next-year")
        app.buttons["12 months"].tap()
        sleep(1)
        app.swipeUp()
        let water = app.buttons["Water between drinks"]
        if water.waitForExistence(timeout: 3) && water.isHittable { water.tap() }
        sleep(1)
        snap("26-rules-scrolled")
        app.buttons["Start with these rules"].tap()

        finishCheckIns(app)
        snap("27-today-on-rules")
    }

    /// Maintain: one line, the usual week corrected by half a drink, then Today.
    func testMaintainPlan() throws {
        let app = launchFirstLaunch()
        answerTheQuestions(app, snaps: false)

        tap(app, "No")
        let steady = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Maintain'")).firstMatch
        XCTAssertTrue(steady.waitForExistence(timeout: 5))
        steady.tap()
        tap(app, "Next")
        XCTAssertTrue(app.buttons["Start this plan"].waitForExistence(timeout: 5))
        sleep(1)
        snap("29-maintain")
        app.buttons["Half a drink more a week"].firstMatch.tap()
        sleep(1)
        snap("30-maintain-adjusted")
        app.buttons["Start this plan"].tap()

        finishCheckIns(app)
        snap("31-today-maintain")
    }

    private func launchFirstLaunch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-today", "2026-12-01", "-onboarding", "-sampleAnswers"]
        app.launch()
        return app
    }

    /// Standard drinks, the seven questions (already answered), what we heard and past data.
    private func answerTheQuestions(_ app: XCUIApplication, snaps: Bool = true) {
        tap(app, "Next", snap: snaps ? "11-standard-drink" : nil)
        tap(app, "Next", snap: snaps ? "12-question" : nil)
        // Tap Next until "What we heard" appears, rather than a fixed number of times: a tap that
        // lands on the outgoing screen during the fade between questions would leave us one short.
        let heard = app.buttons["That’s about right"].firstMatch
        for _ in 0..<10 where !heard.waitForExistence(timeout: 1) {
            let next = app.buttons["Next"].firstMatch
            if next.exists && next.isHittable { next.tap() }
            sleep(1)
        }
        tap(app, "That’s about right", snap: snaps ? "13-heard" : nil, timeout: 15)
        // Demo data already has history, so past data offers Next; a new phone says "I haven’t".
        let haveNot = app.buttons["I haven’t"].firstMatch
        tap(app, haveNot.waitForExistence(timeout: 3) ? "I haven’t" : "Next", snap: snaps ? "14-past-data" : nil)
        tap(app, "Next")
        tap(app, "Next", snap: snaps ? "15-why" : nil)
    }

    private func finishCheckIns(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Start"].waitForExistence(timeout: 5))
        // Choose None so the test isn't interrupted by the notification permission prompt.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'None'")).firstMatch.tap()
        app.buttons["Start"].tap()
        XCTAssertTrue(app.buttons["Log a drink"].waitForExistence(timeout: 10))
        sleep(1)
    }

    /// Waits for a button, optionally takes a screenshot, then taps it.
    private func tap(_ app: XCUIApplication, _ label: String, snap name: String? = nil, timeout: TimeInterval = 5) {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: timeout), "No “\(label)” button")
        if let name {
            sleep(1)
            snap(name)
        }
        button.tap()
        sleep(1)
    }

    func testWeeklyCheckIn() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-today", "2026-12-01", "-checkin"]
        app.launch()

        XCTAssertTrue(app.staticTexts["This week"].waitForExistence(timeout: 10))
        sleep(1)
        snap("28-check-in-week")
    }

    /// Settings › Sharing on the owner's side, and the invite sheet.
    func testSharing() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-today", "2026-12-01"]
        app.launch()

        XCTAssertTrue(app.buttons["Today"].waitForExistence(timeout: 10))
        app.buttons["Today"].tap()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 5))
        app.buttons["Settings"].tap()
        let share = app.buttons["ShareYourDeets"]
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        var tries = 0
        while !share.isHittable && tries < 8 {
            app.swipeUp()
            tries += 1
        }
        sleep(1)
        snap("70-settings-sharing")
        share.tap()
        XCTAssertTrue(app.buttons["InviteSomeone"].waitForExistence(timeout: 5))
        sleep(1)
        snap("71-sharing")
        app.buttons["InviteSomeone"].tap()
        XCTAssertTrue(app.buttons["MakeInvite"].waitForExistence(timeout: 5))
        sleep(1)
        snap("72-invite")
        app.buttons["Cancel"].tap()
    }

    /// Someone else's Deets, as their partner sees it.
    func testFollowing() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-today", "2026-12-01", "-following"]
        app.launch()

        XCTAssertTrue(app.buttons["More"].waitForExistence(timeout: 10))
        sleep(2)
        snap("73-following-drinks")
        for (section, name) in [("Sleep", "74-following-sleep"), ("Activity", "75-following-activity"),
                                ("Weight", "76-following-weight")] {
            let button = app.buttons[section].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
            sleep(2)
            snap(name)
        }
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
