import XCTest
@testable import DeetsCore

/// Deterministic sample drinkers for layout tests.
enum Sample {
    struct Rng {
        var state: UInt64
        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53)
        }
    }

    /// `chance` of drinking on a given day, `amounts` to pick from; covers 2025-01-01 … yesterday.
    static func totals(seed: UInt64, chance: Double, amounts: [Double], today: Day) -> DayTotals {
        var rng = Rng(state: seed)
        var pairs: [(Day, Double)] = []
        var d = Day(year: today.year - 1, month: 1, day: 1)
        while d < today {
            if rng.next() < chance {
                pairs.append((d, amounts[Int(rng.next() * Double(amounts.count)) % amounts.count]))
            }
            d = d.adding(days: 1)
        }
        return DayTotals(pairs)
    }
}

final class TrendSummaryTests: XCTestCase {
    let today = Day(year: 2026, month: 12, day: 1)

    func testYearToDateWeeksAndDryDays() {
        let totals = DayTotals([
            (Day(year: 2025, month: 1, day: 5), 10.0),
            (Day(year: 2025, month: 3, day: 1), 10.0),
            (Day(year: 2026, month: 1, day: 1), 2.0),       // Thursday; its week starts Mon Dec 29, 2025
            (Day(year: 2026, month: 1, day: 2), 3.0),
            (Day(year: 2026, month: 11, day: 24), 2.8)
        ])
        let t = TrendSummary(totals: totals, annualPlan: 250, year: 2026, today: today)
        XCTAssertTrue(t.isCurrentYear)
        XCTAssertEqual(t.finishedDays, 334)
        XCTAssertEqual(t.daily.count, 334)                        // nothing logged today
        XCTAssertEqual(t.yearToDate, 7.8, accuracy: 1e-9)
        XCTAssertEqual(t.weeks.count, 53)
        XCTAssertEqual(t.weeks[0].offset, -3)
        XCTAssertEqual(t.weeks[0].amount, 5.0, accuracy: 1e-9)    // only this year's days count
        XCTAssertFalse(t.weeks[48].isFuture)                      // week of Mon Nov 30 holds today
        XCTAssertTrue(t.weeks[49].isFuture)
        XCTAssertNil(t.weeks[49].average)
        XCTAssertEqual(t.trackedDays, 334)                        // data goes back to 2025
        XCTAssertEqual(t.dryDays, 331)
        XCTAssertEqual(t.longestDryRun, 325)                      // Jan 3 … Nov 23
        XCTAssertEqual(t.changeVsLastYear!, 7.8 / 20 - 1, accuracy: 1e-9)
    }

    func testPastYearIsComplete() {
        let totals = DayTotals([(Day(year: 2025, month: 6, day: 1), 4.0)])
        let t = TrendSummary(totals: totals, annualPlan: 300, year: 2025, today: today)
        XCTAssertFalse(t.isCurrentYear)
        XCTAssertEqual(t.daily.count, 365)
        XCTAssertEqual(t.projectedYearEnd, 4, accuracy: 1e-9)
        XCTAssertTrue(t.weeks.allSatisfy { !$0.isFuture })
        XCTAssertEqual(t.trackedDays, 365 - 151)                  // from Jun 1, the first record
        XCTAssertNil(t.changeVsLastYear)
    }

    func testFourWeekAverage() {
        let start = Day(year: 2026, month: 1, day: 5)             // a Monday
        let totals = DayTotals((0..<4).map { (start.adding(days: $0 * 7), Double($0 + 1)) })
        let t = TrendSummary(totals: totals, annualPlan: 250, year: 2026, today: today)
        // Weeks: [Dec 29: 0], [Jan 5: 1], [Jan 12: 2], [Jan 19: 3], [Jan 26: 4]
        XCTAssertEqual(t.weeks[4].average!, (1 + 2 + 3 + 4) / 4, accuracy: 1e-9)
        XCTAssertEqual(t.weeks[2].average!, (0 + 1 + 2) / 3, accuracy: 1e-9)
    }
}

final class ChartLayoutTests: XCTestCase {
    let today = Day(year: 2026, month: 12, day: 1)

    var profiles: [(String, DayTotals, Double)] {
        [
            ("light", Sample.totals(seed: 1, chance: 0.12, amounts: [1.4, 1.8, 2.8, 3.6, 5.0], today: today), 250),
            ("moderate", Sample.totals(seed: 2, chance: 0.33, amounts: [1.4, 1.8, 2.8, 3.6], today: today), 350),
            ("heavy", Sample.totals(seed: 3, chance: 0.75, amounts: [2.8, 3.2, 4.2, 5.6, 7.0], today: today), 1000),
            ("way under", Sample.totals(seed: 4, chance: 0.05, amounts: [1.0, 2.0], today: today), 500)
        ]
    }

