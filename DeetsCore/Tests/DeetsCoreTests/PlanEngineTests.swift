import XCTest
@testable import DeetsCore

/// The plan engine against the numbers worked out in the approved mockups.
final class PlanEngineTests: XCTestCase {
    let W = Serving.wine.standardDrinks, B = Serving.beer.standardDrinks, BO = StandardDrink.count(volumeML: 44, abv: 45)

    var moderateWeek: TypicalWeek { TypicalWeek([W, W, W, W, W + 2 * B, W + 1.86, 0]) }
    var moderateOccasions: [Occasion] {
        [Occasion(name: "Christmas week with family", from: Day(year: 2026, month: 12, day: 20), to: Day(year: 2027, month: 1, day: 1), multiplier: 1.7),
         Occasion(name: "Two weeks at the lake in July", from: Day(year: 2027, month: 7, day: 10), to: Day(year: 2027, month: 7, day: 24), multiplier: 1.6)]
    }
    var start: Day { Day(year: 2026, month: 12, day: 1) }

    func moderatePlan() -> StagedPlan {
        StagedPlan(start: start, now: moderateWeek, occasions: moderateOccasions, dryGoal: 2, biggestGoal: 3, weeklyGoal: 10)
    }

    func testStagedPlanDefaults() {
        let p = moderatePlan()
        XCTAssertEqual(moderateWeek.total, 13.9, accuracy: 0.05)
        XCTAssertEqual(p.goalTotal, 10, accuracy: 0.01)
        XCTAssertEqual(p.totalWeeks, 12)
        XCTAssertEqual(p.endDay, Day(year: 2027, month: 2, day: 23))
        let t = p.totals
        XCTAssertEqual(t.plan, 150, accuracy: 1.5)
        XCTAssertEqual(t.pace, 185, accuracy: 1.5)
        XCTAssertEqual(p.goalWeek.filter { $0 == 0 }.count, 2)
        XCTAssertLessThanOrEqual(p.goalWeek.max()!, 3.0001)
    }

    func testEachPaceMovesTheEndDate() {
        for stage in 0..<3 {
            var quick = moderatePlan(); quick.paces[stage] = 0
            var gentle = moderatePlan(); gentle.paces[stage] = 9
            XCTAssertEqual(quick.endDay, Day(year: 2027, month: 2, day: 2), "stage \(stage)")
            XCTAssertEqual(gentle.endDay, Day(year: 2027, month: 7, day: 27), "stage \(stage)")
            XCTAssertLessThan(quick.totals.plan, gentle.totals.plan)
        }
    }

    func testGoalButtonsChangeTheWeekNotTheTimeline() {
        var p = moderatePlan()
        p.dryGoal = 3
        XCTAssertEqual(p.goalTotal, 8.7, accuracy: 0.06)
        XCTAssertEqual(p.endDay, Day(year: 2027, month: 2, day: 23))
        p = moderatePlan(); p.biggestGoal = 2
        XCTAssertEqual(p.goalTotal, 8.0, accuracy: 0.06)
        p = moderatePlan(); p.addWeekly(1)
        XCTAssertEqual(p.goalTotal, 11, accuracy: 0.01)
        // Back to today's dry days: that stage holds steady and keeps its time.
        p = moderatePlan(); p.dryGoal = 1
        XCTAssertEqual(p.endDay, Day(year: 2027, month: 2, day: 23))
        XCTAssertFalse(p.stages[0].changes)
        // Fewer dry days than today opens Sunday as an average drinking day.
        p = moderatePlan(); p.dryGoal = 0
        XCTAssertEqual(p.goalWeek.filter { $0 == 0 }.count, 0)
    }

    func testWeeklyPlusStopsWhereTheOtherGoalsCapIt() {
        var p = moderatePlan()
        p.dryGoal = 4; p.biggestGoal = 1
        p.scale = p.scaleFor(weeklyTotal: 10)
        XCTAssertEqual(p.goalTotal, 3, accuracy: 0.01)
        XCTAssertFalse(p.canAddWeekly)
        XCTAssertNotNil(p.limitNote)
        XCTAssertFalse(moderatePlan().canRaiseBiggest && moderatePlan().biggestGoal >= moderateWeek.biggest)
    }

