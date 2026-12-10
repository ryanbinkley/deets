import XCTest
@testable import DeetsCore

final class MeditationTests: XCTestCase {
    private let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    private func at(_ day: Day, _ hour: Int, _ minute: Int = 0) -> Date {
        utc.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute))!
    }

    private func session(_ day: Day, _ hour: Int, _ minute: Int = 0, length: Int = 20, source: String = "TM") -> MeditationSession {
        let start = at(day, hour, minute)
        return MeditationSession(start: start, end: start.addingTimeInterval(Double(length) * 60), source: source)
    }

    /// Twice a day (7:00 and 17:30, 20 minutes each) for every day in `range`.
    private func twiceDaily(_ from: Day, _ through: Day) -> [MeditationSession] {
        var out: [MeditationSession] = []
        var d = from
        while d <= through {
            out += [session(d, 7), session(d, 17, 30)]
            d = d.adding(days: 1)
        }
        return out
    }

    func testOverlappingSessionsCountOnce() {
        let day = Day(year: 2026, month: 3, day: 4)
        let days = MeditationDays(sessions: [
            session(day, 7),                                   // 7:00–7:20
            session(day, 7, 5, length: 20, source: "Import"),  // 7:05–7:25, the same sitting saved again
            session(day, 17, 30),
            session(day.adding(days: 1), 6, 45),
        ], calendar: utc)
        XCTAssertEqual(days.count(on: day), 2)
        XCTAssertEqual(days.sessions(on: day)[0].minutes, 25, accuracy: 0.001)
        XCTAssertEqual(days.sessions(on: day)[0].source, "TM, Import")
        XCTAssertEqual(days.count(on: day.adding(days: 1)), 1)
        XCTAssertEqual(days.firstDay, day)
    }

    func testAYearOfTwiceOnceAndMissed() {
        let d = { (n: Int) in Day(year: 2026, month: 1, day: n) }
        var sessions = [session(d(2), 7), session(d(2), 17), session(d(3), 7)]   // Jan 1: before they started
        for n in 5...9 { sessions += [session(d(n), 7), session(d(n), 17)] }      // Jan 4: missed
        sessions.append(session(d(10), 7))                                         // today, morning done
        let days = MeditationDays(sessions: sessions, calendar: utc)
        let y = MeditationYear(days: days, year: 2026, today: d(10))

        XCTAssertEqual(y.sessions, 14)
        XCTAssertEqual(y.minutes, 280, accuracy: 0.001)
        XCTAssertEqual(y.twiceDays, 6)
        XCTAssertEqual(y.onceDays, 1)
        XCTAssertEqual(y.missedDays, 1)     // Jan 4 only; Jan 1 was before the first session ever
        XCTAssertEqual(y.streak, 6)         // Jan 5 through today
        XCTAssertEqual(y.twiceStreak, 5)    // today isn't twice yet, so Jan 5–9
        XCTAssertEqual(y.monthSessions[0], 14)
        XCTAssertEqual(y.monthSessions[1], 0)
    }

    func testAPastYearCountsEveryDay() {
        let days = MeditationDays(sessions: twiceDaily(Day(year: 2025, month: 1, day: 1), Day(year: 2025, month: 12, day: 31)),
                                  calendar: utc)
        let y = MeditationYear(days: days, year: 2025, today: Day(year: 2026, month: 2, day: 1))
        XCTAssertEqual(y.sessions, 730)
        XCTAssertEqual(y.twiceDays, 365)
        XCTAssertEqual(y.missedDays, 0)
        XCTAssertEqual(y.monthSessions[1], 56)
    }

    func testGoalPaceStartsFromTheBeginningOfToday() {
        let today = Day(year: 2026, month: 1, day: 10)
        let days = MeditationDays(sessions: twiceDaily(Day(year: 2026, month: 1, day: 1), Day(year: 2026, month: 1, day: 9)),
                                  calendar: utc)
        let goal = MeditationGoal(measure: .sessions, period: .month, amount: 60)
        let p = goal.progress(days, today: today)
        XCTAssertEqual(p.done, 18)
        XCTAssertEqual(p.expected, 60 * 9 / 31, accuracy: 0.0001)
        XCTAssertEqual(p.daysLeft, 21)
        XCTAssertEqual(goal.paceText(p), "1 session ahead")   // 18 vs 17.4

        let behind = MeditationGoal(measure: .sessions, period: .month, amount: 80).progress(days, today: today)
        XCTAssertEqual(MeditationGoal(measure: .sessions, period: .month, amount: 80).paceText(behind), "5 sessions behind")

        let minutes = MeditationGoal(measure: .minutes, period: .year, amount: 14_600)
        let m = minutes.progress(days, today: today)
        XCTAssertEqual(m.done, 360, accuracy: 0.001)
        XCTAssertEqual(m.expected, 360, accuracy: 0.001)
        XCTAssertEqual(minutes.paceText(m), "Right on pace")
        XCTAssertEqual(MeditationGoal(measure: .sessions, period: .month, amount: 10).paceText(p), "Goal reached")
    }

    func testStepsAndTitles() {
        var goal = MeditationGoal(measure: .sessions, period: .month, amount: 60)
        goal.stepAmount(up: true)
        XCTAssertEqual(goal.amount, 61)
        goal.stepAmount(up: false)
        goal.stepAmount(up: false)
        XCTAssertEqual(goal.amount, 59)
        XCTAssertEqual(goal.title, "59 sessions a month")

        var minutes = MeditationGoal(measure: .minutes, period: .year, amount: 14_650)
        minutes.stepAmount(up: true)
        XCTAssertEqual(minutes.amount, 14_700)
        minutes.stepAmount(up: false)
        XCTAssertEqual(minutes.amount, 14_400)
        XCTAssertEqual(minutes.title, "240 hours a year")

        var low = MeditationGoal(measure: .sessions, period: .year, amount: 10)
        low.stepAmount(up: false)
        XCTAssertEqual(low.amount, 10)    // never below one step
        XCTAssertEqual(MeditationGoal(measure: .minutes, period: .month, amount: 450).title, "450 min a month")
        XCTAssertEqual(MeditationGoal(measure: .sessions, period: .year, amount: 1).title, "1 session a year")
    }

    func testSuggestedGoalMatchesWhatTheyDo() {
        let today = Day(year: 2026, month: 4, day: 10)
        let days = MeditationDays(sessions: twiceDaily(Day(year: 2026, month: 1, day: 1), today.adding(days: -1)), calendar: utc)
        XCTAssertEqual(MeditationGoal.suggested(measure: .sessions, period: .month, days: days, today: today).amount, 60)
        XCTAssertEqual(MeditationGoal.suggested(measure: .sessions, period: .year, days: days, today: today).amount, 730)
        XCTAssertEqual(MeditationGoal.suggested(measure: .minutes, period: .month, days: days, today: today).amount, 1200)

        let none = MeditationDays(sessions: [], calendar: utc)
        XCTAssertEqual(MeditationGoal.suggested(measure: .sessions, period: .month, days: none, today: today).amount, 60)
    }

    func testGoalRoundTrips() throws {
        let goal = MeditationGoal(measure: .minutes, period: .month, amount: 1200)
        let back = try JSONDecoder().decode(MeditationGoal.self, from: JSONEncoder().encode(goal))
        XCTAssertEqual(back, goal)
    }
}
