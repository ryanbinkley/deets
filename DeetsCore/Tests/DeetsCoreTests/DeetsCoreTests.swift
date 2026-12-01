import XCTest
@testable import DeetsCore

final class StandardDrinkTests: XCTestCase {
    func testSixOunceWineAtThirteenPercent() {
        XCTAssertEqual(StandardDrink.count(volumeML: 177, abv: 13), 1.8154, accuracy: 0.001)
    }

    func testMatchesDrinkControlRow() {
        // DrinkControl: beer, 354 ml, 5%, ×3 → 41.91 g, 4.19 units
        XCTAssertEqual(StandardDrink.grams(volumeML: 354, abv: 5, count: 3), 41.89, accuracy: 0.05)
        XCTAssertEqual(StandardDrink.count(volumeML: 354, abv: 5, count: 3), 4.19, accuracy: 0.01)
    }

    func testVolumeLabels() {
        XCTAssertEqual(Volume.label(ml: 177, unit: .oz), "6 oz")
        XCTAssertEqual(Volume.label(ml: 44, unit: .oz), "1.5 oz")
        XCTAssertEqual(Volume.label(ml: 175, unit: .oz), "6 oz")
        XCTAssertEqual(Volume.label(ml: 177, unit: .ml), "177 ml")
    }

    func testWHOAnnual() {
        XCTAssertEqual(WHO.annualLowRisk(2026), 521.4, accuracy: 0.1)
    }
}

final class FormatTests: XCTestCase {
    func testAmounts() {
        XCTAssertEqual(Format.amount(169.6), "169.6")
        XCTAssertEqual(Format.amount(0), "0.0")
        XCTAssertEqual(Format.amount(1095.04), "1,095")
        XCTAssertEqual(Format.amount(12345), "12,345")
        XCTAssertEqual(Format.abv(13), "13%")
        XCTAssertEqual(Format.abv(5.8), "5.8%")
    }

    func testTieAsDisplayedIsNotOver() {
        XCTAssertFalse(Format.isOver(19.2, plan: 1000 * 7 / 365))  // "19.2 of 19.2"
        XCTAssertTrue(Format.isOver(19.3, plan: 19.18))
        XCTAssertFalse(Format.isOver(4.7, plan: 4.79))
    }
}

final class DayTests: XCTestCase {
    func testArithmetic() {
        let nov30 = Day(year: 2026, month: 11, day: 30)
        XCTAssertEqual(nov30.adding(days: 1), Day(year: 2026, month: 12, day: 1))
        XCTAssertEqual(Day(year: 2026, month: 1, day: 1).adding(days: -1), Day(year: 2025, month: 12, day: 31))
        XCTAssertEqual(nov30.days(to: Day(year: 2026, month: 12, day: 31)), 31)
        XCTAssertEqual(Day(year: 2026, month: 12, day: 1).dayOfYear, 335)
        XCTAssertEqual(Day.daysInYear(2026), 365)
        XCTAssertEqual(Day.daysInYear(2028), 366)
    }

    func testKeysAndWeeks() {
        XCTAssertEqual(Day(key: "2026-11-24 12:00:00"), Day(year: 2026, month: 11, day: 24))
        XCTAssertNil(Day(key: "not a date"))
        XCTAssertEqual(Day(year: 2026, month: 3, day: 5).key, "2026-03-05")
        // Tue Dec 1 2026 → week starts Mon Nov 30; Sun Nov 29 → Mon Nov 23
        XCTAssertEqual(Day(year: 2026, month: 12, day: 1).weekStart, Day(year: 2026, month: 11, day: 30))
        XCTAssertEqual(Day(year: 2026, month: 11, day: 29).weekStart, Day(year: 2026, month: 11, day: 23))
        let weeks = Weeks.starts(inYear: 2026)
        XCTAssertEqual(weeks.first, Day(year: 2025, month: 12, day: 29))
        XCTAssertEqual(weeks.count, 53)
    }
}

final class PlanSummaryTests: XCTestCase {
    let today = Day(year: 2026, month: 12, day: 1)

