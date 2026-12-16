import XCTest
@testable import DeetsCore

final class SleepTests: XCTestCase {
    private let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    /// Tuesday, March 3, 2026.
    private let tue = Day(year: 2026, month: 3, day: 3)

    /// `days` after Tuesday at `hour`:`minute` (UTC).
    private func t(_ days: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let d = tue.adding(days: days)
        return utc.date(from: DateComponents(year: d.year, month: d.month, day: d.day, hour: hour, minute: minute))!
    }

    private func s(_ stage: SleepStage, _ a: (Int, Int, Int), _ b: (Int, Int, Int), _ source: String = "Oura") -> SleepSample {
        SleepSample(start: t(a.0, a.1, a.2), end: t(b.0, b.1, b.2), stage: stage, source: source)
    }

    /// Tuesday night as Oura writes it to Apple Health: in bed 11 pm to 7 am, with stages.
    private var ouraTuesday: [SleepSample] {
        [
            s(.inBed, (0, 23, 0), (1, 7, 0)),
            s(.awake, (0, 23, 0), (0, 23, 12)),
            s(.light, (0, 23, 12), (1, 0, 30)),
            s(.deep, (1, 0, 30), (1, 1, 30)),
            s(.light, (1, 1, 30), (1, 2, 0)),
            s(.awake, (1, 2, 0), (1, 2, 10)),
            s(.rem, (1, 2, 10), (1, 3, 0)),
            s(.light, (1, 3, 0), (1, 6, 50)),
            s(.awake, (1, 6, 50), (1, 7, 0)),
        ]
    }

    func testANightWithStages() throws {
        let nights = SleepNight.nights(from: ouraTuesday, calendar: utc)
        XCTAssertEqual(nights.count, 1)
        let n = try XCTUnwrap(nights.first)
        XCTAssertEqual(n.night, tue)
        XCTAssertEqual(SleepFormat.nightName(n.night), "Tuesday night")
        XCTAssertEqual(n.bedtime, t(0, 23))
        XCTAssertEqual(n.wake, t(1, 7))
        XCTAssertEqual(n.inBed, 480, accuracy: 0.001)
        XCTAssertEqual(n.asleep, 448, accuracy: 0.001)
        XCTAssertEqual(n.deep ?? 0, 60, accuracy: 0.001)
        XCTAssertEqual(n.rem ?? 0, 50, accuracy: 0.001)
        XCTAssertEqual(n.light ?? 0, 338, accuracy: 0.001)
        XCTAssertEqual(n.awake, 32, accuracy: 0.001)       // 12 before sleep, 10 at 2 am, 10 before getting up
        XCTAssertEqual(n.wakeups, 1)
        XCTAssertEqual(n.latency ?? 0, 12, accuracy: 0.001)
        XCTAssertEqual(n.efficiency, 448.0 / 480, accuracy: 0.0001)
        XCTAssertEqual(n.segments.map(\.stage), [.awake, .light, .deep, .light, .awake, .rem, .light, .awake])
        XCTAssertFalse(n.fromOura)                           // Oura via Apple Health, not the Oura account
    }

    func testOneSourceANightAndNapsDontCount() throws {
        var samples = ouraTuesday
        samples.append(s(.asleep, (0, 23, 30), (1, 6, 30), "Watch"))          // the same night, less of it
        samples.append(s(.inBed, (0, 22, 45), (1, 7, 5), "iPhone"))           // bedtime only: not sleep
        samples.append(s(.asleep, (1, 14, 0), (1, 14, 40), "Watch"))          // a Wednesday nap
        samples.append(s(.asleep, (2, 1, 0), (2, 8, 0), "Watch"))             // to bed at 1 am: still Wednesday night
        let nights = SleepNight.nights(from: samples, calendar: utc)
        XCTAssertEqual(nights.map(\.night), [tue, tue.adding(days: 1)])
        XCTAssertEqual(nights[0].source, "Oura")
        XCTAssertEqual(nights[0].asleep, 448, accuracy: 0.001)
        XCTAssertEqual(nights[1].source, "Watch")
        XCTAssertEqual(nights[1].asleep, 420, accuracy: 0.001)
        XCTAssertEqual(nights[1].bedtime, t(2, 1))
        XCTAssertFalse(nights[1].hasStages)
        XCTAssertNil(nights[1].deep)
        XCTAssertNil(nights[1].latency)
        XCTAssertEqual(nights[1].wakeups, 0)
        XCTAssertEqual(nights[1].awake, 0, accuracy: 0.001)
    }