    func testHalfStepsAndNoFixedLimits() {
        XCTAssertEqual(1.9.nextHalf(up: true), 2)
        XCTAssertEqual(1.9.nextHalf(up: false), 1.5)
        XCTAssertEqual(2.0.nextHalf(up: true), 2.5)
        XCTAssertEqual(2.0.nextHalf(up: false), 1.5)
        XCTAssertEqual(0.5.nextHalf(up: false), 0)
        XCTAssertEqual(0.0.nextHalf(up: false), 0)
        XCTAssertEqual(4.47.nextHalf(up: true), 5)    // shown as 4.5, so the next half up is 5
        XCTAssertEqual(4.47.nextHalf(up: false), 4)

        // Drinks a week can go above today, until dry days and the limit leave no room.
        var p = moderatePlan()
        p.stepWeekly(up: true)
        XCTAssertEqual(p.goalTotal, 10.5, accuracy: 0.01)
        for _ in 0..<12 { p.stepWeekly(up: true) }
        XCTAssertGreaterThan(p.goalTotal, p.now.total)
        XCTAssertFalse(p.canAddWeekly)
        XCTAssertNotNil(p.limitNote)

        // The biggest day can go above today too, and a looser limit never inflates the week
        // past what the days themselves hold.
        var q = moderatePlan()
        q.biggestGoal = 1
        q.scale = q.scaleFor(weeklyTotal: 20)
        q.biggestGoal = 30
        XCTAssertTrue(q.canRaiseBiggest)
        XCTAssertLessThan(q.goalTotal, q.now.total)
    }

    func testGentlePlansStayAMonthPerStage() {
        let now = TypicalWeek([2 * B, 2 * B, 2 * B, 2 * B, 3 * B, 4 * B + 2 * BO, 3 * B])
        var p = StagedPlan(start: Day(year: 2026, month: 4, day: 1), now: now, dryGoal: 2, biggestGoal: 5, weeklyGoal: 17, gentleOnly: true)
        p.paces = [0, 0, 0]
        XCTAssertEqual(p.effectivePaces, [3, 3, 3])
        XCTAssertEqual(p.endDay, Day(year: 2026, month: 6, day: 24))
        XCTAssertEqual(p.goalTotal, 17, accuracy: 0.01)
        XCTAssertLessThan(p.totals.plan, p.totals.pace)
    }

    func testStepsListTheChanges() {
        let steps = moderatePlan().steps
        XCTAssertEqual(steps.first?.start, start)
        XCTAssertEqual(steps.last!.weekly, 10, accuracy: 0.01)
        XCTAssertEqual(steps.last!.dryDays, 2)
    }

    func testAllowanceBeforeAndDuringThePlan() {
        let p = moderatePlan()
        XCTAssertNil(p.allowance(on: start.adding(days: -1)))
        // A Sunday is dry from the start (they never drink on Sundays).
        let sunday = Day(year: 2026, month: 12, day: 6)
        XCTAssertEqual(sunday.mondayIndex, 6)
        XCTAssertTrue(p.isPlannedDry(on: sunday))
        // Christmas week keeps its bump (occasions as usual by default). Christmas Day is a Friday.
        let xmas = Day(year: 2026, month: 12, day: 25)
        XCTAssertGreaterThan(p.allowance(on: xmas)!, p.allowance(on: xmas.adding(days: -14))!)
    }

    // MARK: Rules

    func moderateRules() -> RulesPlan {
        RulesPlan(start: start, now: moderateWeek, occasions: moderateOccasions, dryWeekdays: [2, 6], dryWeeksPerMonth: 1, dryMonths: [1])
    }

    func testRulesYear() {
        let t = moderateRules().yearTotals
        XCTAssertEqual(t.plan, 500.6, accuracy: 1.5)
        XCTAssertEqual(t.pace, 760, accuracy: 1.5)
        XCTAssertEqual(t.dryDays, 175)
        XCTAssertEqual(t.dryNow, 52)
    }

    func testRulesAreFullyAdjustable() {
        var r = moderateRules()
        r.dryWeekdays = [2]           // Sunday unticked: it becomes a drinking day
        XCTAssertEqual(r.yearTotals.dryDays, 139)
        XCTAssertEqual(r.yearTotals.plan, 588.5, accuracy: 1.5)
        r.dryWeekdays = [0, 1, 2, 3, 4]
        XCTAssertEqual(r.yearTotals.dryDays, 272)
    }

    func testFirstFullWeek() {
        XCTAssertEqual(RulesPlan.firstFullWeek(year: 2026, month: 12), Day(year: 2026, month: 12, day: 7))
        XCTAssertEqual(RulesPlan.firstFullWeek(year: 2027, month: 2), Day(year: 2027, month: 2, day: 1))
    }

