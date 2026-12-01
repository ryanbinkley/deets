import XCTest
@testable import DeetsCore

final class CheckInTests: XCTestCase {
    let today = Day(year: 2026, month: 12, day: 1)   // a Tuesday

    func testNightly() {
        let totals = DayTotals([(today, 2.8)])
        let plan = CheckInPlan.upcoming(.nightly, today: today, totals: totals)
        XCTAssertEqual(plan.count, 14)
        XCTAssertEqual(plan[0].night, today)
        XCTAssertEqual(plan[0].from, today)
        XCTAssertEqual(plan[0].message, "So far today: 2.8. Anything to add?")
        XCTAssertEqual(plan[1].message, "Did you drink today?")
    }

    func testWeeklyIsSundayForMondayToSunday() {
        let totals = DayTotals([(Day(year: 2026, month: 11, day: 30), 5.6)])
        let plan = CheckInPlan.upcoming(.weekly, today: today, totals: totals)
        XCTAssertEqual(plan.count, 8)
        XCTAssertEqual(plan[0].night, Day(year: 2026, month: 12, day: 6))
        XCTAssertEqual(plan[0].from, Day(year: 2026, month: 11, day: 30))
        XCTAssertEqual(plan[0].message, "This week so far: 5.6. Anything missing?")
        XCTAssertEqual(plan[1].night, Day(year: 2026, month: 12, day: 13))
        XCTAssertEqual(plan[1].message, "Did you drink this week?")
        XCTAssertTrue(plan.allSatisfy { $0.night.weekday == 1 })
    }

    func testMonthlyIsTheLastNight() {
        let plan = CheckInPlan.upcoming(.monthly, today: today, totals: DayTotals([]))
        XCTAssertEqual(plan.map(\.night), [
            Day(year: 2026, month: 12, day: 31), Day(year: 2027, month: 1, day: 31),
            Day(year: 2027, month: 2, day: 28), Day(year: 2027, month: 3, day: 31)
        ])
        XCTAssertEqual(plan[0].from, Day(year: 2026, month: 12, day: 1))
        XCTAssertEqual(plan[0].message, "Did you drink this month?")
    }

    func testNone() {
        XCTAssertTrue(CheckInPlan.upcoming(.none, today: today, totals: DayTotals([])).isEmpty)
    }
}