    func testSleepWithoutStagesCountsTheGapsAsAwake() throws {
        let n = try XCTUnwrap(SleepNight.nights(from: [
            s(.inBed, (0, 23, 0), (1, 7, 0), "App"),
            s(.asleep, (0, 23, 20), (1, 2, 0), "App"),
            s(.asleep, (1, 2, 15), (1, 7, 0), "App"),
        ], calendar: utc).first)
        XCTAssertEqual(n.asleep, 445, accuracy: 0.001)
        XCTAssertEqual(n.awake, 15, accuracy: 0.001)
        XCTAssertEqual(n.wakeups, 1)
        XCTAssertEqual(n.latency ?? 0, 20, accuracy: 0.001)
        XCTAssertFalse(n.hasStages)
    }

    func testOuraAccountWinsAndHealthFillsIn() throws {
        let sleepJSON = """
        {"data": [
          {"id": "a", "day": "2026-03-04", "type": "long_sleep",
           "bedtime_start": "2026-03-03T23:05:00.000+00:00", "bedtime_end": "2026-03-04T06:55:00.000+00:00",
           "total_sleep_duration": 25200, "awake_time": 2400, "deep_sleep_duration": 4800,
           "light_sleep_duration": 15600, "rem_sleep_duration": 4800, "time_in_bed": 28200, "latency": 600,
           "lowest_heart_rate": null, "average_hrv": 48, "efficiency": 89, "sleep_phase_5_min": "4422211133422"},
          {"id": "b", "day": "2026-03-04", "type": "late_nap",
           "bedtime_start": "2026-03-04T13:00:00+00:00", "bedtime_end": "2026-03-04T13:30:00+00:00",
           "total_sleep_duration": 1500}
        ], "next_token": "abc"}
        """
        let dailyJSON = """
        {"data": [
          {"id": "x", "day": "2026-03-04", "score": 84, "timestamp": "2026-03-04T00:00:00+00:00",
           "contributors": {"deep_sleep": 90, "efficiency": 85, "latency": 80, "rem_sleep": 88,
                            "restfulness": 79, "timing": 70, "total_sleep": 82}},
          {"id": "y", "day": "2026-03-05", "score": 70, "contributors": {"restfulness": 60}},
          {"id": "z", "day": "2026-03-10", "score": 88, "contributors": {"restfulness": 90}}
        ], "next_token": null}
        """
        let sleep = try JSONDecoder().decode(OuraPage<OuraSleep>.self, from: Data(sleepJSON.utf8))
        let daily = try JSONDecoder().decode(OuraPage<OuraDailySleep>.self, from: Data(dailyJSON.utf8))
        XCTAssertEqual(sleep.nextToken, "abc")
        XCTAssertNil(daily.nextToken)

        let oura = OuraNight.nights(sleep: sleep.data, daily: daily.data, calendar: utc)
        // Tuesday from the main sleep; the Wednesday nap doesn't make a night; Wednesday's and
        // Monday the 9th's scores come without a sleep period.
        XCTAssertEqual(oura.map(\.night), [tue, tue.adding(days: 1), Day(year: 2026, month: 3, day: 9)])

        var health = SleepNight.nights(from: ouraTuesday + [s(.asleep, (2, 1, 0), (2, 8, 0), "Watch")], calendar: utc)
        health[0].lowestHeartRate = 51
        let all = SleepNights(health: health, oura: oura)
        XCTAssertEqual(all.days, [tue, tue.adding(days: 1)])    // the 9th has a score but no sleep anywhere
        XCTAssertTrue(all.hasOura)

        let n = try XCTUnwrap(all[tue])
        XCTAssertEqual(n.source, "Oura")
        XCTAssertTrue(n.fromOura)
        XCTAssertEqual(n.bedtime, t(0, 23, 5))
        XCTAssertEqual(n.asleep, 420, accuracy: 0.001)
        XCTAssertEqual(n.awake, 40, accuracy: 0.001)
        XCTAssertEqual(n.deep ?? 0, 80, accuracy: 0.001)
        XCTAssertEqual(n.latency ?? 0, 10, accuracy: 0.001)
        XCTAssertEqual(n.lowestHeartRate, 51)                   // Oura had none; Apple Health's stays
        XCTAssertEqual(n.hrv, 48)
        XCTAssertEqual(n.score, 84)
        XCTAssertEqual(n.restfulness, 79)
        XCTAssertEqual(n.segments.map(\.stage), [.awake, .light, .deep, .rem, .awake, .light])
        XCTAssertEqual(n.segments[1].start, t(0, 23, 15))
        XCTAssertEqual(n.wakeups, 1)
        XCTAssertEqual(n.ouraEfficiency, 89)
        XCTAssertEqual(SleepMetric.efficiency.value(n), 89)
        XCTAssertEqual(SleepMetric.deepRem.value(n), 160)

        let wed = try XCTUnwrap(all[tue.adding(days: 1)])
        XCTAssertEqual(wed.source, "Watch")
        XCTAssertEqual(wed.score, 70)
        XCTAssertEqual(wed.restfulness, 60)
        XCTAssertTrue(wed.fromOura)
        XCTAssertEqual(wed.asleep, 420, accuracy: 0.001)
    }

