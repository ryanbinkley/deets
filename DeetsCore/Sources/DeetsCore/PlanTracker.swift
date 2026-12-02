import Foundation

/// A plan as it plays out against what was actually logged.
///
/// Step-by-step plans wait for you: a finished week only moves the plan on to its next week if it
/// came in at or under what the plan allowed (as displayed); otherwise the plan holds that week
/// for another week. Future weeks move on one at a time. Rules and steady plans don't move, so they're used as is.
public struct PlanTracker: Sendable {
    public let plan: DrinkingPlan
    public let today: Day
    /// For step plans: the plan week in effect for each calendar week since the start, through today's week.
    public let planWeeks: [Int]

    public init(plan: DrinkingPlan, totals: DayTotals, today: Day) {
        self.plan = plan
        self.today = today
        guard case .steps(let p) = plan, today >= p.start else {
            planWeeks = []
            return
        }
        let current = p.start.days(to: today) / 7
        var out: [Int] = []
        var pw = 0
        for cw in 0...current {
            out.append(pw)
            guard cw < current else { break }
            let s = p.start.adding(days: cw * 7)
            let actual = totals.sum(from: s, through: s.adding(days: 6))
            let planned = (0..<7).reduce(0.0) { $0 + p.allowance(planWeek: pw, on: s.adding(days: $1)) }
            if !Format.isOver(actual, plan: planned) { pw += 1 }
        }
        planWeeks = out
    }

    /// The plan week in effect in calendar week `cw` (counting from the plan's start).
    public func planWeek(calendarWeek cw: Int) -> Int {
        guard !planWeeks.isEmpty else { return cw }
        if cw < planWeeks.count { return planWeeks[max(0, cw)] }
        return planWeeks.last! + (cw - planWeeks.count + 1)
    }

    /// Weeks the plan has held so far because a week went over.
    public var weeksHeld: Int {
        guard let last = planWeeks.last else { return 0 }
        return planWeeks.count - 1 - last
    }

    public func allowance(on day: Day) -> Double? {
        switch plan {
        case .steps(let p):
            guard day >= p.start else { return nil }
            return p.allowance(planWeek: planWeek(calendarWeek: p.start.days(to: day) / 7), on: day)
        case .rules(let r):
            return r.allowance(on: day)
        case .steady(let s):
            return s.allowance(on: day)
        }
    }

    public func isPlannedDry(on day: Day) -> Bool {
        switch plan {
        case .steps(let p):
            guard day >= p.start else { return false }
            return p.week(at: planWeek(calendarWeek: p.start.days(to: day) / 7))[day.mondayIndex] == 0
        case .rules(let r):
            return r.isPlannedDry(on: day)
        case .steady(let s):
            return s.isPlannedDry(on: day)
        }
    }

    /// The plan's allowance over a range; days before the plan count at `before` each.
    public func allowance(from a: Day, through b: Day, before: Double) -> Double {
        guard a <= b else { return 0 }
        var total = 0.0
        var d = a
        while d <= b {
            total += allowance(on: d) ?? before
            d = d.adding(days: 1)
        }
        return total
    }

    /// The plan's total for a calendar year, for Trends: what was actually drunk before the plan
    /// started, then what the plan allows (future weeks assume each one comes in on plan).
    public func yearTotal(_ year: Int, totals: DayTotals) -> Double {
        var total = 0.0
        var d = Day(year: year, month: 1, day: 1)
        while d.year == year {
            total += d < plan.start ? totals[d] : (allowance(on: d) ?? 0)
            d = d.adding(days: 1)
        }
        return total
    }

    // MARK: Step plans: where you are

    public struct Progress: Equatable, Sendable {
        /// 1-based step number and the number of steps.
        public let step: Int
        public let of: Int
        /// The weekly amount and dry days of the step in effect.
        public let weekly: Double
        public let dryDays: Int
        /// The next step and when it starts if this week comes in at or under plan.
        public let next: StagedPlan.Step?
        public let nextStart: Day?
        public let done: Bool
    }

    public var progress: Progress? {
        guard case .steps(let p) = plan else { return nil }
        let steps = p.steps
        guard !steps.isEmpty else { return nil }
        let cw = today >= p.start ? p.start.days(to: today) / 7 : 0
        let pw = planWeek(calendarWeek: cw)
        let planDay = p.start.adding(days: pw * 7)
        let index = steps.lastIndex { $0.start <= planDay } ?? 0
        let wk = p.week(at: pw)
        let next = index + 1 < steps.count ? steps[index + 1] : nil
        let nextStart = next.map { n -> Day in
            let weeksAway = p.start.days(to: n.start) / 7 - pw
            return p.start.adding(days: (cw + weeksAway) * 7)
        }
        return Progress(step: index + 1, of: steps.count, weekly: wk.reduce(0, +), dryDays: wk.filter { $0 == 0 }.count,
                        next: next, nextStart: nextStart, done: next == nil)
    }
}

extension StagedPlan {
    /// What the plan allows on `day` if plan week `pw` is in effect.
    public func allowance(planWeek pw: Int, on day: Day) -> Double {
        let m = Occasion.multiplier(on: day, in: occasions)
        return week(at: pw)[day.mondayIndex] * (1 + (m - 1) * occasionKeep)
    }
}

/// What Today shows when there's a plan: the last 7 days and the time since the start, each against
/// what the plan allowed (as it played out), dry days kept, and each finished week for the staircase.
public struct PlanToday: Sendable {
    public let tracker: PlanTracker
    public let last7: PlanSummary.Window
    /// Dry days among the six finished days of the last 7 (today isn't over yet).
    public let dryKept: Int
    /// Dry days the plan asks for in the last 7 days.
    public let dryPlanned: Int
    public let sinceStart: PlanSummary.Window
    /// Each finished week since the start: what was drunk and what the plan allowed.
    public let weeks: [(start: Day, amount: Double, plan: Double)]

    public init(plan: DrinkingPlan, totals: DayTotals, today: Day) {
        let tracker = PlanTracker(plan: plan, totals: totals, today: today)
        self.tracker = tracker
        let from = today.adding(days: -6)
        let before = plan.now.total / 7
        last7 = PlanSummary.Window(amount: totals.sum(from: from, through: today),
                                   plan: tracker.allowance(from: from, through: today, before: before))
        dryKept = (0..<6).filter { totals[from.adding(days: $0)] == 0 }.count
        dryPlanned = (0..<7).filter { tracker.isPlannedDry(on: from.adding(days: $0)) }.count
        let start = plan.start
        sinceStart = PlanSummary.Window(amount: today >= start ? totals.sum(from: start, through: today) : 0,
                                        plan: today >= start ? tracker.allowance(from: start, through: today, before: 0) : 0)
        var weeks: [(Day, Double, Double)] = []
        var s = start
        while s.adding(days: 6) < today {
            let e = s.adding(days: 6)
            weeks.append((s, totals.sum(from: s, through: e), tracker.allowance(from: s, through: e, before: 0)))
            s = s.adding(days: 7)
        }
        self.weeks = weeks
    }

    /// "4.6 under plan" / "1.2 over plan", by the displayed amounts.
    public var sinceNote: String {
        let diff = Format.shown(sinceStart.plan) - Format.shown(sinceStart.amount)
        return diff >= 0 ? "\(Format.amount(diff)) under plan" : "\(Format.amount(-diff)) over plan"
    }
}
