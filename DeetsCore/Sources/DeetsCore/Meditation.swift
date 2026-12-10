import Foundation

/// One meditation, as Apple Health has it (a Mindful Minutes sample): when it started and ended,
/// and which app wrote it ("TM").
public struct MeditationSession: Hashable, Codable, Sendable {
    public let start: Date
    public let end: Date
    public let source: String

    public init(start: Date, end: Date, source: String) {
        self.start = start
        self.end = max(start, end)
        self.source = source
    }

    public var minutes: Double { end.timeIntervalSince(start) / 60 }
}

/// Sessions by the day they started on. Sessions that overlap in time (the same meditation saved
/// twice, say by TM and again by an import of past sessions) count once.
public struct MeditationDays: Sendable {
    public let byDay: [Day: [MeditationSession]]

    public init(sessions: [MeditationSession], calendar: Calendar = .current) {
        var merged: [MeditationSession] = []
        for s in sessions.sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, s.start < last.end {
                let sources = last.source == s.source || s.source.isEmpty ? last.source
                    : last.source.isEmpty ? s.source : "\(last.source), \(s.source)"
                merged[merged.count - 1] = MeditationSession(start: last.start, end: max(last.end, s.end), source: sources)
            } else {
                merged.append(s)
            }
        }
        byDay = Dictionary(grouping: merged) { Day($0.start, calendar: calendar) }
    }

    public func sessions(on day: Day) -> [MeditationSession] { byDay[day] ?? [] }
    public func count(on day: Day) -> Int { byDay[day]?.count ?? 0 }
    public func minutes(on day: Day) -> Double { sessions(on: day).reduce(0) { $0 + $1.minutes } }
    public var firstDay: Day? { byDay.keys.min() }
    public var isEmpty: Bool { byDay.isEmpty }

    /// Sessions (or minutes) from `from` through `through`, both included.
    public func total(_ measure: MeditationGoal.Measure, from: Day, through: Day) -> Double {
        byDay.reduce(0) { sum, item in
            guard item.key >= from && item.key <= through else { return sum }
            return sum + (measure == .sessions ? Double(item.value.count) : item.value.reduce(0) { $0 + $1.minutes })
        }
    }
}

/// A year of meditation: how many sessions, how many days twice, once or missed, and the streaks.
///
/// Missed days are finished days (not today) from whichever is later, January 1 or the first
/// session ever, so the time before someone started isn't counted against them.
public struct MeditationYear: Sendable {
    public let year: Int
    public let sessions: Int
    public let minutes: Double
    /// Finished days with two or more sessions, exactly one, and none.
    public let twiceDays: Int
    public let onceDays: Int
    public let missedDays: Int
    /// Days in a row with a session, up to today (or yesterday, while today has none yet).
    public let streak: Int
    /// Days in a row with two or more, counted the same way.
    public let twiceStreak: Int
    /// Sessions in each month, January first.
    public let monthSessions: [Int]

    public init(days: MeditationDays, year: Int, today: Day) {
        self.year = year
        let jan1 = Day(year: year, month: 1, day: 1)
        let last = min(today, Day(year: year, month: 12, day: 31))
        var sessions = 0, minutes = 0.0, twice = 0, once = 0, missed = 0
        var months = Array(repeating: 0, count: 12)
        let from = max(jan1, days.firstDay ?? today)
        if last >= jan1 {
            var day = jan1
            while day <= last {
                let n = days.count(on: day)
                sessions += n
                minutes += days.minutes(on: day)
                months[day.month - 1] += n
                if day < today {
                    if n >= 2 { twice += 1 } else if n == 1 { once += 1 } else if day >= from { missed += 1 }
                }
                day = day.adding(days: 1)
            }
        }
        self.sessions = sessions
        self.minutes = minutes
        twiceDays = twice
        onceDays = once
        missedDays = missed
        monthSessions = months
        streak = MeditationYear.run(days, today: today, atLeast: 1)
        twiceStreak = MeditationYear.run(days, today: today, atLeast: 2)
    }

    static func run(_ days: MeditationDays, today: Day, atLeast n: Int) -> Int {
        var day = days.count(on: today) >= n ? today : today.adding(days: -1)
        var run = 0
        while days.count(on: day) >= n {
            run += 1
            day = day.adding(days: -1)
        }
        return run
    }
}