    func testOuraDates() {
        XCTAssertEqual(OuraAPI.date("2026-03-03T23:05:00.000+00:00"), t(0, 23, 5))
        XCTAssertEqual(OuraAPI.date("2026-03-03T23:05:00+01:00"), t(0, 22, 5))
        XCTAssertEqual(OuraAPI.date("2026-03-03T23:05:00.123456Z"), t(0, 23, 5))
        XCTAssertNil(OuraAPI.date("yesterday"))
        // The same as a date formatter, across years, offsets and leap days.
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        for text in ["2021-01-01T00:00:00Z", "2024-02-29T23:59:59+05:30", "2026-12-08T23:11:30-08:00",
                     "2023-03-12T02:30:00-07:00", "1999-12-31T23:59:59+14:00", "2026-07-04T12:00:00+00:00"] {
            XCTAssertEqual(OuraAPI.date(text), f.date(from: text), text)
        }
        XCTAssertEqual(OuraAPI.date("2026-12-08T23:11:30.5-0800"), f.date(from: "2026-12-08T23:11:30-08:00"))
        XCTAssertNil(OuraAPI.date("2026-12-08T23:11:30"))          // no zone
        XCTAssertNil(OuraAPI.date("2026-13-08T23:11:30Z"))         // no 13th month
        XCTAssertNil(OuraAPI.date("2026-12-08T23:11:30+01:00x"))
    }

    func testLowestHeartRateFromHourlyLows() {
        var hours: [(start: Date, bpm: Double)] = []
        for h in 0..<10 {
            let start = t(0, 22).addingTimeInterval(Double(h) * 3600)      // 10 pm … 7 am
            hours.append((start, h == 0 ? 40 : h == 9 ? 41 : h == 5 ? 50 : 55))
        }
        let lows = HeartRateLows(hourly: hours)
        XCTAssertEqual(lows.lowest(from: t(0, 23, 30), to: t(1, 6, 40)), 50)   // 10 pm and 7 am are outside
        XCTAssertEqual(lows.lowest(from: t(0, 22, 30), to: t(0, 23, 30)), 40)
        XCTAssertNil(lows.lowest(from: t(2, 0), to: t(2, 6)))
    }