    func testRuleParser() {
        var r = moderateRules()
        func add(_ text: String) -> RuleParser.Outcome {
            let out = RuleParser.apply(text, to: r)
            if case .changed(let p, _) = out { r = p }
            return out
        }
        if case .changed(_, let said) = add("No drinking during Lent") {
            XCTAssertEqual(said, ["dry for Lent, Feb 10 to Mar 27"])
        } else { XCTFail("Lent") }
        XCTAssertEqual(r.stretches, [DryStretch(name: "Lent", from: Day(year: 2027, month: 2, day: 10), to: Day(year: 2027, month: 3, day: 27))])
        _ = add("Three dry days a week")
        XCTAssertEqual(r.dryWeekdays, [0, 2, 6])
        _ = add("Sober October")
        XCTAssertEqual(r.dryMonths, [1, 10])
        _ = add("No more than 3 drinks a night")
        XCTAssertEqual(r.dailyLimit, 3)
        XCTAssertEqual(add("Never drink alone"), .habit(HabitRule(text: "Never drink alone", tracking: .checkIn)))
        XCTAssertEqual(add("Nothing before 5 pm on weekends"), .habit(HabitRule(text: "Nothing before 5 pm on weekends", tracking: .logTimes)))
        XCTAssertEqual(add("I may have one at weddings"), .habit(HabitRule(text: "I may have one at weddings", tracking: .checkIn)))
        _ = add("Only on weekends")
        XCTAssertEqual(r.dryWeekdays, [0, 1, 2, 3, 4, 6])
        _ = add("Two dry weeks a month")
        XCTAssertEqual(r.dryWeeksPerMonth, 2)
    }

    func testEaster() {
        XCTAssertEqual(Holidays.easter(2026), Day(year: 2026, month: 4, day: 5))
        XCTAssertEqual(Holidays.easter(2027), Day(year: 2027, month: 3, day: 28))
    }

    // MARK: Answers and suggestions

    func testAnswerReaderFallback() {
        var a = Answers()
        a.frequency = "Most days. Never on Sundays."
        a.favorite = "Red wine. Beer when I'm out with friends."
        a.average = "A glass of wine with dinner, sometimes two. Friday is beers with friends, usually a couple."
        a.bigger = "Dinner parties, once or twice a month. Four or five glasses."
        a.more = "The holidays with family, especially Christmas week. Two weeks at the lake every July."
        a.why = "I want to sleep better, and prove to myself it's a choice."
        let p = AnswerReader.read(a, today: start)
        XCTAssertEqual(p.mainKind, .wine)
        XCTAssertEqual(p.days[6].total, 0)
        XCTAssertGreaterThan(p.days[4].counts[.beer] ?? 0, 0)
        XCTAssertEqual(p.biggerNightsPerMonth, 1.5)
        XCTAssertEqual(p.occasions.map(\.name), ["Christmas week", "The lake"])
        XCTAssertEqual(p.want, "You want to sleep better, and prove to yourself it's a choice.")
        XCTAssertTrue(p.summary.hasPrefix("It sounds like you drink most days, mostly wine"))
    }

    func testNudgeAddsAndRemovesTheMainKind() {
        var p = DrinkingProfile(days: [DayDrinks([.wine: 1]), DayDrinks([.wine: 1]), DayDrinks([.wine: 1]), DayDrinks([.wine: 1]),
                                       DayDrinks([.wine: 1, .beer: 2]), DayDrinks([.wine: 1]), DayDrinks()])
        XCTAssertEqual(p.math, "6 glasses of wine + 2 beers")
        p.nudge(1)
        XCTAssertEqual(p.math, "7 glasses of wine + 2 beers")
        XCTAssertEqual(p.days[6].total, 0, "Sunday stays dry")
        p.nudge(-2)
        XCTAssertEqual(p.math, "5 glasses of wine + 2 beers")
    }

    func testSuggestions() {
        let profile = DrinkingProfile(days: [DayDrinks([.wine: 1]), DayDrinks([.wine: 1]), DayDrinks([.wine: 1]), DayDrinks([.wine: 1]),
                                             DayDrinks([.wine: 1, .beer: 2]), DayDrinks([.wine: 1]), DayDrinks()],
                                      biggerNightsPerMonth: 1.5, biggerNightExtra: 3.5 * Serving.wine.standardDrinks)
        let s = PlanSuggestion.steps(profile: profile, start: start, gentle: false)
        XCTAssertEqual(s.dryGoal, 2)
        XCTAssertEqual(s.biggestGoal, 3)
        XCTAssertEqual(s.goalTotal, 10, accuracy: 0.01)
        XCTAssertEqual(s.totalWeeks, 12)
        let text = PlanSuggestion.text(for: s)
        XCTAssertEqual(text.heading, "Over the next three months")
        XCTAssertEqual(text.suggest, "We suggest working up to two dry days a week, keeping any one day to three drinks or fewer, and staying under ten drinks a week, the WHO’s low-risk level.")
        let r = PlanSuggestion.rules(profile: profile, start: start)
        XCTAssertEqual(r.dryWeekdays, [2, 6])
        XCTAssertEqual(PlanSuggestion.text(for: r).suggest, "Two dry days every week, one dry week every month, and a dry January.")
    }
}