    func testRollingWindowsYearToDateAndProjection() {
        let totals = DayTotals([
            (Day(year: 2026, month: 1, day: 10), 10.0),
            (Day(year: 2026, month: 10, day: 11), 3.0),
            (Day(year: 2026, month: 11, day: 24), 2.8)
        ])
        let s = PlanSummary(totals: totals, annualPlan: 250, today: today)

        XCTAssertEqual(s.last7.amount, 0, accuracy: 1e-9)            // Nov 25 … Dec 1 (Nov 24 is just outside)
        XCTAssertEqual(s.last7.plan, 250 * 7 / 365, accuracy: 1e-9)
        XCTAssertEqual(s.last30.amount, 2.8, accuracy: 1e-9)
        XCTAssertEqual(s.last30.plan, 20.55, accuracy: 0.01)
        XCTAssertEqual(s.yearToDate.amount, 15.8, accuracy: 1e-9)
        // Nothing logged today: plan to date runs through yesterday (334 days).
        XCTAssertEqual(s.yearToDate.plan, 250 * 334 / 365, accuracy: 1e-9)
        XCTAssertFalse(s.yearToDate.isOver)
        // Pace: Sep 1 … Nov 30 holds 5.8 → 5.8/91 a day for the 31 remaining days.
        XCTAssertEqual(s.projectedYearEnd, 15.8 + 5.8 / 91 * 31, accuracy: 1e-9)
        XCTAssertEqual(s.dryStreak, 6)                                  // Nov 25 … Nov 30
        XCTAssertFalse(s.drankYesterday)
        XCTAssertEqual(s.dryDaysLast30, 28)                             // Nov 2 … Nov 30, minus Nov 24
    }

    func testLoggingTodayCountsTodayInThePlan() {
        let totals = DayTotals([(today, 2.0)])
        let s = PlanSummary(totals: totals, annualPlan: 365, today: today)
        XCTAssertEqual(s.yearToDate.plan, 335, accuracy: 1e-9)
        XCTAssertEqual(s.last7.amount, 2.0, accuracy: 1e-9)
        XCTAssertEqual(s.dryStreak, 0)                                  // nothing recorded before today
    }

    func testOverPlan() {
        let totals = DayTotals((0..<7).map { (today.adding(days: -$0), 3.0) })
        let s = PlanSummary(totals: totals, annualPlan: 250, today: today)
        XCTAssertTrue(s.last7.isOver)
        XCTAssertTrue(s.drankYesterday)
    }

    func testSumsAcrossManyDays() {
        let totals = DayTotals((0..<400).map { (today.adding(days: -$0), 1.0) })
        XCTAssertEqual(totals.sum(from: today.adding(days: -9), through: today), 10, accuracy: 1e-9)
        XCTAssertEqual(totals.sum(from: Day(year: 2026, month: 1, day: 1), through: today), 335, accuracy: 1e-9)
    }
}

final class DotScaleTests: XCTestCase {
    func testRangeIsPersonal() {
        let light = DotScale(values: [1, 1.5, 2, 3])
        let heavy = DotScale(values: [5, 7.5, 9, 10])
        XCTAssertEqual(light.radius(1), 2.6, accuracy: 1e-9)
        XCTAssertEqual(heavy.radius(5), 2.6, accuracy: 1e-9)
        XCTAssertEqual(light.radius(100), 9, accuracy: 1e-9)
        XCTAssertEqual(light.radius(0), 0)
    }
}

final class TheUsualTests: XCTestCase {
    let today = Day(year: 2026, month: 12, day: 1)
    let wine = DrinkRecipe(kind: .wine, name: "Wine", volumeML: 177, abv: 13)
    let ipa = DrinkRecipe(kind: .beer, name: "Beer", volumeML: 473, abv: 6.5)
    let lager = DrinkRecipe(kind: .beer, name: "Beer", volumeML: 355, abv: 4.5)

    func testRecentCountsThenRecency() {
        let log = [
            LoggedDrink(day: today.adding(days: -3), recipe: lager, count: 2),
            LoggedDrink(day: today.adding(days: -10), recipe: ipa, count: 2),
            LoggedDrink(day: today.adding(days: -20), recipe: wine, count: 5),
            LoggedDrink(day: today.adding(days: -200), recipe: wine, count: 50)
        ]
        let picks = TheUsual.pick(from: log, today: today)
        XCTAssertEqual(picks, [wine, lager, ipa])   // 5 drinks; then a tie at 2 → most recent first
    }

