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

    private func nights(_ deep: [Double?], from first: Day) -> SleepNights {
        var out: [SleepNight] = []
        for (i, v) in deep.enumerated() {
            guard let v else { continue }
            let night = first.adding(days: i)
            let bed = utc.date(from: DateComponents(year: night.year, month: night.month, day: night.day, hour: 23))!
            out.append(SleepNight(night: night, bedtime: bed, wake: bed.addingTimeInterval(8 * 3600), asleep: 420,
                                  awake: 20 + Double(i), deep: v, source: "Test"))
        }
        return SleepNights(health: out)
    }

    func testPlanRules() {
        let first = Day(year: 2026, month: 3, day: 1)
        let last = first.adding(days: 6)
        let all = nights([80, 60, 90, 70, 85, 95, 50], from: first)
        let deep = SleepPlan(metric: .deep, target: 75, isOn: true)

        var plans = SleepPlans(rule: .fiveOfSeven, plans: [deep])
        var st = plans.status(deep, nights: all, through: last)
        XCTAssertEqual(st.week, [true, false, true, false, true, true, false])
        XCTAssertEqual(st.met, 4)
        XCTAssertEqual(st.kept, false)
        XCTAssertEqual(st.summary, "4 of 7")
        XCTAssertEqual(st.last, 50)

        plans.rule = .everyNight
        st = plans.status(deep, nights: all, through: last)
        XCTAssertEqual(st.kept, false)
        XCTAssertEqual(st.summary, "Missed")

        plans.rule = .average
        st = plans.status(deep, nights: all, through: last)
        XCTAssertEqual(st.average ?? 0, 530.0 / 7, accuracy: 0.001)
        XCTAssertEqual(st.kept, true)
        XCTAssertEqual(st.summary, "avg 1h 16m")

        // A night without a number is a gap, not a miss.
        let gappy = nights([80, nil, 90, 70, 85, 95, 80], from: first)
        plans.rule = .fiveOfSeven
        st = plans.status(deep, nights: gappy, through: last)
        XCTAssertEqual(st.week, [true, nil, true, false, true, true, true])
        XCTAssertEqual(st.counted, 6)
        XCTAssertEqual(st.kept, true)

        // Score needs the Oura account: nothing to go on.
        let score = SleepPlan(metric: .score, target: 80, isOn: true)
        XCTAssertNil(plans.status(score, nights: all, through: last).kept)

        // Time awake: less is better.
        let awake = SleepPlan(metric: .awake, target: 23, isOn: true)
        XCTAssertEqual(plans.status(awake, nights: all, through: last).week, [true, true, true, true, false, false, false])
    }

    func testSuggestedPlansFromTheLast30Nights() {
        let first = Day(year: 2026, month: 3, day: 1)
        let today = first.adding(days: 30)
        let all = nights((0..<30).map { 60 + Double($0) }, from: first)    // deep 60–89; awake 20–49
        let plans = SleepPlans.suggested(nights: all, today: today)
        XCTAssertEqual(plans.rule, .fiveOfSeven)
        XCTAssertEqual(plans.plans.map(\.metric), SleepMetric.allCases)
        XCTAssertEqual(plans[.deep].target, 75)          // 40th percentile, 72, to the nearest 15 min
        XCTAssertTrue(plans[.deep].isOn)
        XCTAssertEqual(plans[.awake].target, 35)         // 60th percentile, 37, to the nearest 5 min
        XCTAssertTrue(plans[.awake].isOn)
        XCTAssertEqual(plans[.score].target, 80)         // no Oura numbers: the default, and off
        XCTAssertFalse(plans[.score].isOn)
        XCTAssertFalse(plans[.restfulness].isOn)
        XCTAssertFalse(plans[.lowestHeartRate].isOn)
        XCTAssertEqual(plans.active.map(\.metric), [.deep, .awake])

        let back = SleepPlans.lookBack(plans[.deep], nights: all, today: today)
        XCTAssertEqual(back.average ?? 0, 74.5, accuracy: 0.001)
        XCTAssertEqual(back.met, 15)
        XCTAssertEqual(back.counted, 30)

        let empty = SleepPlans.suggested(nights: SleepNights(health: []), today: today)
        XCTAssertEqual(empty[.deep].target, 75)
        XCTAssertEqual(empty.active.map(\.metric), [.awake])
    }

    func testTargetsStepsAndWords() throws {
        XCTAssertEqual(SleepFormat.duration(45), "45 min")
        XCTAssertEqual(SleepFormat.duration(78), "1h 18m")
        XCTAssertEqual(SleepFormat.duration(425), "7h 05m")
        XCTAssertEqual(SleepMetric.score.targetText(80), "80 or more")
        XCTAssertEqual(SleepMetric.deep.targetText(75), "1h 15m or more")
        XCTAssertEqual(SleepMetric.awake.targetText(45), "45 min or less")
        XCTAssertEqual(SleepMetric.lowestHeartRate.targetText(54), "54 bpm or less")
        XCTAssertEqual(SleepMetric.lowestHeartRate.format(53.4), "53")

        var p = SleepPlan(metric: .deep, target: 77, isOn: true)
        p.stepTarget(up: true)
        XCTAssertEqual(p.target, 80)
        p.stepTarget(up: false)
        p.stepTarget(up: false)
        XCTAssertEqual(p.target, 70)
        var hr = SleepPlan(metric: .lowestHeartRate, target: 2, isOn: true)
        hr.stepTarget(up: false)
        hr.stepTarget(up: false)
        XCTAssertEqual(hr.target, 1)

        let plans = SleepPlans(rule: .average, plans: [p])
        let back = try JSONDecoder().decode(SleepPlans.self, from: JSONEncoder().encode(plans))
        XCTAssertEqual(back, plans)
        XCTAssertEqual(back[.deep].target, 70)
        XCTAssertFalse(back[.score].isOn)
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
