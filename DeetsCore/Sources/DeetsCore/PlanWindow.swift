import Foundation

/// The stretch of time a drinking plan is shown over while it's adjusted:
/// - `ahead`: the plan's own stretch (a step-down plan until its last step, six months of a steady
///   plan, a year of rules), as it always was;
/// - `restOfYear`: today through December 31;
/// - `nextYear`: January 1 through December 31 of next year, for planning the year ahead.
public enum PlanWindow: String, CaseIterable, Hashable, Sendable {
    case ahead, restOfYear, nextYear

    /// Days from `start`, `days` long.
    public struct Range: Equatable, Sendable {
        public let start: Day
        public let days: Int

        public init(start: Day, days: Int) {
            self.start = start
            self.days = max(1, days)
        }

        /// The last day in the range.
        public var last: Day { start.adding(days: days - 1) }
        /// The day after the range.
        public var end: Day { start.adding(days: days) }
        public func contains(_ day: Day) -> Bool { day >= start && day < end }
    }

    /// The range for a plan that starts on `start` and runs `naturalDays` on its own, seen on `today`.
    public func range(start: Day, naturalDays: Int, today: Day) -> Range {
        switch self {
        case .ahead:
            return Range(start: start, days: naturalDays)
        case .restOfYear:
            return Range(start: today, days: today.days(to: Day(year: today.year + 1, month: 1, day: 1)))
        case .nextYear:
            return Range(start: Day(year: today.year + 1, month: 1, day: 1), days: Day.daysInYear(today.year + 1))
        }
    }

    /// The button's name: `ahead` names the plan's own stretch ("To Feb 23", "6 months").
    public func title(ahead: String, today: Day) -> String {
        switch self {
        case .ahead: return ahead
        case .restOfYear: return "Rest of \(today.year)"
        case .nextYear: return String(today.year + 1)
        }
    }
}

/// What a plan adds up to over a range: drinks on the plan and at today's pace, and dry days on each.
public struct PlanTotals: Equatable, Sendable {
    public var plan = 0.0
    public var pace = 0.0
    public var dryDays = 0
    public var dryNow = 0

    init(_ r: PlanWindow.Range, allowance: (Day) -> Double?, usual: (Day) -> Double,
         plannedDry: (Day) -> Bool, dryNow isDryNow: (Day) -> Bool) {
        var d = r.start
        for _ in 0..<r.days {
            plan += allowance(d) ?? 0
            pace += usual(d)
            if plannedDry(d) { dryDays += 1 }
            if isDryNow(d) { dryNow += 1 }
            d = d.adding(days: 1)
        }
    }
}

public extension StagedPlan {
    /// Until the last step lands.
    var naturalDays: Int { max(7, totalWeeks * 7) }

    func totals(in r: PlanWindow.Range) -> PlanTotals {
        PlanTotals(r, allowance: allowance(on:), usual: usual(on:), plannedDry: isPlannedDry(on:),
                   dryNow: { (d: Day) -> Bool in now.days[d.mondayIndex] == 0 })
    }
}

public extension RulesPlan {
    /// A year of rules.
    var naturalDays: Int { 365 }

    func totals(in r: PlanWindow.Range) -> PlanTotals {
        PlanTotals(r, allowance: allowance(on:), usual: usual(on:), plannedDry: isPlannedDry(on:),
                   dryNow: { (d: Day) -> Bool in now.days[d.mondayIndex] == 0 })
    }
}

public extension SteadyPlan {
    /// Six months of their usual week.
    static let naturalDays = 26 * 7
    var naturalDays: Int { SteadyPlan.naturalDays }

    /// A steady plan is their usual week, so the plan and today's pace are the same.
    func totals(in r: PlanWindow.Range) -> PlanTotals {
        PlanTotals(r, allowance: allowance(on:), usual: { (d: Day) -> Double in allowance(on: d) ?? 0 },
                   plannedDry: isPlannedDry(on:), dryNow: isPlannedDry(on:))
    }

    /// The running total over a range, day by day.
    func runningTotal(in r: PlanWindow.Range) -> [Double] {
        var total = 0.0
        return (0..<r.days).map { (i: Int) -> Double in
            total += allowance(on: r.start.adding(days: i)) ?? 0
            return total
        }
    }
}
