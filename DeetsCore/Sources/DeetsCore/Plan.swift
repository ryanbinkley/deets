import Foundation

/// Standard drinks per day. Days that aren't in the map were dry.
public struct DayTotals: Sendable {
    public private(set) var byDay: [Day: Double] = [:]

    public init<S: Sequence>(_ pairs: S) where S.Element == (Day, Double) {
        for (day, amount) in pairs where amount > 0 {
            byDay[day, default: 0] += amount
        }
    }

    public subscript(day: Day) -> Double { byDay[day] ?? 0 }

    public var firstDay: Day? { byDay.keys.min() }

    /// Total from `start` through `end`, both inclusive. Zero when `start` is after `end`.
    public func sum(from start: Day, through end: Day) -> Double {
        guard start <= end else { return 0 }
        // Walk whichever is smaller: the days in the range or the days with drinks.
        if start.days(to: end) < byDay.count {
            var total = 0.0
            var d = start
            while d <= end {
                total += self[d]
                d = d.adding(days: 1)
            }
            return total
        }
        return byDay.reduce(0) { $1.key >= start && $1.key <= end ? $0 + $1.value : $0 }
    }

    public func values(inYear year: Int) -> [Double] {
        byDay.filter { $0.key.year == year }.map(\.value)
    }
}

/// Everything the Today screen shows, for one plan year.
///
/// - Rolling windows end today: "Last 7 days" is today and the 6 days before it.
/// - The plan is spread evenly: a window's plan is the annual plan × days ÷ days in the year.
/// - Year to date counts finished days, plus today once something is logged today, so an
///   unlogged morning never shows you "under plan" by a day you haven't lived yet.
/// - The projection adds the average of the last 13 weeks (91 finished days) for every
///   remaining day of the year.
public struct PlanSummary: Sendable {
    public struct Window: Sendable, Equatable {
        public let amount: Double
        public let plan: Double
        public var isOver: Bool { Format.isOver(amount, plan: plan) }

        public init(amount: Double, plan: Double) {
            self.amount = amount
            self.plan = plan
        }
    }

    public let annualPlan: Double
    public let last7: Window
    public let last30: Window
    public let yearToDate: Window
    /// Dry days in a row ending yesterday (0 if yesterday had drinks or nothing is recorded yet).
    public let dryStreak: Int
    public let drankYesterday: Bool
    /// Dry finished days in the last-30-days window (today isn't counted until it's over).
    public let dryDaysLast30: Int
    public let weeklyPace: Double
    public let projectedYearEnd: Double
    public var projectedDifference: Double { projectedYearEnd - annualPlan }

    public init(totals: DayTotals, annualPlan: Double, today: Day) {
        let yesterday = today.adding(days: -1)
        let yearDays = Double(Day.daysInYear(today.year))
        let perDay = annualPlan / yearDays
        self.annualPlan = annualPlan

        last7 = Window(amount: totals.sum(from: today.adding(days: -6), through: today), plan: perDay * 7)
        last30 = Window(amount: totals.sum(from: today.adding(days: -29), through: today), plan: perDay * 30)

        let jan1 = Day(year: today.year, month: 1, day: 1)
        let ytd = totals.sum(from: jan1, through: today)
        let countedDays = (today.dayOfYear - 1) + (totals[today] > 0 ? 1 : 0)
        yearToDate = Window(amount: ytd, plan: perDay * Double(countedDays))

        let paceDay = totals.sum(from: yesterday.adding(days: -90), through: yesterday) / 91
        weeklyPace = paceDay * 7
        projectedYearEnd = ytd + paceDay * (yearDays - Double(countedDays))

        drankYesterday = totals[yesterday] > 0
        var streak = 0
        if let first = totals.firstDay {
            var d = yesterday
            while d >= first && totals[d] == 0 {
                streak += 1
                d = d.adding(days: -1)
            }
        }
        dryStreak = streak

        var dry = 0
        var d = today.adding(days: -29)
        while d <= yesterday {
            if totals[d] == 0 { dry += 1 }
            d = d.adding(days: 1)
        }
        dryDaysLast30 = dry
    }
}

/// Calendar weeks (Monday–Sunday) touching a year, for the Trends bars.
public enum Weeks {
    /// Every week that overlaps `year`, starting with the one containing January 1.
    public static func starts(inYear year: Int) -> [Day] {
        var start = Day(year: year, month: 1, day: 1).weekStart
        var out: [Day] = []
        while start.year <= year {
            out.append(start)
            start = start.adding(days: 7)
        }
        return out
    }

    public static func totals(_ totals: DayTotals, year: Int) -> [(start: Day, amount: Double)] {
        starts(inYear: year).map { ($0, totals.sum(from: $0, through: $0.adding(days: 6))) }
    }
}