    /// A night a day from `first`: deep sleep from `deep` (nil skips the night), REM 60, asleep 420
    /// of 480 minutes in bed.
    private func nights(_ deep: [Double?], from first: Day, lowest: (Int) -> Double? = { _ in nil }) -> SleepNights {
        var out: [SleepNight] = []
        for (i, v) in deep.enumerated() {
            guard let v else { continue }
            let night = first.adding(days: i)
            let bed = utc.date(from: DateComponents(year: night.year, month: night.month, day: night.day, hour: 23))!
            out.append(SleepNight(night: night, bedtime: bed, wake: bed.addingTimeInterval(8 * 3600), asleep: 420,
                                  awake: 60, deep: v, light: 420 - v - 60, rem: 60, lowestHeartRate: lowest(i), source: "Test"))
        }
        return SleepNights(health: out)
    }

    func testTheFourNumbersOfANight() throws {
        let bed = t(0, 23)
        var n = SleepNight(night: tue, bedtime: bed, wake: bed.addingTimeInterval(8 * 3600), asleep: 420, awake: 60,
                           deep: 80, light: 270, rem: 70, lowestHeartRate: 52, score: 81, source: "Oura")
        XCTAssertEqual(SleepMetric.score.value(n), 81)
        XCTAssertEqual(SleepMetric.lowestHeartRate.value(n), 52)
        XCTAssertEqual(SleepMetric.deepRem.value(n), 150)
        XCTAssertEqual(try XCTUnwrap(SleepMetric.efficiency.value(n)), 87.5, accuracy: 0.001)   // 420 of 480
        n.ouraEfficiency = 89                                                                   // Oura's own wins
        XCTAssertEqual(SleepMetric.efficiency.value(n), 89)

        let plain = SleepNight(night: tue, bedtime: bed, wake: bed.addingTimeInterval(7 * 3600), asleep: 400, awake: 20, source: "Watch")
        XCTAssertNil(SleepMetric.deepRem.value(plain))      // no stages, no deep + REM
        XCTAssertNil(SleepMetric.score.value(plain))
    }

    func testPlanWordsAndSteps() throws {
        XCTAssertEqual(SleepFormat.duration(45), "45 min")
        XCTAssertEqual(SleepFormat.duration(78), "1h 18m")
        XCTAssertEqual(SleepFormat.duration(425), "7h 05m")
        XCTAssertEqual(SleepMetric.score.targetText(75), "75 or higher")
        XCTAssertEqual(SleepMetric.lowestHeartRate.targetText(54), "54 bpm or lower")
        XCTAssertEqual(SleepMetric.deepRem.targetText(165), "2h 45m or more")
        XCTAssertEqual(SleepMetric.efficiency.targetText(88), "88% or higher")
        XCTAssertEqual(SleepMetric.lowestHeartRate.format(53.4), "53 bpm")
        XCTAssertEqual(SleepMetric.deepRem.lineLabel(165), "2h45")
        XCTAssertEqual(SleepMetric.lowestHeartRate.lineLabel(54), "54")
        XCTAssertEqual(SleepMetric.efficiency.lineLabel(88), "88%")

        var p = SleepPlan(metric: .deepRem, target: 167)
        p.stepTarget(up: true)
        XCTAssertEqual(p.target, 170)
        p.stepTarget(up: false)
        p.stepTarget(up: false)
        XCTAssertEqual(p.target, 160)
        XCTAssertEqual(p.text, "a weekly average of 2h 40m or more")
        XCTAssertEqual(SleepPlan(metric: .lowestHeartRate, target: 54).text, "a weekly average of 54 bpm or lower")

        var hr = SleepPlan(metric: .lowestHeartRate, target: 31)
        hr.stepTarget(up: false)
        hr.stepTarget(up: false)
        XCTAssertEqual(hr.target, 30)                       // the bottom of its range

        let plans = SleepPlans(plans: [p])
        XCTAssertEqual(plans.plans.map(\.metric), SleepMetric.allCases)
        XCTAssertEqual(plans[.score].target, 75)
        let back = try JSONDecoder().decode(SleepPlans.self, from: JSONEncoder().encode(plans))
        XCTAssertEqual(back, plans)
        XCTAssertEqual(back[.deepRem].target, 160)

        // Plans saved with a share of nights keep their numbers.
        let old = #"{"plans":[{"metric":"score","target":78,"share":75},{"metric":"lowestHeartRate","target":52,"share":80}]}"#
        let kept = try JSONDecoder().decode(SleepPlans.self, from: Data(old.utf8))
        XCTAssertEqual(kept[.score].target, 78)
        XCTAssertEqual(kept[.lowestHeartRate].target, 52)
    }

