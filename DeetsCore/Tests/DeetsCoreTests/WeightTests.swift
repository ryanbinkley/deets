import XCTest
@testable import DeetsCore

final class WeightTests: XCTestCase {
    private let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func at(_ day: Day, _ hour: Int, _ minute: Int = 0) -> Date {
        utc.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute))!
    }

    private let lb = WeightUnit.kgPerPound

    func testUnits() {
        XCTAssertEqual(WeightUnit.lb.number(178 * lb), "178.0")
        XCTAssertEqual(WeightUnit.lb.goal(178 * lb), "178")
        XCTAssertEqual(WeightUnit.kg.goal(80.5), "80.5")
        XCTAssertEqual(WeightUnit.kg.goal(80), "80")
        XCTAssertEqual(WeightUnit.lb.change(-1.7 * lb), "−1.7 lb")
        XCTAssertEqual(WeightUnit.lb.change(0.4 * lb), "+0.4 lb")
        XCTAssertEqual(WeightUnit.lb.change(0.01 * lb), "0.0 lb")
        XCTAssertEqual(WeightUnit.kg.amount(-2.26), "2.3 kg")
        XCTAssertEqual(WeightUnit.lb.value(WeightUnit.lb.kg(183.4)), 183.4, accuracy: 1e-9)
    }

    func testADayKeepsItsFirstWeightAndTheBodyFatTakenWithIt() {
        let d = Day(year: 2026, month: 12, day: 13)
        let log = WeightLog(
            weights: [WeightSample(date: at(d, 19), value: 84),
                      WeightSample(date: at(d, 6, 40), value: 83),
                      WeightSample(date: at(d.adding(days: -1), 7), value: 83.5)],
            bodyFat: [WeightSample(date: at(d, 6, 41), value: 21.8),
                      WeightSample(date: at(d, 19), value: 23),
                      WeightSample(date: at(d.adding(days: -2), 7), value: 22)],   // no weight that day
            calendar: utc)
        XCTAssertEqual(log.weighIns.count, 2)
        XCTAssertEqual(log.on(d)?.kg, 83)
        XCTAssertEqual(log.on(d)?.bodyFat, 21.8)
        XCTAssertNil(log.on(d.adding(days: -1))?.bodyFat)
        XCTAssertNil(log.on(d.adding(days: -2)))
        XCTAssertTrue(log.hasBodyFat)
    }

    private func sampleLog() -> WeightLog {
        // Mon Dec 7 to Sun Dec 13 2026, then two weigh-ins the week before.
        let monday = Day(year: 2026, month: 12, day: 7)
        var list = (0..<7).map { WeighIn(day: monday.adding(days: $0), kg: 84 - Double($0) * 0.1, bodyFat: 22 - Double($0) * 0.1) }
        list.append(WeighIn(day: monday.adding(days: -3), kg: 85, bodyFat: nil))
        list.append(WeighIn(day: monday.adding(days: -6), kg: 85.4, bodyFat: 23))
        return WeightLog(weighIns: list)
    }

    func testAveragesWeeksAndLatest() {
        let log = sampleLog()
        let monday = Day(year: 2026, month: 12, day: 7)
        let week = log.average(.weight, from: monday, through: monday.adding(days: 6))
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week.value!, 83.7, accuracy: 1e-9)
        XCTAssertEqual(log.average(.bodyFat, from: monday.adding(days: -7), through: monday.adding(days: -1)).count, 1)
        let weeks = log.weeks(from: monday.adding(days: -10), through: monday.adding(days: 6))
        XCTAssertEqual(weeks.map(\.start), [monday.adding(days: -7), monday])
        XCTAssertEqual(weeks[0].kg, 85.2, accuracy: 1e-9)
        XCTAssertEqual(weeks[0].bodyFat, 23)
        XCTAssertEqual(log.latest(onOrBefore: monday.adding(days: -1))?.day, monday.adding(days: -3))
        XCTAssertNil(log.latest(onOrBefore: monday.adding(days: -30)))
        XCTAssertEqual(log.between(monday, monday.adding(days: 2)).count, 3)
        XCTAssertEqual(log.recent(asOf: monday.adding(days: 6))!, 83.7, accuracy: 1e-9)
        // First week of the stretch (85.4, 85, 84) against the last (Dec 7 to 13).
        XCTAssertEqual(log.change(.weight, from: monday.adding(days: -6), through: monday.adding(days: 6))!,
                       83.7 - (85.4 + 85 + 84) / 3, accuracy: 1e-9)
    }

    func testThePlansLineAndWhichSideYoureOn() {
        let start = Day(year: 2026, month: 10, day: 1), end = Day(year: 2027, month: 6, day: 1)
        let plan = WeightPlan(goal: 178 * lb, kind: .byDate, start: start, startWeight: 187.3 * lb, end: end, bodyFat: 20)
        XCTAssertTrue(plan.losing)
        XCTAssertEqual(plan.pace(on: start), 187.3 * lb, accuracy: 1e-9)
        XCTAssertEqual(plan.pace(on: end), 178 * lb, accuracy: 1e-9)
        XCTAssertEqual(plan.pace(on: end.adding(days: 40)), 178 * lb, accuracy: 1e-9)
        XCTAssertEqual(plan.pace(on: start.adding(days: -5)), 187.3 * lb, accuracy: 1e-9)
        let today = Day(year: 2026, month: 12, day: 13)
        let half = plan.pace(on: today) / lb
        XCTAssertEqual(half, 187.3 - 9.3 * 73 / 243, accuracy: 1e-6)
        XCTAssertGreaterThan(plan.margin(182.8 * lb, on: today), 0)       // under the line: good
        XCTAssertLessThan(plan.margin(186 * lb, on: today), 0)
        XCTAssertTrue(plan.meetsBodyFat(20))
        XCTAssertFalse(plan.meetsBodyFat(20.1))

        let gaining = WeightPlan(goal: 70, kind: .byDate, start: start, startWeight: 65, end: end, bodyFat: nil)
        XCTAssertFalse(gaining.losing)
        XCTAssertGreaterThan(gaining.margin(68, on: today), 0)
        XCTAssertFalse(gaining.meetsBodyFat(10))

        let stay = WeightPlan(goal: 80, kind: .stay, start: start, startWeight: 79, end: end, bodyFat: nil)
        XCTAssertEqual(stay.pace(on: today), 80)
        XCTAssertEqual(stay.margin(79.5, on: today), 0.5, accuracy: 1e-9)
    }

    func testMostDaysCountsTheDaysAtOrUnderTheGoal() {
        let start = Day(year: 2026, month: 12, day: 1)
        // 179 lb, 180, 179, 178.5, 181 on five days, then nothing on the sixth.
        let lbs = [179.0, 180, 179, 178.5, 181]
        let log = WeightLog(weighIns: lbs.enumerated().map { i, v in WeighIn(day: start.adding(days: i), kg: v * lb, bodyFat: nil) })
        let plan = WeightPlan(goal: 179 * lb, kind: .mostDays, start: start, startWeight: 180 * lb,
                              end: start, bodyFat: nil)
        XCTAssertEqual(plan.daysShare, 0.75)
        XCTAssertTrue(plan.losing)
        XCTAssertEqual(plan.pace(on: start.adding(days: 3)), 179 * lb)
        let all = plan.daysAtOrUnder(log, from: start, through: start.adding(days: 5))
        XCTAssertEqual(all.met, 3)          // 179 counts: at or under
        XCTAssertEqual(all.counted, 5)
        XCTAssertEqual(plan.meetsShare(met: all.met, counted: all.counted), false)    // 60% < 75%
        let firstFour = plan.daysAtOrUnder(log, from: start, through: start.adding(days: 3))
        XCTAssertEqual(plan.meetsShare(met: firstFour.met, counted: firstFour.counted), true)   // 3 of 4
        XCTAssertNil(plan.meetsShare(met: 0, counted: 0))
        var sixty = plan
        sixty.share = 0.6
        XCTAssertEqual(sixty.meetsShare(met: 3, counted: 5), true)
    }

    func testWhatsLeft() {
        let today = Day(year: 2026, month: 12, day: 13)
        let plan = WeightPlan(goal: 178 * lb, kind: .byDate, start: today, startWeight: 183.7 * lb,
                              end: Day(year: 2027, month: 6, day: 1), bodyFat: nil)
        let left = plan.toGo(from: 183.7 * lb, today: today)
        XCTAssertEqual(left.kg / lb, 5.7, accuracy: 1e-9)
        XCTAssertEqual(left.weeks, 24)
        XCTAssertEqual(left.perWeek / lb, 5.7 / (170.0 / 7), accuracy: 1e-9)
        XCTAssertFalse(WeightPlan.isFast(perWeek: left.perWeek, weight: 183.7 * lb))
        XCTAssertTrue(WeightPlan.isFast(perWeek: 2.1 * lb, weight: 183.7 * lb))
    }

    func testSuggestedPlan() {
        let log = sampleLog()
        let today = Day(year: 2026, month: 12, day: 13)
        let plan = WeightPlan.suggested(log: log, unit: .lb, today: today)!
        XCTAssertEqual(plan.kind, .byDate)
        XCTAssertEqual(plan.end, Day(year: 2027, month: 6, day: 1))
        XCTAssertEqual(WeightUnit.lb.goal(plan.goal), "179")          // 83.7 kg is 184.5 lb
        XCTAssertEqual(plan.startWeight, 83.7, accuracy: 1e-9)
        XCTAssertEqual(plan.bodyFat!, 19.5, accuracy: 1e-9)           // a 21.9% average less 2, down to a half
        XCTAssertNil(WeightPlan.suggested(log: WeightLog(weighIns: []), unit: .lb, today: today))
        XCTAssertEqual(WeightPlan.suggested(log: log, unit: .kg, today: today)!.goal, 81)
    }

    func testDotsGrowAcrossTheUsualRange() {
        XCTAssertEqual(WeightDots.size(170 * lb, low: 170 * lb, high: 180 * lb)!, 0, accuracy: 1e-9)
        XCTAssertEqual(WeightDots.size(175 * lb, low: 170 * lb, high: 180 * lb)!, 0.5, accuracy: 1e-9)
        XCTAssertEqual(WeightDots.size(180 * lb, low: 170 * lb, high: 180 * lb)!, 1, accuracy: 1e-9)
        XCTAssertEqual(WeightDots.size(186 * lb, low: 170 * lb, high: 180 * lb), 1)
        // Under the range: just a point.
        XCTAssertNil(WeightDots.size(169.8 * lb, low: 170 * lb, high: 180 * lb))
    }

    func testTheUsualRangeIsRoundAndAtLeastTenPoundsAcross() {
        // Floating between about 171 and 179 lb, with an odd day either side.
        let usual = (0..<100).map { (171 + Double($0 % 9)) * lb } + [166 * lb, 184 * lb]
        let r = WeightDots.usualRange(usual, unit: .lb)!
        XCTAssertEqual(WeightUnit.lb.value(r.low), 170, accuracy: 1e-6)
        XCTAssertEqual(WeightUnit.lb.value(r.high), 180, accuracy: 1e-6)
        // Very steady: still 10 lb across.
        let steady = WeightDots.usualRange([176 * lb, 176.4 * lb, 175.8 * lb], unit: .lb)!
        XCTAssertEqual(WeightUnit.lb.value(steady.low), 175, accuracy: 1e-6)
        XCTAssertEqual(WeightUnit.lb.value(steady.high), 185, accuracy: 1e-6)
        // Kilograms round to 2.5 and span at least 5.
        let kg = WeightDots.usualRange([80.2, 81, 81.9], unit: .kg)!
        XCTAssertEqual(kg.low, 80, accuracy: 1e-6)
        XCTAssertEqual(kg.high, 85, accuracy: 1e-6)
        XCTAssertNil(WeightDots.usualRange([], unit: .lb))
    }

    func testTrendIsTheBestStraightLine() {
        let start = Day(year: 2026, month: 11, day: 1)
        // A pound down every other day, and body fat a tenth down with it.
        let log = WeightLog(weighIns: (0..<7).map { i in
            WeighIn(day: start.adding(days: i * 2), kg: (180 - Double(i)) * lb, bodyFat: 22 - Double(i) * 0.1)
        })
        let t = log.trend(.weight, from: start, through: start.adding(days: 30))!
        XCTAssertEqual(t.start, start)
        XCTAssertEqual(t.end, start.adding(days: 12))
        XCTAssertEqual(WeightUnit.lb.value(t.perDay), -0.5, accuracy: 1e-9)
        XCTAssertEqual(WeightUnit.lb.value(t.perWeek), -3.5, accuracy: 1e-9)
        XCTAssertEqual(WeightUnit.lb.value(t.startValue), 180, accuracy: 1e-9)
        XCTAssertEqual(WeightUnit.lb.value(t.endValue), 174, accuracy: 1e-9)
        let fat = log.trend(.bodyFat, from: start, through: start.adding(days: 30))!
        XCTAssertEqual(fat.perDay, -0.05, accuracy: 1e-9)

        // Up and down evenly around 80 kg: flat.
        let swings = [0.6, -0.6, -0.6, -0.6, -0.6, 0.6]
        let flat = WeightLog(weighIns: swings.enumerated().map { i, d in
            WeighIn(day: start.adding(days: i), kg: 80 + d, bodyFat: nil)
        })
        XCTAssertEqual(flat.trend(.weight, from: start, through: start.adding(days: 6))!.perDay, 0, accuracy: 1e-12)
        XCTAssertNil(flat.trend(.bodyFat, from: start, through: start.adding(days: 6)))

        // One day isn't a trend.
        let one = WeightLog(weighIns: [WeighIn(day: start, kg: 80, bodyFat: 20)])
        XCTAssertNil(one.trend(.weight, from: start, through: start.adding(days: 6)))
    }

    func testScaleTicksStayRoundAndClearOfTheGoal() {
        let s = WeightScale(values: [183.1, 187.9, 186], goal: 178, minSpan: 8)
        XCTAssertLessThanOrEqual(s.low, 178)
        XCTAssertGreaterThanOrEqual(s.high, 187.9)
        XCTAssertLessThanOrEqual(s.ticks.count, 3)
        XCTAssertFalse(s.ticks.isEmpty)
        for t in s.ticks {
            XCTAssertEqual(t, t.rounded())
            XCTAssertGreaterThan(abs(t - 178), (s.high - s.low) * 0.1)
        }
        XCTAssertEqual(s.fraction(s.low), 0)
        XCTAssertEqual(s.fraction(s.high), 1)
        let flat = WeightScale(values: [21.8, 22.1], goal: nil, minSpan: 4)
        XCTAssertGreaterThanOrEqual(flat.high - flat.low, 4)
    }

    func testRanges() {
        let today = Day(year: 2026, month: 12, day: 13)
        let log = WeightLog(weighIns: [WeighIn(day: Day(year: 2024, month: 3, day: 6), kg: 88, bodyFat: nil)])
        let plan = WeightPlan(goal: 80, kind: .byDate, start: Day(year: 2026, month: 10, day: 1), startWeight: 85,
                              end: Day(year: 2027, month: 6, day: 1), bodyFat: nil)
        XCTAssertEqual(WeightRange.plan.days(log: log, plan: plan, today: today).from, Day(year: 2026, month: 8, day: 31))
        XCTAssertEqual(WeightRange.plan.days(log: log, plan: plan, today: today).through, plan.end)
        XCTAssertEqual(WeightRange.all.days(log: log, plan: nil, today: today).from, Day(year: 2024, month: 3, day: 4))
        XCTAssertEqual(WeightRange.year.days(log: log, plan: nil, today: today).through, today)
        XCTAssertEqual(WeightRange.year.days(log: log, plan: nil, today: today).from.weekday, 2)
        // Only the plan's stretch runs on past today.
        XCTAssertEqual(WeightRange.year.days(log: log, plan: plan, today: today).through, today)
        XCTAssertEqual(WeightRange.week.days(log: log, plan: plan, today: today).from, Day(year: 2026, month: 12, day: 7))
        XCTAssertEqual(WeightRange.month.days(log: log, plan: plan, today: today).from, Day(year: 2026, month: 11, day: 14))
        XCTAssertEqual(WeightRange.month.days(log: log, plan: plan, today: today).through, today)
        XCTAssertTrue(WeightRange.week.isDaily)
        XCTAssertFalse(WeightRange.year.isDaily)
    }

    func testCodable() throws {
        let plan = WeightPlan(goal: 80.7, kind: .stay, start: Day(year: 2026, month: 12, day: 13), startWeight: 83,
                              end: Day(year: 2027, month: 6, day: 1), bodyFat: 20)
        XCTAssertEqual(try JSONDecoder().decode(WeightPlan.self, from: JSONEncoder().encode(plan)), plan)
        let most = WeightPlan(goal: 81, kind: .mostDays, start: Day(year: 2026, month: 12, day: 13), startWeight: 83,
                              end: Day(year: 2027, month: 6, day: 1), bodyFat: nil, share: 0.8)
        XCTAssertEqual(try JSONDecoder().decode(WeightPlan.self, from: JSONEncoder().encode(most)), most)
        // A plan saved before shares existed still reads, at 75%.
        let old = #"{"goal":81,"kind":"stay","start":{"year":2026,"month":12,"day":13},"startWeight":83,"end":{"year":2027,"month":6,"day":1}}"#
        let read = try JSONDecoder().decode(WeightPlan.self, from: Data(old.utf8))
        XCTAssertNil(read.share)
        XCTAssertEqual(read.daysShare, 0.75)
        let w = [WeighIn(day: Day(year: 2026, month: 12, day: 13), kg: 82.9, bodyFat: nil)]
        XCTAssertEqual(try JSONDecoder().decode([WeighIn].self, from: JSONEncoder().encode(w)), w)
    }
}