/// Suggestions never loosen what someone already does.
final class LightDrinkerTests: XCTestCase {
    func testSuggestionsKeepTodaysDryDays() {
        let now = TypicalWeek([0, 0, 0, 0, 0, 4.5, 0])   // Saturdays only
        let start = Day(year: 2026, month: 12, day: 1)
        let p = PlanSuggestion.steps(now: now, occasions: [], start: start, gentle: false)
        XCTAssertEqual(p.dryGoal, 6)
        XCTAssertLessThanOrEqual(p.totals.plan, p.totals.pace)
        XCTAssertTrue(PlanSuggestion.text(for: p).suggest.hasPrefix("We suggest holding on to your six dry days a week"))
        let r = PlanSuggestion.rules(now: now, occasions: [], start: start)
        XCTAssertEqual(r.dryWeekdays.count, 6)
        XCTAssertFalse(r.dryWeekdays.contains(5))
    }

    /// Under two drinks a week, one day: no limit suggested, a small step down, and + can go back up.
    func testVeryLightDrinker() {
        let now = TypicalWeek([0, 0, 0, 0, 0, 1.9, 0])
        var p = PlanSuggestion.steps(now: now, occasions: [], start: Day(year: 2026, month: 12, day: 2), gentle: false)
        XCTAssertEqual(p.biggestGoal, 1.9, accuracy: 0.001)
        XCTAssertEqual(p.goalTotal, 1.5, accuracy: 0.01)
        XCTAssertEqual(PlanSuggestion.text(for: p).suggest, "We suggest holding on to your six dry days a week and staying under 1.5 drinks a week.")
        p.biggestGoal = 1
        XCTAssertTrue(p.canRaiseBiggest)
        p.biggestGoal = 1.9
        XCTAssertTrue(p.canRaiseBiggest)   // no fixed limits
    }

    /// Occasions bend the rules only as far as usual: never onto days they don't drink.
    func testOccasionsBendNoFurtherThanUsual() {
        let now = TypicalWeek([0, 0, 0, 0, 0, 4.5, 0])
        let xmas = Occasion(name: "Christmas week", from: Day(year: 2026, month: 12, day: 20), to: Day(year: 2027, month: 1, day: 1), multiplier: 1.7)
        let r = RulesPlan(start: Day(year: 2026, month: 12, day: 1), now: now, occasions: [xmas],
                          dryWeekdays: [0, 1, 2, 3, 4, 6], dryWeeksPerMonth: 1, dryMonths: [1])
        let t = r.yearTotals
        XCTAssertLessThan(t.plan, t.pace)
        XCTAssertEqual(r.allowance(on: Day(year: 2026, month: 12, day: 21)), 0)   // a Monday in Christmas week
        XCTAssertEqual(r.allowance(on: Day(year: 2026, month: 12, day: 26))!, 4.5 * 1.7, accuracy: 0.001)   // its Saturday
    }
}

/// Keep it steady: one line, their usual week, corrected in half drinks and whole dry days.
final class SteadyPlanTests: XCTestCase {
    let start = Day(year: 2026, month: 12, day: 2)
    let guess = TypicalWeek([2, 2, 0, 2, 3, 4, 0])

    func testStartsAtTheGuess() {
        let p = SteadyPlan(start: start, guess: guess)
        XCTAssertEqual(p.weekly, 13, accuracy: 0.001)
        XCTAssertEqual(p.dryDays, 2)
        XCTAssertEqual(p.allowance(on: start.adding(days: 3))!, guess.days[start.adding(days: 3).mondayIndex], accuracy: 0.001)
        XCTAssertNil(p.allowance(on: start.adding(days: -1)))
        XCTAssertEqual(p.runningTotal(days: 7).last!, 13, accuracy: 0.001)
    }

    func testCorrectingTheGuess() {
        var p = SteadyPlan(start: start, guess: guess)
        p.stepWeekly(up: true)
        XCTAssertEqual(p.weekly, 13.5, accuracy: 0.01)
        for _ in 0..<10 { p.stepWeekly(up: true) }
        XCTAssertEqual(p.weekly, 18.5, accuracy: 0.01)   // no fixed limit above the guess
        p = SteadyPlan(start: start, guess: guess)
        p.stepWeekly(up: false)
        XCTAssertEqual(p.weekly, 12.5, accuracy: 0.01)
        p.dryDays = 3
        XCTAssertEqual(p.week.filter { $0 == 0 }.count, 3)
        XCTAssertLessThan(p.weekly, 12.5)
    }