    /// The label rules: no label touches a line, a dot or another label, and every label stays
    /// on the chart. Checked for several drinkers and chart sizes.
    func testLabelsNeverTouchLinesDotsOrEachOther() {
        for (name, totals, plan) in profiles {
            for year in [2025, 2026] {
                for (width, height) in [(342.0, 190.0), (300.0, 170.0), (380.0, 200.0)] {
                    let t = TrendSummary(totals: totals, annualPlan: plan, year: year, today: today)
                    let layout = YearChartLayout(trend: t, width: width, height: height)
                    let context = "\(name) \(year) \(width)×\(height)"
                    var segments: [Segment] = []
                    for i in 1..<layout.actual.count { segments.append(Segment(layout.actual[i - 1], layout.actual[i])) }
                    segments.append(layout.planLine)
                    if let p = layout.projection { segments.append(p) }
                    var dots = [layout.planLine.b]
                    if let p = layout.projection { dots.append(p.b) }
                    if let c = layout.current { dots.append(c) }

                    XCTAssertEqual(layout.labels.filter { $0.role == .plan }.count, 1, context)
                    for label in layout.labels {
                        let f = label.frame
                        XCTAssertGreaterThanOrEqual(f.minX, 0, "\(context) \(label.role) off the left")
                        XCTAssertLessThanOrEqual(f.maxX, width + 1, "\(context) \(label.role) off the right")
                        XCTAssertGreaterThanOrEqual(f.minY, -18, "\(context) \(label.role) too high")
                        XCTAssertLessThanOrEqual(f.maxY, height - 24, "\(context) \(label.role) below the axis")
                        for s in segments {
                            XCTAssertFalse(s.intersects(f), "\(context) \(label.role) crosses a line")
                        }
                        for dot in dots {
                            XCTAssertFalse(Rect(x: dot.x - 3.5, y: dot.y - 3.5, width: 7, height: 7).intersects(f),
                                           "\(context) \(label.role) covers a dot")
                        }
                        for other in layout.labels where other.role != label.role {
                            XCTAssertFalse(other.frame.intersects(f), "\(context) \(label.role) overlaps \(other.role)")
                        }
                    }
                    if year == 2026 {
                        XCTAssertNotNil(layout.labels.first { $0.role == .today }, context)
                        XCTAssertNotNil(layout.labels.first { $0.role == .projection }, context)
                    } else {
                        XCTAssertNotNil(layout.labels.first { $0.role == .total }, context)
                        XCTAssertNil(layout.projection, context)
                    }
                }
            }
        }
    }

    func testEndLabelsSitInTheColumn() {
        let (_, totals, plan) = profiles[1]
        let t = TrendSummary(totals: totals, annualPlan: plan, year: 2026, today: today)
        let layout = YearChartLayout(trend: t, width: 342, height: 190)
        XCTAssertEqual(layout.plotWidth, 298)
        for label in layout.labels where label.role != .today {
            XCTAssertGreaterThan(label.frame.minX, layout.plotWidth)
        }
        XCTAssertEqual(layout.monthCenters.count, 12)
        XCTAssertLessThan(layout.monthCenters[11], layout.plotWidth)
    }

    /// Scrubbing maps a finger to a day and back, and the actual line passes through its points.
    func testScrubbingPositions() {
        let (_, totals, plan) = profiles[1]
        let t = TrendSummary(totals: totals, annualPlan: plan, year: 2026, today: today)
        let layout = YearChartLayout(trend: t, width: 342, height: 190)
        XCTAssertEqual(layout.day(atX: 0), 1)
        XCTAssertEqual(layout.day(atX: layout.plotWidth), t.daysInYear)
        XCTAssertEqual(layout.day(atX: layout.x(day: 100) - 0.01), 100)
        XCTAssertEqual(layout.y(0), layout.baseline, accuracy: 1e-9)
        let d = min(60, t.daily.count)
        let cum = t.daily.prefix(d).reduce(0, +)
        XCTAssertEqual(layout.actual[d].y, layout.y(cum), accuracy: 1e-9)
        XCTAssertEqual(layout.actual[d].x, layout.x(day: Double(d)), accuracy: 1e-9)
    }

    func testWeeklyBarsShareTheYearScale() {
        let (_, totals, plan) = profiles[2]
        let t = TrendSummary(totals: totals, annualPlan: plan, year: 2026, today: today)
        let weekly = WeeklyChartLayout(trend: t, width: 342, height: 140)
        let year = YearChartLayout(trend: t, width: 342, height: 190)
        XCTAssertEqual(weekly.plotWidth, year.plotWidth)
        XCTAssertEqual(weekly.monthCenters, year.monthCenters)
        XCTAssertFalse(weekly.bars.isEmpty)
        for bar in weekly.bars {
            XCTAssertGreaterThanOrEqual(bar.frame.minX, 0)
            XCTAssertLessThanOrEqual(bar.frame.maxX, weekly.plotWidth + 1e-9)
            XCTAssertLessThanOrEqual(bar.frame.maxY, weekly.baseline + 1e-9)
            XCTAssertGreaterThanOrEqual(bar.frame.minY, -1e-9)
        }
        // Nothing drawn past this week.
        XCTAssertLessThan(weekly.bars.map(\.frame.maxX).max()!, weekly.plotWidth * 0.95)
        XCTAssertTrue(weekly.bars.contains { $0.isOver })
    }

    func testSegmentClipping() {
        let r = Rect(x: 10, y: 10, width: 10, height: 10)
        XCTAssertTrue(Segment(Point(0, 0), Point(30, 30)).intersects(r))
        XCTAssertFalse(Segment(Point(0, 30), Point(30, 30)).intersects(r))
        XCTAssertTrue(Segment(Point(12, 12), Point(14, 14)).intersects(r))   // fully inside
        XCTAssertFalse(Segment(Point(0, 0), Point(30, 5)).intersects(r))
    }
}
