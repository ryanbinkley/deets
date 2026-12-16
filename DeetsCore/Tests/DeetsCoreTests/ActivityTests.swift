import XCTest
@testable import DeetsCore

final class ActivityTests: XCTestCase {
    private let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func at(_ day: Day, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        utc.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute,
                                      second: second))!
    }

    private let monday = Day(year: 2026, month: 12, day: 7)

    func testEachTimeOverTheHeartRateCountsOnceHoweverLongItLasts() {
        let d = monday
        // An interval: readings every 5 seconds for two minutes count once.
        var readings: [Date] = (0..<24).map { at(d, 7, 0, 0).addingTimeInterval(Double($0) * 5) }
        // A reading missed for 40 seconds is the same time; three minutes later is a new one.
        readings.append(at(d, 7, 2, 35))
        readings.append(at(d, 7, 5, 40))
        readings.append(at(d, 7, 5, 45))
        // Another day.
        readings.append(at(d.adding(days: 1), 18, 0))
        let times = HeartRateTimes.count(readings.shuffled(), calendar: utc)
        XCTAssertEqual(times[d], 2)
        XCTAssertEqual(times[d.adding(days: 1)], 1)
        XCTAssertNil(times[d.adding(days: 2)])
    }

    func testDaysAreBuiltFromStepsHeartRateTimesAndWorkouts() {
        let d = monday
        let lift = StrengthSession(start: at(d, 18), minutes: 45, effort: 7)
        let days = ActivityDay.build(steps: [d: 8_200, d.adding(days: 1): 12_400, d.adding(days: 2): 0],
                                     maxHeartRate: [d: 141, d.adding(days: 3): 166],
                                     times: [d.adding(days: 3): 3],
                                     sessions: [lift], calendar: utc)
        XCTAssertEqual(days.map(\.day), [d, d.adding(days: 1), d.adding(days: 3)])
        XCTAssertEqual(days[0].strength, [lift])
        XCTAssertEqual(days[0].strengthMinutes, 45)
        XCTAssertEqual(days[0].effort, 7)
        XCTAssertEqual(days[2].timesOver, 3)
        XCTAssertEqual(days[2].steps, 0)
    }

    func testAnEffortRatingBelongsToItsWorkoutAndBeatsTheEstimate() {
        let d = monday
        let a = StrengthSession(start: at(d, 7), minutes: 40)
        let b = StrengthSession(start: at(d, 18), minutes: 50)
        let c = StrengthSession(start: at(d.adding(days: 1), 7), minutes: 30)
        let efforts = [
            // Rated with the workout's own times.
            EffortReading(start: at(d, 18), end: at(d, 18, 50), value: 8, rated: true),
            // The Watch's estimate for the same workout loses to the rating.
            EffortReading(start: at(d, 18), end: at(d, 18, 50), value: 5, rated: false),
            // Only an estimate for the morning one.
            EffortReading(start: at(d, 7), end: at(d, 7, 40), value: 6, rated: false),
            // Rated an hour after the workout ended.
            EffortReading(start: at(d.adding(days: 1), 8, 30), end: at(d.adding(days: 1), 8, 30), value: 4, rated: true),
            // Nothing near it.
            EffortReading(start: at(d.adding(days: 3), 12), end: at(d.adding(days: 3), 12), value: 9, rated: true),
        ]
        let out = StrengthSession.withEfforts([a, b, c], efforts)
        XCTAssertEqual(out.map(\.effort), [6, 8, 4])
    }

    func testAnActiveDayIsStrengthStepsOrGoingOverTheHeartRate() {
        let plans = ActivityPlans()
        let d = monday
        XCTAssertFalse(ActivityDots.isActive(ActivityDay(day: d, steps: 9_999, maxHeartRate: 150), plans: plans))
        XCTAssertTrue(ActivityDots.isActive(ActivityDay(day: d, steps: 10_000), plans: plans))
        XCTAssertTrue(ActivityDots.isActive(ActivityDay(day: d, steps: 2_000, maxHeartRate: 151), plans: plans))
        XCTAssertTrue(ActivityDots.isActive(ActivityDay(day: d, strength: [StrengthSession(start: at(d, 7), minutes: 30)]),
                                            plans: plans))
        XCTAssertNil(ActivityDots.level(ActivityDay(day: d, steps: 4_000, maxHeartRate: 120), plans: plans))
    }

    func testDotsGrowWithEffortStepsAndHeartRate() {
        let plans = ActivityPlans()
        let d = monday
        func level(_ day: ActivityDay) -> Double { ActivityDots.level(day, plans: plans) ?? -1 }
        let lift = { (effort: Double?) -> ActivityDay in
            ActivityDay(day: d, strength: [StrengthSession(start: self.at(d, 7), minutes: 30, effort: effort)])
        }
        XCTAssertEqual(level(lift(10)), 1, accuracy: 1e-9)
        XCTAssertEqual(level(lift(3)), 0.37, accuracy: 1e-9)
        XCTAssertEqual(level(lift(nil)), 0.55, accuracy: 1e-9)
        XCTAssertEqual(level(ActivityDay(day: d, steps: 10_000)), 0.15, accuracy: 1e-9)
        XCTAssertEqual(level(ActivityDay(day: d, steps: 15_000)), 0.575, accuracy: 1e-9)
        XCTAssertEqual(level(ActivityDay(day: d, steps: 31_000)), 1, accuracy: 1e-9)
        XCTAssertEqual(level(ActivityDay(day: d, maxHeartRate: 175, timesOver: 2)), 1, accuracy: 1e-9)
        // The hardest of them decides.
        var both = lift(3)
        both.steps = 20_000
        XCTAssertEqual(level(both), 1, accuracy: 1e-9)
    }

    func testTotalsAndRatesCountMaxHeartRateOnlyFromWhenItStarted() {
        let d = monday
        var plans = ActivityPlans()
        plans.since = d.adding(days: 7)
        let log = ActivityLog(days: (0..<14).map { (i: Int) -> ActivityDay in
            ActivityDay(day: d.adding(days: i), steps: 9_000, maxHeartRate: 160, timesOver: 1,
                        strength: i % 2 == 0 ? [StrengthSession(start: self.at(d.adding(days: i), 7), minutes: 40)] : [])
        })
        XCTAssertEqual(log.total(.steps, plans: plans, from: d, through: d.adding(days: 6)), 63_000)
        XCTAssertEqual(log.total(.strength, plans: plans, from: d, through: d.adding(days: 6)), 4)
        XCTAssertEqual(log.total(.maxHeartRate, plans: plans, from: d, through: d.adding(days: 6)), 0)
        XCTAssertEqual(log.total(.maxHeartRate, plans: plans, from: d, through: d.adding(days: 13)), 7)
        XCTAssertFalse(log.counts(.maxHeartRate, plans: plans, through: d.adding(days: 6)))
        XCTAssertTrue(log.counts(.maxHeartRate, plans: plans, through: d.adding(days: 7)))
        XCTAssertNil(log.weeklyRate(.maxHeartRate, plans: plans, from: d, through: d.adding(days: 6)))
        XCTAssertEqual(log.weeklyRate(.maxHeartRate, plans: plans, from: d, through: d.adding(days: 13)) ?? 0, 7, accuracy: 1e-9)
        XCTAssertEqual(log.weeklyRate(.steps, plans: plans, from: d, through: d.adding(days: 13)) ?? 0, 63_000, accuracy: 1e-9)
    }

    func testPaceToTheWeekAndMonth() {
        let plans = ActivityPlans()
        XCTAssertEqual(ActivityPace.periodTarget(.strength, plans: plans, days: 7), 3)
        XCTAssertEqual(ActivityPace.periodTarget(.strength, plans: plans, days: 31), 13)
        XCTAssertEqual(ActivityPace.periodTarget(.steps, plans: plans, days: 31), 60_000 * 31 / 7.0, accuracy: 1e-6)
        // By Wednesday of a week: 3 × 3/7 rounds to 1 session; 60,000 × 3/7 steps.
        XCTAssertEqual(ActivityPace.pace(.strength, plans: plans, days: 7, through: 2), 1)
        XCTAssertEqual(ActivityPace.pace(.steps, plans: plans, days: 7, through: 2), 60_000 * 3 / 7.0, accuracy: 1e-6)
        XCTAssertEqual(ActivityPace.pace(.maxHeartRate, plans: plans, days: 7, through: 6), 8)
        let week = ActivityPace.days(.week, today: Day(year: 2026, month: 12, day: 12))
        XCTAssertEqual(week.first, monday)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(ActivityPace.days(.month, today: Day(year: 2026, month: 2, day: 12)).count, 28)
    }

    func testPlansStepWithinTheirRangesAndOlderOnesDecode() throws {
        var plans = ActivityPlans()
        plans.stepSteps(up: true)
        XCTAssertEqual(plans.stepsPerWeek, 65_000)
        for _ in 0..<10 { plans.stepStrength(up: true) }
        XCTAssertEqual(plans.strengthPerWeek, 7)
        plans.stepHeartRate(up: false)
        XCTAssertEqual(plans.heartRate, 145)
        plans.stepActiveSteps(up: true)
        XCTAssertEqual(plans.activeSteps, 11_000)
        XCTAssertEqual(ActivityMetric.maxHeartRate.planText(ActivityPlans()), "Over 150 bpm, 8 times a week")
        XCTAssertEqual(ActivityMetric.steps.planText(ActivityPlans()), "60,000 a week, on average")
        XCTAssertEqual(ActivityMetric.steps.tag(265_714), "266k")
        XCTAssertEqual(ActivityMetric.strength.average(2.64), "2.6")

        plans.since = monday
        let data = try JSONEncoder().encode(plans)
        XCTAssertEqual(try JSONDecoder().decode(ActivityPlans.self, from: data), plans)
        let old = try JSONDecoder().decode(ActivityPlans.self, from: Data(#"{"strengthPerWeek":2}"#.utf8))
        XCTAssertEqual(old.strengthPerWeek, 2)
        XCTAssertEqual(old.stepsPerWeek, 60_000)
        XCTAssertNil(old.since)
        XCTAssertEqual(old.rowingUntil, ActivityPlans.rowingDefault)
    }

    func testShortRowingSprintsCountUnlessAReadingAlreadyDid() {
        let d = monday
        let sprint = { (h: Int, m: Int, seconds: Double) -> DateInterval in
            DateInterval(start: self.at(d, h, m), duration: seconds)
        }
        let workouts = [
            sprint(7, 0, 62),          // counts
            sprint(7, 4, 58),          // counts
            sprint(7, 10, 65),         // a reading over 150 during it already counted
            sprint(7, 20, 600),        // a 10-minute row isn't a sprint
            DateInterval(start: at(d.adding(days: 1), 6, 30), duration: 120),   // two minutes still counts
        ]
        let readings = [at(d, 7, 10, 30)]
        let out = HeartRateTimes.sprints(workouts, readings: readings, calendar: utc)
        XCTAssertEqual(out[d], 2)
        XCTAssertEqual(out[d.adding(days: 1)], 1)

        let days = ActivityDay.build(steps: [:], maxHeartRate: [d: 138], times: HeartRateTimes.count(readings, calendar: utc),
                                     sprints: out, sessions: [], calendar: utc)
        XCTAssertEqual(days[0].timesOver, 1)
        XCTAssertEqual(days[0].sprints, 2)
        XCTAssertEqual(days[1].sprints, 1)
    }

    func testSprintsCountUntilTheirDayAndThenStop() {
        let d = monday
        var plans = ActivityPlans(since: d)
        plans.rowingUntil = d.adding(days: 1)
        let log = ActivityLog(days: [
            ActivityDay(day: d, maxHeartRate: 138, sprints: 3),
            ActivityDay(day: d.adding(days: 1), maxHeartRate: 162, timesOver: 2, sprints: 1),
            ActivityDay(day: d.adding(days: 2), maxHeartRate: 136, sprints: 4),
        ])
        XCTAssertEqual(log.total(.maxHeartRate, plans: plans, from: d, through: d.adding(days: 6)), 6)
        XCTAssertTrue(ActivityDots.isActive(log.on(d)!, plans: plans))
        XCTAssertFalse(ActivityDots.isActive(log.on(d.adding(days: 2))!, plans: plans))
        // A sprint's heart rate isn't known: the middle-sized dot.
        XCTAssertEqual(ActivityDots.level(log.on(d)!, plans: plans) ?? 0, 0.55, accuracy: 1e-9)
        XCTAssertTrue(plans.countingSprints(today: d))
        XCTAssertFalse(plans.countingSprints(today: d.adding(days: 2)))
        plans.rowingUntil = ActivityPlans.rowingOff
        XCTAssertEqual(log.total(.maxHeartRate, plans: plans, from: d, through: d.adding(days: 6)), 2)
        // Plans saved before this start counting for the month.
        XCTAssertEqual(ActivityPlans().rowingUntil, Day(year: 2027, month: 1, day: 15))
    }

    func testDaysCodableRoundTrip() throws {
        let d = ActivityDay(day: monday, steps: 12_000, maxHeartRate: 163, timesOver: 4,
                            strength: [StrengthSession(start: at(monday, 18), minutes: 42, effort: 7)])
        let back = try JSONDecoder().decode([ActivityDay].self, from: JSONEncoder().encode([d]))
        XCTAssertEqual(back, [d])
        // A day kept before sprints were counted.
        let old = try JSONDecoder().decode(ActivityDay.self, from: Data(#"{"day":{"year":2026,"month":12,"day":7},"steps":900,"timesOver":1,"strength":[]}"#.utf8))
        XCTAssertEqual(old.sprints, 0)
        XCTAssertEqual(old.timesOver, 1)
    }

    func testOuraScoreMatchingTheActiveDays() throws {
        let plans = ActivityPlans(rowingUntil: ActivityPlans.rowingOff)
        // Ten days: active on the first four (12,000 steps), resting on the rest.
        let days = (0..<10).map { (i: Int) -> ActivityDay in
            ActivityDay(day: monday.adding(days: i), steps: i < 4 ? 12_000 : 4_000)
        }
        let log = ActivityLog(days: days)
        // Oura mostly agrees: the active days score 80+, but a rest day (day 5) scores 84 and
        // active day 3 only 76.
        let raw = [88, 91, 82, 76, 60, 84, 70, 65, 72, 58]
        var scores: [Day: Int] = [:]
        for (i, s) in raw.enumerated() { scores[monday.adding(days: i)] = s }
        scores[monday.adding(days: 40)] = 99   // out of range
        let m = try XCTUnwrap(OuraActivityMatch.find(scores: scores, log: log, plans: plans,
                                                     from: monday, through: monday.adding(days: 9)))
        // 4 active days; 77–82 all give 4 days (88, 91, 82, 84); the higher wins.
        XCTAssertEqual(m.score, 82)
        XCTAssertEqual(m.days, 4)
        XCTAssertEqual(m.active, 4)
        XCTAssertEqual(m.both, 3)
        XCTAssertEqual(m.scored, 10)
        XCTAssertNil(OuraActivityMatch.find(scores: [:], log: log, plans: plans, from: monday, through: monday))
        // Days Oura couldn't score are left out.
        let docs = [OuraDailyActivity(day: "2026-12-07", score: 81), OuraDailyActivity(day: "2026-12-08", score: nil)]
        XCTAssertEqual(OuraDailyActivity.scores(docs), [Day(year: 2026, month: 12, day: 7): 81])
    }
}