    func testOccasionsKeepTheirBumpAndItsAPlanLikeAnyOther() throws {
        let xmas = Occasion(name: "Christmas week", from: Day(year: 2026, month: 12, day: 20), to: Day(year: 2027, month: 1, day: 1), multiplier: 1.5)
        let p = SteadyPlan(start: start, guess: guess, occasions: [xmas])
        let friday = Day(year: 2026, month: 12, day: 25)
        XCTAssertEqual(p.allowance(on: friday)!, 3 * 1.5, accuracy: 0.001)
        let plan = DrinkingPlan.steady(p)
        XCTAssertEqual(try JSONDecoder().decode(DrinkingPlan.self, from: JSONEncoder().encode(plan)), plan)
        let t = PlanTracker(plan: plan, totals: DayTotals([]), today: start.adding(days: 10))
        XCTAssertNil(t.progress)
        XCTAssertTrue(t.isPlannedDry(on: Day(year: 2026, month: 12, day: 9)))   // a Wednesday
    }
}

/// Before someone starts tracking, Trends counts their usual week, so the year doesn't start at zero.
final class EstimateTests: XCTestCase {
    func testANewUsersYearStartsFromTheirUsualWeek() {
        let today = Day(year: 2026, month: 3, day: 1)
        let plan = DrinkingPlan.steady(SteadyPlan(start: today, guess: TypicalWeek(Array(repeating: 1, count: 7))))
        let logged = DayTotals([])
        let e = plan.estimate(totals: logged, today: today)!
        XCTAssertEqual(e.before, today)
        let t = TrendSummary(totals: logged, annualPlan: 300, year: 2026, today: today, estimate: e)
        XCTAssertEqual(t.estimatedDays, 59)
        XCTAssertEqual(t.yearToDate, 59, accuracy: 0.001)
        XCTAssertEqual(t.weeklyPace, 7, accuracy: 0.01)
        XCTAssertEqual(t.projectedYearEnd, 365, accuracy: 1.5)
        XCTAssertEqual(t.dryDays, 0)
        XCTAssertEqual(t.trackedDays, 0)
        XCTAssertTrue(t.weeks.first { !$0.isFuture }!.isEstimated)
        XCTAssertNil(t.changeVsLastYear)
        // Logged days always win over the estimate.
        let withLog = TrendSummary(totals: DayTotals([(today, 3.0)]), annualPlan: 300, year: 2026, today: today, estimate: e)
        XCTAssertEqual(withLog.yearToDate, 62, accuracy: 0.001)
        // Someone who's logged since last year gets no estimate.
        XCTAssertNil(plan.estimate(totals: DayTotals([(Day(year: 2025, month: 6, day: 1), 2.0)]), today: today))
    }

    func testTheReaderFindsAmountsInHowOften() {
        var a = Answers()
        a.frequency = "Most days, three glasses of wine with dinner. Never on Sundays."
        a.favorite = "Red wine."
        let p = AnswerReader.read(a, today: Day(year: 2026, month: 12, day: 1))
        XCTAssertEqual(p.days[0].counts[.wine], 3)
        XCTAssertEqual(p.days[6].total, 0)
    }
}

/// A shared first launch survives the round trip through JSON, as it's stored in iCloud.
final class OnboardingLogTests: XCTestCase {
    func testRoundTrip() {
        var a = Answers()
        a.frequency = "Most days, a glass of wine."
        a.why = "To sleep better."
        let today = Day(year: 2026, month: 12, day: 3)
        let profile = AnswerReader.read(a, today: today)
        let plan = PlanSuggestion.steps(now: profile.week, occasions: profile.occasions, start: today, gentle: false)
        let log = OnboardingLog(createdAt: Date(timeIntervalSince1970: 1_800_000_000), build: "1.0 (153)", tester: "t-1",
                                answers: a,
                                readings: [.init(correction: "", usedAppleIntelligence: false, profile: profile, seconds: 0.2)],
                                nudges: -1, heard: profile, history: nil, safetyYes: false, approach: "steps",
                                suggested: .steps(plan), chosen: .steps(plan),
                                customRules: [.init(text: "No drinking during Lent", outcome: "Added to your plan")],
                                planFeedback: "Too fast. I'd never give up Fridays.")
        let back = OnboardingLog.from(json: log.json())
        XCTAssertEqual(back, log)
        XCTAssertEqual(back?.planFeedback, "Too fast. I'd never give up Fridays.")
        // Launches shared before feedback was asked (no planFeedback key) still read.
        var old = log
        old.planFeedback = nil
        let oldJSON = old.json().replacingOccurrences(of: "\"planFeedback\" : null,", with: "")
        XCTAssertNotNil(OnboardingLog.from(json: oldJSON))
        XCTAssertTrue(log.json().contains("Most days, a glass of wine."))
    }
}