    func testFallsBackToAllTimeThenDefaults() {
        let log = [LoggedDrink(day: today.adding(days: -300), recipe: ipa, count: 1)]
        let picks = TheUsual.pick(from: log, today: today)
        XCTAssertEqual(picks.first, ipa)
        XCTAssertEqual(picks.count, 3)
        XCTAssertEqual(Array(picks.dropFirst()), Array(TheUsual.defaults.prefix(2)))
    }

    func testEditedUsualReplacesTheOldOne() {
        let tenPercent = DrinkRecipe(kind: .wine, name: "Wine", volumeML: 175, abv: 10)
        let thirteen = DrinkRecipe(kind: .wine, name: "Wine", volumeML: 175, abv: 13)
        let log = [
            LoggedDrink(day: today.adding(days: -2), recipe: tenPercent, count: 3),
            LoggedDrink(day: today.adding(days: -5), recipe: lager, count: 2)
        ]
        let picks = TheUsual.pick(from: log, today: today, replacing: [tenPercent.key: thirteen])
        XCTAssertEqual(picks.first, thirteen)
        XCTAssertFalse(picks.contains(tenPercent))
        XCTAssertEqual(picks[1], lager)
        // Defaults can be replaced too.
        let pint = TheUsual.defaults[1]
        let strongPint = DrinkRecipe(kind: .beer, name: "Pint", volumeML: 473, abv: 7)
        XCTAssertTrue(TheUsual.pick(from: [], today: today, replacing: [pint.key: strongPint]).contains(strongPint))
    }

    func testRecipesMatchAfterRounding() {
        XCTAssertEqual(DrinkRecipe(kind: .wine, name: "wine", volumeML: 177.2, abv: 13.04), wine)
        XCTAssertNotEqual(DrinkRecipe(kind: .wine, name: "Wine", volumeML: 177, abv: 14), wine)
    }
}

final class DrinkControlImportTests: XCTestCase {
    let sample = """
    AccountedForDate;RegisteredDate;Name;Serving;DrinkSizeInMl;AlcoholVolumePercentage;NumberOfDrinks;PriceForSingleDrink;TotalPrice;TotalAlcoholInGrams;TotalUnits(WHO);TotalAlcoholCalories;TotalCalories
    2025-01-10 12:00:00;2025-01-10 12:00:00;"beer";"Longneck";354;0.050;3;0.00;0.00;41.91;4.19;293;293
    2025-07-04 12:00:00;2025-07-05 00:43:58;"wine";"Med glass";150;0.120;2;0.00;0.00;28.41;2.84;199;199
    2026-06-06 12:00:00;2026-06-06 12:00:00;"whiskey";"Single";44;0.400;1;0.00;0.00;13.89;1.39;97;97

    """

    func testParsesRows() throws {
        let drinks = try DrinkControlImport.parse(sample)
        XCTAssertEqual(drinks.count, 3)
        XCTAssertEqual(drinks[0].day, Day(year: 2025, month: 1, day: 10))
        XCTAssertEqual(drinks[0].recipe.kind, .beer)
        XCTAssertEqual(drinks[0].recipe.abv, 5, accuracy: 1e-9)
        XCTAssertEqual(drinks[0].count, 3)
        XCTAssertEqual(drinks[0].standardDrinks, 4.19, accuracy: 0.01)
        // Counted for the day it was accounted for, not the after-midnight registration.
        XCTAssertEqual(drinks[1].day, Day(year: 2025, month: 7, day: 4))
        XCTAssertEqual(drinks[1].standardDrinks, 2.84, accuracy: 0.01)
        XCTAssertEqual(drinks[2].recipe.kind, .shot)
        XCTAssertEqual(drinks[2].recipe.name, "Whiskey")
        XCTAssertEqual(Set(drinks.map(\.sourceKey)).count, 3)
    }

    func testWindowsLineEndingsAndRejectsOtherFiles() throws {
        let crlf = sample.replacingOccurrences(of: "\n", with: "\r\n")
        XCTAssertEqual(try DrinkControlImport.parse(crlf).count, 3)
        XCTAssertThrowsError(try DrinkControlImport.parse("date,amount\n2026-01-01,1")) { error in
            guard case DrinkControlImport.Failure.missingColumns = error else { return XCTFail("\(error)") }
        }
        XCTAssertThrowsError(try DrinkControlImport.parse(""))
    }
}