    func testAWeekIsOnPlanWhenItsAverageReachesTheNumber() {
        let monday = Day(year: 2026, month: 3, day: 2)
        // Deep + REM 140 120 150 130 145 155 110: an average of 135.7.
        let all = nights([80, 60, 90, 70, 85, 95, 50] + [90, 85, 95, 80, 85, 90, 75], from: monday)
        let plan = SleepPlan(metric: .deepRem, target: 140)
        let week = all.stretch(plan, from: monday, through: monday.adding(days: 6))
        XCTAssertEqual(week.met, 4)                         // nights at the number
        XCTAssertEqual(week.counted, 7)
        XCTAssertEqual(week.average ?? 0, 950.0 / 7, accuracy: 0.001)
        XCTAssertEqual(week.isOnPlan, false)                // four nights of seven, but the average is short
        XCTAssertEqual(all.stretch(SleepPlan(metric: .deepRem, target: 135), from: monday, through: monday.adding(days: 6)).isOnPlan, true)
        // Judged as shown: 135.7 reads "2h 16m", so it reaches a 2h 16m plan but not 2h 17m.
        XCTAssertEqual(SleepMetric.deepRem.format(950.0 / 7), "2h 16m")
        XCTAssertEqual(all.stretch(SleepPlan(metric: .deepRem, target: 136), from: monday, through: monday.adding(days: 6)).isOnPlan, true)
        XCTAssertEqual(all.stretch(SleepPlan(metric: .deepRem, target: 137), from: monday, through: monday.adding(days: 6)).isOnPlan, false)
        XCTAssertTrue(SleepMetric.lowestHeartRate.meets(55.4, 55))
        XCTAssertFalse(SleepMetric.lowestHeartRate.meets(55.6, 55))

        // One night against the number.
        XCTAssertEqual(all.stretch(plan, from: monday, through: monday).isOnPlan, true)
        XCTAssertEqual(all.stretch(plan, from: monday.adding(days: 1), through: monday.adding(days: 1)).isOnPlan, false)

        // Weeks on plan: the second week averages 145.7.
        let w = all.weeks(plan, mondays: [monday, monday.adding(days: 7), monday.adding(days: 14)])
        XCTAssertEqual(w, SleepWeeks(met: 1, counted: 2))   // the third has no nights: not counted
        XCTAssertEqual(w.percent, 50)
        XCTAssertNil(SleepWeeks(met: 0, counted: 0).percent)

        // A night without a number is a gap, not a miss: 140 150 130 145 155 140 average 143.3.
        let gappy = nights([80, nil, 90, 70, 85, 95, 80], from: monday)
        let g = gappy.stretch(plan, from: monday, through: monday.adding(days: 6))
        XCTAssertEqual(g.counted, 6)
        XCTAssertEqual(g.isOnPlan, true)

        // No score without Oura: nothing to judge.
        let score = all.stretch(SleepPlan(metric: .score, target: 75), from: monday, through: monday.adding(days: 6))
        XCTAssertNil(score.isOnPlan)
        XCTAssertEqual(all.weeks(SleepPlan(metric: .score, target: 75), mondays: [monday]), SleepWeeks(met: 0, counted: 0))

        // Lower is better for heart rate: 52 53 54 55 56 57 58 averages 55.
        let hearts = nights(Array(repeating: 80, count: 7), from: monday, lowest: { 52 + Double($0) })
        XCTAssertEqual(hearts.stretch(SleepPlan(metric: .lowestHeartRate, target: 55), from: monday, through: monday.adding(days: 6)).isOnPlan, true)
        XCTAssertEqual(hearts.stretch(SleepPlan(metric: .lowestHeartRate, target: 54), from: monday, through: monday.adding(days: 6)).isOnPlan, false)
    }