/// The plan waits when a week goes over.
final class PlanTrackerTests: XCTestCase {
    func plan() -> StagedPlan {
        StagedPlan(start: Day(year: 2026, month: 12, day: 7), now: TypicalWeek([2, 2, 2, 2, 3, 3, 0]), dryGoal: 1, biggestGoal: 3, weeklyGoal: 8)
    }

    func testOnPlanWeeksMoveOn() {
        let p = plan()
        // Log exactly what the plan allows for three weeks.
        var pairs: [(Day, Double)] = []
        for i in 0..<21 { let d = p.start.adding(days: i); pairs.append((d, p.allowance(on: d)!)) }
        let t = PlanTracker(plan: .steps(p), totals: DayTotals(pairs), today: p.start.adding(days: 21))
        XCTAssertEqual(t.planWeeks, [0, 1, 2, 3])
        XCTAssertEqual(t.weeksHeld, 0)
    }

    func testAWeekOverHoldsThePlan() {
        let p = plan()
        var pairs: [(Day, Double)] = []
        for i in 0..<14 { let d = p.start.adding(days: i); pairs.append((d, p.allowance(on: d)! + (i < 7 ? 1 : 0))) }
        let t = PlanTracker(plan: .steps(p), totals: DayTotals(pairs), today: p.start.adding(days: 14))
        XCTAssertEqual(t.planWeeks, [0, 0, 1])
        XCTAssertEqual(t.weeksHeld, 1)
        XCTAssertEqual(t.planWeek(calendarWeek: 5), 4)
        XCTAssertNotNil(t.progress)
        XCTAssertEqual(t.progress?.of, p.steps.count)
    }

    func testToday() {
        let p = plan()
        // On plan for two weeks, then today (day 16) with nothing yet.
        var pairs: [(Day, Double)] = []
        for i in 0..<14 { let d = p.start.adding(days: i); pairs.append((d, p.allowance(on: d)!)) }
        let today = p.start.adding(days: 16)
        let t = PlanToday(plan: .steps(p), totals: DayTotals(pairs), today: today)
        XCTAssertEqual(t.weeks.count, 2)
        XCTAssertFalse(t.sinceStart.isOver)
        XCTAssertFalse(t.last7.isOver)
        XCTAssertEqual(t.sinceStart.amount, (0..<14).reduce(0.0) { $0 + p.allowance(on: p.start.adding(days: $1))! }, accuracy: 0.001)
        XCTAssertTrue(t.sinceNote.hasSuffix("under plan"))
        XCTAssertEqual(t.dryPlanned, (0..<7).filter { t.tracker.isPlannedDry(on: today.adding(days: $0 - 6)) }.count)
    }

    func testYearTotal() {
        let p = plan()
        let before = Day(year: 2026, month: 12, day: 1)
        let t = PlanTracker(plan: .steps(p), totals: DayTotals([(before, 3.0)]), today: p.start)
        var expected = 3.0
        for i in 0..<25 { expected += p.allowance(on: p.start.adding(days: i))! }   // Dec 7 … Dec 31
        XCTAssertEqual(t.yearTotal(2026, totals: DayTotals([(before, 3.0)])), expected, accuracy: 0.001)
    }

    func testRulesPlansDontMove() {
        let r = RulesPlan(start: Day(year: 2026, month: 12, day: 1), now: TypicalWeek([2, 2, 2, 2, 3, 3, 0]), dryWeekdays: [2], dryWeeksPerMonth: 0, dryMonths: [])
        let t = PlanTracker(plan: .rules(r), totals: DayTotals([]), today: Day(year: 2026, month: 12, day: 20))
        XCTAssertTrue(t.isPlannedDry(on: Day(year: 2026, month: 12, day: 2)))
        XCTAssertNil(t.progress)
    }
}