/// A simple meditation goal: so many sessions (or minutes) a month (or a year).
public struct MeditationGoal: Codable, Hashable, Sendable {
    public enum Measure: String, Codable, CaseIterable, Sendable { case sessions, minutes }
    public enum Period: String, Codable, CaseIterable, Sendable { case month, year }

    public var measure: Measure
    public var period: Period
    public var amount: Double

    public init(measure: Measure, period: Period, amount: Double) {
        self.measure = measure
        self.period = period
        self.amount = max(0, amount)
    }

    /// How far one tap of − or + moves the goal.
    public var step: Double {
        switch (measure, period) {
        case (.sessions, .month): return 1
        case (.sessions, .year): return 10
        case (.minutes, .month): return 30
        case (.minutes, .year): return 300
        }
    }

    public mutating func stepAmount(up: Bool) {
        let s = step
        let snapped = up ? (amount / s + 1e-9).rounded(.down) * s + s : (amount / s - 1e-9).rounded(.up) * s - s
        amount = max(s, snapped)
    }

    /// "60 sessions a month", "240 hours a year" (whole hours from 600 minutes up).
    public var title: String { "\(MeditationGoal.amountText(amount, measure)) a \(period.rawValue)" }

    public static func amountText(_ value: Double, _ measure: Measure) -> String {
        switch measure {
        case .sessions:
            let n = Int(value.rounded())
            return "\(Format.grouped(n)) session\(n == 1 ? "" : "s")"
        case .minutes:
            if value >= 600 { return "\(Format.whole(value / 60)) hours" }
            let n = Int(value.rounded())
            return "\(Format.grouped(n)) min"
        }
    }

    /// The month or year that holds `today`.
    public func window(today: Day) -> (start: Day, end: Day) {
        switch period {
        case .month:
            let start = Day(year: today.year, month: today.month, day: 1)
            let next = today.month == 12 ? Day(year: today.year + 1, month: 1, day: 1)
                : Day(year: today.year, month: today.month + 1, day: 1)
            return (start, next.adding(days: -1))
        case .year:
            return (Day(year: today.year, month: 1, day: 1), Day(year: today.year, month: 12, day: 31))
        }
    }

    public struct Progress: Equatable, Sendable {
        /// Done so far this month or year, today included.
        public let done: Double
        public let goal: Double
        /// Where an even pace would have you as today starts, so the morning isn't "behind" yet.
        public let expected: Double
        /// Days left after today.
        public let daysLeft: Int

        /// Ahead (positive) or behind (negative) an even pace.
        public var ahead: Double { done - expected }
        public var fraction: Double { goal > 0 ? min(1, done / goal) : 0 }
        public var expectedFraction: Double { goal > 0 ? min(1, expected / goal) : 0 }
    }

    public func progress(_ days: MeditationDays, today: Day) -> Progress {
        let (start, end) = window(today: today)
        let length = Double(start.days(to: end) + 1)
        let elapsed = Double(start.days(to: today))
        return Progress(done: days.total(measure, from: start, through: today), goal: amount,
                        expected: amount * elapsed / length, daysLeft: today.days(to: end))
    }

    /// "12 sessions ahead", "40 min behind", "Right on pace". Within half a step of even counts as on pace.
    public func paceText(_ p: Progress) -> String {
        if p.done >= amount { return "Goal reached" }
        let gap = p.ahead
        let slack = measure == .sessions ? 0.5 : 5
        if abs(gap) < slack { return "Right on pace" }
        return "\(MeditationGoal.amountText(abs(gap), measure)) \(gap > 0 ? "ahead" : "behind")"
    }

    /// A first goal from the last 90 days (or what there is of them), rounded to the step, so the
    /// suggestion matches what they already do. Twice a day for 20 minutes when there's nothing yet.
    public static func suggested(measure: Measure, period: Period, days: MeditationDays, today: Day) -> MeditationGoal {
        let base = MeditationGoal(measure: measure, period: period, amount: 0)
        let first = days.firstDay ?? today
        let span = max(1, min(90, first.days(to: today)))
        let from = today.adding(days: -span)
        let done = days.total(measure, from: from, through: today.adding(days: -1))
        var perDay = done / Double(span)
        if days.isEmpty || done == 0 { perDay = measure == .sessions ? 2 : 40 }
        let (start, end) = base.window(today: today)
        let length = Double(start.days(to: end) + 1)
        let raw = perDay * length
        let s = base.step
        return MeditationGoal(measure: measure, period: period, amount: max(s, (raw / s).rounded() * s))
    }
}