    func testSuggestionsFromTheLast12Weeks() throws {
        let monday = Day(year: 2026, month: 3, day: 2)
        let today = monday.adding(days: 84)                 // the Monday after 12 full weeks
        // Week k (0–11): deep + REM 120 + 10k every night, lowest heart rate 40 + k; efficiency 87.5.
        let all = nights((0..<84).map { 60 + 10 * Double($0 / 7) }, from: monday, lowest: { 40 + Double($0 / 7) })

        // Reached in 9 of 12 weeks: the low quartile of the weekly averages (140), and for heart
        // rate the high one (48).
        XCTAssertEqual(SleepPlans.suggestedTarget(.deepRem, nights: all, today: today), 140)
        XCTAssertEqual(SleepPlans.suggestedTarget(.lowestHeartRate, nights: all, today: today), 48)
        XCTAssertEqual(SleepPlans.suggestedTarget(.efficiency, nights: all, today: today), 87)
        XCTAssertNil(SleepPlans.suggestedTarget(.score, nights: all, today: today))

        let plans = SleepPlans.suggested(nights: all, today: today)
        XCTAssertEqual(plans[.deepRem].target, 140)
        XCTAssertEqual(plans[.lowestHeartRate].target, 48)
        XCTAssertEqual(plans[.score].target, 75)            // no Oura numbers: the default

        XCTAssertEqual(SleepPlans.lastWeeks(plans[.deepRem], nights: all, today: today), SleepWeeks(met: 10, counted: 12))
        XCTAssertEqual(SleepPlans.lastWeeks(plans[.lowestHeartRate], nights: all, today: today), SleepWeeks(met: 9, counted: 12))
        // A day later the same 12 weeks count: the new week isn't over.
        XCTAssertEqual(SleepPlans.lastWeeks(plans[.deepRem], nights: all, today: today.adding(days: 1)), SleepWeeks(met: 10, counted: 12))

        let empty = SleepPlans.suggested(nights: SleepNights(health: []), today: today)
        XCTAssertEqual(empty, SleepPlans(plans: []))

        // The finished weeks that start in March 2026: Mondays the 2nd to the 30th, once that last
        // week is over.
        let march = Day(year: 2026, month: 3, day: 1)
        let end = Day(year: 2026, month: 3, day: 31)
        XCTAssertEqual(SleepPeriods.finishedWeeks(startingFrom: march, through: end, today: Day(year: 2026, month: 4, day: 6)).count, 5)
        XCTAssertEqual(SleepPeriods.finishedWeeks(startingFrom: march, through: end, today: Day(year: 2026, month: 4, day: 5)).count, 4)
        XCTAssertEqual(SleepPeriods.finishedWeeks(startingFrom: Day(year: 2026, month: 3, day: 4), through: end,
                                                  today: Day(year: 2026, month: 5, day: 1)).first, Day(year: 2026, month: 3, day: 9))
    }