final class TypicalWeekTests: XCTestCase {
    func testFromHistory() {
        let today = Day(year: 2026, month: 12, day: 1)
        // Two drinks every Friday for ten weeks.
        var pairs: [(Day, Double)] = []
        var d = today.adding(days: -70)
        while d < today { if d.mondayIndex == 4 { pairs.append((d, 2)) }; d = d.adding(days: 1) }
        let w = TypicalWeek.fromHistory(DayTotals(pairs), today: today)!
        XCTAssertEqual(w.days[4], 2, accuracy: 0.001)
        XCTAssertEqual(w.total, 2, accuracy: 0.001)
        XCTAssertNil(TypicalWeek.fromHistory(DayTotals([(today.adding(days: -3), 1.0)]), today: today))
    }

    func testHistoryKeepsHowOftenAndHowMuch() throws {
        let today = Day(year: 2026, month: 12, day: 1)
        // Four drinks every other Saturday.
        var pairs: [(Day, Double)] = []
        for i in 1...84 {
            let d = today.adding(days: -i)
            if d.mondayIndex == 5 && (i / 7) % 2 == 0 { pairs.append((d, 4)) }
        }
        let w = TypicalWeek.fromHistory(DayTotals(pairs), today: today)!
        XCTAssertEqual(w.biggest, 4, accuracy: 0.001)          // a real Saturday, not an average one
        XCTAssertEqual(w.often[5], 0.5, accuracy: 0.1)
        XCTAssertEqual(w.total, w.days[5], accuracy: 0.001)
        // A three-drink limit takes one off each of those Saturdays.
        let capped = w.shaped(dryDays: w.dryDays, cap: 3, scale: 1)
        XCTAssertEqual(capped[5], w.often[5] * 3, accuracy: 0.001)
        // Weeks saved before "often" existed read as drinking every week on their days.
        let old = try JSONDecoder().decode(TypicalWeek.self, from: Data(#"{"days":[0,0,0,0,2,3,0]}"#.utf8))
        XCTAssertEqual(old.often, [0, 0, 0, 0, 1, 1, 0])
        XCTAssertEqual(old.biggest, 3)
        XCTAssertEqual(try JSONDecoder().decode(TypicalWeek.self, from: JSONEncoder().encode(w)), w)
    }

    func testFromHistoryKeepsDryDaysAndBigDays() {
        let today = Day(year: 2026, month: 12, day: 1)
        // Thirteen weeks: 4 on every other Friday and Saturday, 1 on one Monday in thirteen.
        var pairs: [(Day, Double)] = []
        for i in 1...91 {
            let d = today.adding(days: -i)
            let week = i / 7
            if (d.mondayIndex == 4 || d.mondayIndex == 5) && week % 2 == 0 { pairs.append((d, 4)) }
            if d.mondayIndex == 0 && week == 3 { pairs.append((d, 1)) }
        }
        let totals = DayTotals(pairs)
        let w = TypicalWeek.fromHistory(totals, today: today)!
        XCTAssertEqual(w.dryDays, 5)
        XCTAssertEqual(w.days[0], 0)
        XCTAssertEqual(w.total, totals.sum(from: today.adding(days: -91), through: today) / 13, accuracy: 0.001)
        XCTAssertGreaterThan(w.biggest, 2)
    }
}

/// The plan screen's three ranges: the plan's own stretch, the rest of the year, and next year.
final class PlanWindowTests: XCTestCase {
    let W = Serving.wine.standardDrinks, B = Serving.beer.standardDrinks
    var week: TypicalWeek { TypicalWeek([W, W, W, W, W + 2 * B, W + 1.86, 0]) }
    var occasions: [Occasion] {
        [Occasion(name: "Christmas week with family", from: Day(year: 2026, month: 12, day: 20), to: Day(year: 2027, month: 1, day: 1), multiplier: 1.7),
         Occasion(name: "Two weeks at the lake in July", from: Day(year: 2027, month: 7, day: 10), to: Day(year: 2027, month: 7, day: 24), multiplier: 1.6)]
    }
    let start = Day(year: 2026, month: 12, day: 1)
    let christmas = Day(year: 2026, month: 12, day: 25)
    var staged: StagedPlan { StagedPlan(start: start, now: week, occasions: occasions, dryGoal: 2, biggestGoal: 3, weeklyGoal: 10) }
    var rules: RulesPlan { RulesPlan(start: start, now: week, occasions: occasions, dryWeekdays: [2, 6], dryWeeksPerMonth: 1, dryMonths: [1]) }

    func testRanges() {
        let p = staged
        let ahead = PlanWindow.ahead.range(start: p.start, naturalDays: p.naturalDays, today: christmas)
        XCTAssertEqual(ahead.start, start)
        XCTAssertEqual(ahead.end, p.endDay)

        let rest = PlanWindow.restOfYear.range(start: p.start, naturalDays: p.naturalDays, today: christmas)
        XCTAssertEqual(rest.start, christmas)
        XCTAssertEqual(rest.days, 7)
        XCTAssertEqual(rest.last, Day(year: 2026, month: 12, day: 31))

        let next = PlanWindow.nextYear.range(start: p.start, naturalDays: p.naturalDays, today: christmas)
        XCTAssertEqual(next.start, Day(year: 2027, month: 1, day: 1))
        XCTAssertEqual(next.last, Day(year: 2027, month: 12, day: 31))
        XCTAssertEqual(next.days, 365)

        // A leap year next year, and New Year's Eve.
        let leap = PlanWindow.nextYear.range(start: p.start, naturalDays: 84, today: Day(year: 2027, month: 6, day: 1))
        XCTAssertEqual(leap.days, 366)
        XCTAssertEqual(leap.last, Day(year: 2028, month: 12, day: 31))
        let eve = PlanWindow.restOfYear.range(start: p.start, naturalDays: 84, today: Day(year: 2026, month: 12, day: 31))
        XCTAssertEqual(eve.days, 1)

        XCTAssertEqual(PlanWindow.restOfYear.title(ahead: "To Feb 23", today: christmas), "Rest of 2026")
        XCTAssertEqual(PlanWindow.nextYear.title(ahead: "To Feb 23", today: christmas), "2027")
        XCTAssertEqual(PlanWindow.ahead.title(ahead: "To Feb 23", today: christmas), "To Feb 23")
    }

    func testStepDownTotals() {
        let p = staged
        // The plan's own stretch adds up to what the plan screen always showed.
        let own = p.totals(in: PlanWindow.ahead.range(start: p.start, naturalDays: p.naturalDays, today: christmas))
        XCTAssertEqual(own.plan, p.totals.plan, accuracy: 0.001)
        XCTAssertEqual(own.pace, p.totals.pace, accuracy: 0.001)

        // Four plain weeks after the last step are four goal weeks.
        let march = p.totals(in: PlanWindow.Range(start: Day(year: 2027, month: 3, day: 1), days: 28))
        XCTAssertEqual(march.plan, 4 * p.goalTotal, accuracy: 0.01)
        XCTAssertEqual(march.pace, 4 * week.total, accuracy: 0.01)
        XCTAssertEqual(march.dryDays, 8)

        // Next year: under today's pace, and more than a year of goal weeks (the steps and the lake).
        let year = p.totals(in: PlanWindow.nextYear.range(start: p.start, naturalDays: p.naturalDays, today: christmas))
        XCTAssertLessThan(year.plan, year.pace)
        XCTAssertGreaterThan(year.plan, p.goalTotal * 52)
        XCTAssertEqual(year.dryNow, 52)

        // Changing a goal changes next year's total.
        var fewer = p
        fewer.stepWeekly(up: false)
        XCTAssertLessThan(fewer.totals(in: PlanWindow.nextYear.range(start: p.start, naturalDays: p.naturalDays, today: christmas)).plan, year.plan)
    }

    func testRulesNextYear() {
        let r = rules
        XCTAssertEqual(r.yearTotals.dryDays, 175)
        // Dry January, after Christmas week (which runs through New Year's Day and bends the rules).
        let january = r.totals(in: PlanWindow.Range(start: Day(year: 2027, month: 1, day: 2), days: 30))
        XCTAssertEqual(january.dryDays, 30)
        XCTAssertEqual(january.plan, 0, accuracy: 0.0001)
        let year = r.totals(in: PlanWindow.nextYear.range(start: r.start, naturalDays: r.naturalDays, today: christmas))
        XCTAssertGreaterThan(year.dryDays, 31 + 52)
        XCTAssertLessThan(year.plan, year.pace)
    }

    func testSteadyRanges() {
        var s = SteadyPlan(start: start, guess: week, occasions: occasions)
        s.stepWeekly(up: false)
        let feb = s.totals(in: PlanWindow.Range(start: Day(year: 2027, month: 2, day: 1), days: 28))
        XCTAssertEqual(feb.plan, 4 * s.weekly, accuracy: 0.01)
        XCTAssertEqual(feb.plan, feb.pace, accuracy: 0.0001)
        let running = s.runningTotal(in: PlanWindow.Range(start: Day(year: 2027, month: 2, day: 1), days: 28))
        XCTAssertEqual(running.count, 28)
        XCTAssertEqual(running.last ?? 0, feb.plan, accuracy: 0.0001)
        XCTAssertEqual(s.runningTotal(days: SteadyPlan.naturalDays).count, 182)
        XCTAssertEqual(s.runningTotal(days: 0), [])
    }
}