    func testWeeksAndMonthsTheChartsShow() {
        // 2026 starts on a Thursday: its first week starts Monday, Dec 29, 2025.
        XCTAssertEqual(SleepPeriods.firstWeek(of: 2026), Day(year: 2025, month: 12, day: 29))
        XCTAssertEqual(SleepPeriods.weekSlots(in: 2026), 53)
        XCTAssertEqual(SleepPeriods.weekSlots(in: 2023), 53)
        XCTAssertEqual(SleepPeriods.weekSlots(in: 2012), 54)   // Sunday Jan 1 to Monday Dec 31

        // On Friday, Dec 11, the week of Dec 7 isn't over; on Monday the 14th it is.
        let weeks = SleepPeriods.finishedWeeks(in: 2026, today: Day(year: 2026, month: 12, day: 11))
        XCTAssertEqual(weeks.count, 49)
        XCTAssertEqual(weeks.last, Day(year: 2026, month: 11, day: 30))
        XCTAssertEqual(SleepPeriods.finishedWeeks(in: 2026, today: Day(year: 2026, month: 12, day: 14)).last,
                       Day(year: 2026, month: 12, day: 7))
        XCTAssertEqual(SleepPeriods.finishedWeeks(in: 2025, today: Day(year: 2026, month: 12, day: 11)).count, 53)

        let months = SleepPeriods.finishedMonths(from: Day(year: 2023, month: 3, day: 14), today: Day(year: 2026, month: 12, day: 11))
        XCTAssertEqual(months.first, Day(year: 2023, month: 3, day: 1))
        XCTAssertEqual(months.last, Day(year: 2026, month: 11, day: 1))
        XCTAssertEqual(months.count, 45)
        XCTAssertEqual(SleepPeriods.finishedMonths(from: Day(year: 2026, month: 11, day: 5), today: Day(year: 2026, month: 12, day: 1)),
                       [Day(year: 2026, month: 11, day: 1)])
        XCTAssertEqual(SleepPeriods.monthEnd(Day(year: 2024, month: 2, day: 1)), Day(year: 2024, month: 2, day: 29))
    }

    func testDotSizesAndBarScale() {
        XCTAssertEqual(SleepScoreDots.size(62, plan: 75), 0)
        XCTAssertEqual(SleepScoreDots.size(75, plan: 75), 0.5)
        XCTAssertEqual(SleepScoreDots.size(88, plan: 75), 1)
        XCTAssertEqual(SleepScoreDots.size(97, plan: 75), 1)
        XCTAssertEqual(SleepScoreDots.size(40, plan: 75), 0)

        // A steady stretch still gets a 10-beat span, centred on it.
        let hr = SleepBarScale(metric: .lowestHeartRate, values: [53, 55], plan: 54)
        XCTAssertEqual(hr.low, 47.2, accuracy: 0.001)
        XCTAssertEqual(hr.high, 59.6, accuracy: 0.001)
        XCTAssertEqual(hr.fraction(54), 6.8 / 12.4, accuracy: 0.001)
        XCTAssertEqual(hr.fraction(30), 0)

        let dr = SleepBarScale(metric: .deepRem, values: [100, 250], plan: 165)
        XCTAssertEqual(dr.low, 73, accuracy: 0.001)
        XCTAssertEqual(dr.high, 259, accuracy: 0.001)
        // The plan's line is always in view.
        let far = SleepBarScale(metric: .score, values: [60, 62], plan: 90)
        XCTAssertGreaterThan(far.fraction(90), 0.5)
        XCTAssertLessThan(far.fraction(90), 1)
    }

    func testANightSurvivesBeingSavedOnThePhone() throws {
        let bed = Date(timeIntervalSince1970: 1_780_000_000)
        let n = SleepNight(night: Day(year: 2026, month: 3, day: 3), bedtime: bed, wake: bed.addingTimeInterval(8 * 3600),
                           asleep: 440, awake: 40, deep: 80, rem: 95, wakeups: 2, lowestHeartRate: 52, score: 84,
                           ouraEfficiency: 91, segments: [SleepSegment(stage: .deep, start: bed, end: bed.addingTimeInterval(600))],
                           source: "Oura", fromOura: true)
        let back = try JSONDecoder().decode(SleepNight.self, from: JSONEncoder().encode(n))
        XCTAssertEqual(back, n)
    }

    func testMovingBetweenNights() {
        let d = { (n: Int) in Day(year: 2026, month: 3, day: n) }
        let all = nights([80, nil, 70, nil, nil, 60], from: d(1))      // the 1st, 3rd and 6th
        XCTAssertEqual(all.latest(today: d(6)), d(3))                   // tonight (the 6th) isn't over
        XCTAssertEqual(all.latest(today: d(7)), d(6))
        XCTAssertEqual(all.previous(d(3)), d(1))
        XCTAssertNil(all.previous(d(1)))
        XCTAssertEqual(all.next(d(1), today: d(6)), d(3))
        XCTAssertNil(all.next(d(3), today: d(6)))
        XCTAssertEqual(all.first, d(1))
    }
}
