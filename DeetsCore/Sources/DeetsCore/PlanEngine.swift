import Foundation

// The plans people make at first launch (or later from Settings): either a step-by-step change
// or a set of rules. Both answer the same two questions for any day: how much the plan allows,
// and whether it's meant to be dry. Everything here is pure and tested on Linux.

extension Day {
    /// 0 = Monday … 6 = Sunday.
    public var mondayIndex: Int { (weekday + 5) % 7 }
}

/// A typical week of drinking, Monday first, in standard drinks per day.
///
/// Each weekday has how often it's a drinking day (`often`, 0–1 of weeks) and what they have when
/// it is (`amounts`). `days` is the two together: the average for that weekday, which is what adds up
/// to the weekly total. Weeks read from answers drink on their days every week (`often` 1); weeks
/// from logged history keep the real numbers, so "4 every other Saturday" isn't flattened into
/// "2 every Saturday" and the biggest day is a real day.
public struct TypicalWeek: Codable, Equatable, Sendable {
    /// Average standard drinks for each weekday (how often × how much).
    public var days: [Double]
    /// How often each weekday is a drinking day: 1 every week, 0.5 every other week, 0 never.
    public var often: [Double]

    /// A week they drink the same every week (how often is 1 on every drinking day).
    public init(_ days: [Double]) {
        let d = TypicalWeek.seven(days).map { max(0, $0) }
        self.init(days: d, often: d.map { $0 > 0 ? 1 : 0 })
    }

    /// A week from what they have on a drinking day and how often each weekday is one.
    public init(amounts: [Double], often: [Double]) {
        let a = TypicalWeek.seven(amounts).map { max(0, $0) }
        let o = TypicalWeek.seven(often).map { min(1, max(0, $0)) }
        self.init(days: (0..<7).map { a[$0] * o[$0] }, often: o)
    }

    init(days: [Double], often: [Double]?) {
        let d = TypicalWeek.seven(days).map { max(0, $0) }
        self.days = d
        self.often = often.map { o in TypicalWeek.seven(o).enumerated().map { i, v in d[i] > 0 ? min(1, max(0.0001, v)) : 0 } }
            ?? d.map { $0 > 0 ? 1 : 0 }
    }

    private static func seven(_ values: [Double]) -> [Double] {
        var v = Array(values.prefix(7))
        while v.count < 7 { v.append(0) }
        return v
    }

    enum CodingKeys: String, CodingKey { case days, often }

    /// Plans saved before `often` existed read as drinking every week on their drinking days.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(days: try c.decode([Double].self, forKey: .days), often: try c.decodeIfPresent([Double].self, forKey: .often))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(days, forKey: .days)
        try c.encode(often, forKey: .often)
    }

    /// What they have on a drinking day, for each weekday (0 on days they don't drink).
    public var amounts: [Double] { (0..<7).map { often[$0] > 0 ? days[$0] / often[$0] : 0 } }
    public var total: Double { days.reduce(0, +) }
    /// Their biggest usual day: the most they have on a drinking day.
    public var biggest: Double { amounts.max() ?? 0 }
    public var dryDays: Int { days.filter { $0 == 0 }.count }
    /// An average drinking day: what a day they don't drink on today counts as if a plan opens it up.
    public var averageDrinkingDay: Double {
        let n = days.filter { $0 > 0 }.count
        return n == 0 ? 0 : total / Double(n)
    }
    /// What they have on an average drinking day (weighted by how often).
    var averageDrinkingAmount: Double {
        let o = often.reduce(0, +)
        return o == 0 ? 0 : total / o
    }

    /// A weekday's drinking day and how often it comes, with a day they don't drink on today
    /// counting as an average drinking day.
    func dayShape(_ i: Int) -> (amount: Double, often: Double) {
        if days[i] > 0 { return (amounts[i], often[i]) }
        let amount = averageDrinkingAmount
        return (amount, amount > 0 ? min(1, averageDrinkingDay / amount) : 0)
    }

    /// Their real week from logged history: the last 13 weeks before `today`, by weekday.
    ///
    /// A weekday they drink on at least one week in three is a drinking day, at what they usually
    /// have when they do, and as often as they do; the others are dry. How often is then nudged up
    /// so the week adds up to what they really drank on average (the odd drink on other days).
    /// Nil when the history doesn't reach back at least four weeks.
    public static func fromHistory(_ totals: DayTotals, today: Day, days: Int = 91) -> TypicalWeek? {
        guard let first = totals.firstDay, first.days(to: today) >= 28 else { return nil }
        let span = min(days, first.days(to: today))
        var sums = Array(repeating: 0.0, count: 7)
        var counts = Array(repeating: 0, count: 7)
        var drank = Array(repeating: 0, count: 7)
        for i in 1...span {
            let d = today.adding(days: -i)
            sums[d.mondayIndex] += totals[d]
            counts[d.mondayIndex] += 1
            if totals[d] > 0 { drank[d.mondayIndex] += 1 }
        }
        // Each weekday's average, added up: right even when the history isn't a whole number of weeks.
        let weekly = (0..<7).reduce(0.0) { $0 + (counts[$1] == 0 ? 0 : sums[$1] / Double(counts[$1])) }
        guard weekly > 0 else { return TypicalWeek(Array(repeating: 0, count: 7)) }
        var amounts = Array(repeating: 0.0, count: 7)
        var often = Array(repeating: 0.0, count: 7)
        for i in 0..<7 where counts[i] > 0 && drank[i] > 0 && Double(drank[i]) / Double(counts[i]) >= 1.0 / 3 {
            amounts[i] = sums[i] / Double(drank[i])
            often[i] = Double(drank[i]) / Double(counts[i])
        }
        if often.allSatisfy({ $0 == 0 }), let i = (0..<7).max(by: { sums[$0] < sums[$1] }), drank[i] > 0 {
            // Drinks now and then: the weekday they drink on most carries the week.
            amounts[i] = sums[i] / Double(drank[i])
            often[i] = Double(drank[i]) / Double(counts[i])
        }
        // Make up the odd drinks on other days: more often first (up to every week), then more.
        let kept = (0..<7).reduce(0.0) { $0 + amounts[$1] * often[$1] }
        if kept > 0 && kept < weekly {
            let k = weekly / kept
            often = often.map { min(1, $0 * k) }
            let now = (0..<7).reduce(0.0) { $0 + amounts[$1] * often[$1] }
            if now < weekly - 1e-9 { amounts = amounts.map { $0 * weekly / now } }
        }
        return TypicalWeek(amounts: amounts, often: often)
    }

    static let maxScale = 20.0
    /// Which days go dry first when adding dry days: midweek, then the start of the week, then the weekend.
    static let midweekFirst = [2, 0, 3, 1, 6, 5, 4]

    /// Which days are dry for a given count: today's dry days first, then midweek.
    func dryDaySet(_ count: Int) -> Set<Int> {
        let order = (0..<7).filter { days[$0] == 0 } + TypicalWeek.midweekFirst.filter { days[$0] > 0 }
        return Set(order.prefix(max(0, count)))
    }

    /// This week with `dryDays` dry days, every drinking day times `scale`, and no drinking day over
    /// `cap` (the cap trims what they have on the day, as often as the day comes). A day they don't
    /// drink on today that opens up counts as an average drinking day.
    public func shaped(dryDays: Int, cap: Double = .infinity, scale: Double) -> [Double] {
        let dry = dryDaySet(dryDays)
        return (0..<7).map { i in
            guard !dry.contains(i) else { return 0 }
            let d = dayShape(i)
            return d.often * min(d.amount * scale, cap)
        }
    }

    /// The scale that makes the shaped week add up to `target` (halving the interval; the total only
    /// grows with scale). When the dry days and cap can't hold that much, the smallest scale that
    /// fills the room, so a looser cap later gives back only what it held back.
    public func scale(toTotal target: Double, dryDays: Int, cap: Double = .infinity) -> Double {
        let total = { (s: Double) in self.shaped(dryDays: dryDays, cap: cap, scale: s).reduce(0, +) }
        let goal = min(target, total(TypicalWeek.maxScale) - 1e-9)
        var lo = 0.0, hi = TypicalWeek.maxScale
        for _ in 0..<60 {
            let mid = (lo + hi) / 2
            if total(mid) < goal { lo = mid } else { hi = mid }
        }
        return hi
    }

    /// A week spread from a weekly total: Friday and Saturday carry a little more, Sunday is dry.
    public static func spread(weekly: Double) -> TypicalWeek {
        let weights: [Double] = [1, 1, 1, 1, 1.4, 1.4, 0]
        let sum = weights.reduce(0, +)
        return TypicalWeek(weights.map { weekly * $0 / sum })
    }
}

/// A time they tend to drink more: Christmas week, a lake trip, football Sundays.
public struct Occasion: Codable, Equatable, Hashable, Sendable {
    public var name: String
    public var from: Day
    public var to: Day
    /// How much more than a usual day, e.g. 1.7 for 70% more.
    public var multiplier: Double

    public init(name: String, from: Day, to: Day, multiplier: Double) {
        self.name = name
        self.from = from
        self.to = to
        self.multiplier = max(1, multiplier)
    }

    public func contains(_ day: Day) -> Bool { day >= from && day <= to }

    /// The biggest multiplier among the occasions covering `day` (1 when none do).
    public static func multiplier(on day: Day, in occasions: [Occasion]) -> Double {
        occasions.filter { $0.contains(day) }.map(\.multiplier).max() ?? 1
    }
}

/// How long a stage takes. The pace slider runs gentle (6 months) to quick (1 week).
public enum Pace {
    /// Weeks, by index: 1 week … 6 months.
    public static let spans = [1, 2, 3, 4, 6, 8, 10, 13, 17, 26]
    public static let spanNames = ["1 week", "2 weeks", "3 weeks", "1 month", "6 weeks", "2 months",
                                   "10 weeks", "3 months", "4 months", "6 months"]
    public static let words = ["Quick", "Quick", "Brisk", "Steady", "Steady", "Easy", "Easy", "Easy", "Gentle", "Gentle"]
    /// The default stage: a month.
    public static let defaultIndex = 3
    /// The quickest stage allowed before they've talked to a doctor about withdrawal: a month.
    public static let gentleMinimumIndex = 3
}

extension Double {
    /// The next half drink up or down from the number as shown (to one decimal): 1.9 → 2 or 1.5,
    /// 2 → 2.5 or 1.5, and 4.47 (shown as 4.5) → 5 or 4. Never below zero.
    public func nextHalf(up: Bool) -> Double {
        let shown = (self * 10).rounded() / 10
        return up ? ((shown * 2 + 0.001).rounded(.down) + 1) / 2 : Swift.max(0, ((shown * 2 - 0.001).rounded(.up) - 1) / 2)
    }
}

// MARK: - Step by step

/// One change at a time: dry days first, then the biggest day, then the weekly amount.
///
/// - The goal is the week they'll have at the end. Dry days take whole days out (days they keep dry
///   today first, then midweek); the biggest-day limit trims big days; `scale` is "less on drinking
///   days". Nothing moves onto other days, so more dry days or a lower limit only ever mean less.
/// - Each stage has its own length (a pace). The plan is the stages added up, so every pace moves
///   the end date. A stage whose goal is where they are today still keeps its time and holds steady.
/// - Within a stage the change starts right away and steps evenly: dry days one at a time, the
///   others every two weeks (weekly in stages shorter than a month).
/// - Special occasions keep their bump in the plan, scaled by `occasionKeep` (1 = as usual).
public struct StagedPlan: Codable, Equatable, Sendable {
    public var start: Day
    public var now: TypicalWeek
    public var occasions: [Occasion]
    public var dryGoal: Int
    public var biggestGoal: Double
    public var scale: Double
    /// Pace index for each stage, in order: dry days, biggest day, drinks a week.
    public var paces: [Int]
    public var occasionKeep: Double
    /// True after a yes to the safety question: no stage quicker than a month.
    public var gentleOnly: Bool

    public init(start: Day, now: TypicalWeek, occasions: [Occasion] = [], dryGoal: Int, biggestGoal: Double,
                weeklyGoal: Double, paces: [Int] = [Pace.defaultIndex, Pace.defaultIndex, Pace.defaultIndex],
                occasionKeep: Double = 1, gentleOnly: Bool = false) {
        self.start = start
        self.now = now
        self.occasions = occasions
        self.dryGoal = min(7, max(0, dryGoal))
        self.biggestGoal = max(0, biggestGoal)
        self.paces = paces
        self.occasionKeep = min(1, max(0, occasionKeep))
        self.gentleOnly = gentleOnly
        self.scale = 1
        self.scale = scaleFor(weeklyTotal: weeklyGoal)
    }

    static let maxScale = TypicalWeek.maxScale
    static let midweekFirst = TypicalWeek.midweekFirst

    public func week(dryDays: Int, cap: Double, scale: Double) -> [Double] {
        now.shaped(dryDays: dryDays, cap: cap, scale: scale)
    }

    public var goalWeek: [Double] { week(dryDays: dryGoal, cap: biggestGoal, scale: scale) }
    public var goalTotal: Double { goalWeek.reduce(0, +) }

    /// The most a week can hold with the current dry days and limit.
    public var roomLeft: Double { week(dryDays: dryGoal, cap: biggestGoal, scale: StagedPlan.maxScale).reduce(0, +) }

    /// The scale that gives a weekly total (halving the interval; the total only grows with scale).
    /// When the dry days and limit can't hold that much, the smallest scale that fills the room, so a
    /// looser limit later gives back only the drinks it was holding back.
    public func scaleFor(weeklyTotal target: Double, dryDays: Int? = nil, cap: Double? = nil) -> Double {
        now.scale(toTotal: target, dryDays: dryDays ?? dryGoal, cap: cap ?? biggestGoal)
    }

    // MARK: Goal buttons

    public var canAddDryDay: Bool { dryGoal < 7 }
    public var canRemoveDryDay: Bool { dryGoal > 0 }
    /// No fixed limits: the biggest day and the weekly amount can go above today, in half drinks.
    /// Only the weekly + stops, when dry days and the limit leave no more room (with a note saying so).
    public var canRaiseBiggest: Bool { true }
    public var canLowerBiggest: Bool { biggestGoal > 0 }
    public var canAddWeekly: Bool { roomLeft > goalTotal + 0.05 }
    public var canRemoveWeekly: Bool { goalTotal > 0.05 }

    public mutating func addWeekly(_ delta: Double) {
        scale = scaleFor(weeklyTotal: max(0, goalTotal + delta))
    }

    /// Half a drink up or down, onto the half-drink grid (13.9 → 13.5 or 14).
    public mutating func stepBiggest(up: Bool) { biggestGoal = biggestGoal.nextHalf(up: up) }
    public mutating func stepWeekly(up: Bool) { scale = scaleFor(weeklyTotal: goalTotal.nextHalf(up: up)) }

    /// A note when dry days and the limit cap the weekly amount, so the + button isn't a mystery.
    public var limitNote: String? {
        guard roomLeft <= goalTotal + 0.05 else { return nil }
        let days = dryGoal == 1 ? "1 dry day" : "\(dryGoal) dry days"
        return "With \(days) and no day over \(Format.plain(biggestGoal)), a week can’t go above \(Format.amount(roomLeft)). For more room, raise the biggest day or take away a dry day."
    }

    // MARK: Timeline

    public struct Stage: Equatable, Sendable {
        public let startWeek: Int
        public let weeks: Int
        public let steps: Int
        public let changes: Bool
    }

    public var effectivePaces: [Int] {
        paces.map { max(gentleOnly ? Pace.gentleMinimumIndex : 0, min(Pace.spans.count - 1, $0)) }
    }

    public var stages: [Stage] {
        var t = 0
        let p = effectivePaces
        let changes = [dryGoal != now.dryDays, biggestGoal < now.biggest - 0.05, abs(scale - 1) > 0.001]
        return (0..<3).map { i in
            let weeks = Pace.spans[p[i]]
            let steps = i == 0 ? abs(dryGoal - now.dryDays) : max(1, Int((Double(weeks) / Double(weeks >= 4 ? 2 : 1)).rounded()))
            defer { t += weeks }
            return Stage(startWeek: t, weeks: weeks, steps: steps, changes: changes[i])
        }
    }

    public var totalWeeks: Int { stages.reduce(0) { $0 + $1.weeks } }
    public var endDay: Day { start.adding(days: totalWeeks * 7) }

    /// How far along a stage is in week `w`: 0 before it starts, 1 once its last step is taken.
    func progress(_ s: Stage, week w: Int) -> Double {
        if s.steps == 0 { return 1 }
        if w < s.startWeek { return 0 }
        let k = min(s.steps, Int(Double((w - s.startWeek) * s.steps) / Double(s.weeks)) + 1)
        return Double(k) / Double(s.steps)
    }

    /// The planned week, `w` weeks after the start (the goal week once the plan is over).
    public func week(at w: Int) -> [Double] {
        let st = stages
        let pd = progress(st[0], week: w), pb = progress(st[1], week: w), pw = progress(st[2], week: w)
        let dry = now.dryDays + Int((Double(dryGoal - now.dryDays) * pd).rounded())
        return week(dryDays: dry, cap: now.biggest + (biggestGoal - now.biggest) * pb, scale: 1 + (scale - 1) * pw)
    }

    /// What the plan allows on a day (nil before it starts). Occasions keep part of their bump.
    public func allowance(on day: Day) -> Double? {
        guard day >= start else { return nil }
        let w = start.days(to: day) / 7
        let base = week(at: w)[day.mondayIndex]
        let m = Occasion.multiplier(on: day, in: occasions)
        return base * (1 + (m - 1) * occasionKeep)
    }

    /// What today's pace means for a day: their typical week, with the usual occasion bumps.
    public func usual(on day: Day) -> Double {
        now.days[day.mondayIndex] * Occasion.multiplier(on: day, in: occasions)
    }

    public func isPlannedDry(on day: Day) -> Bool {
        guard day >= start else { return false }
        return week(at: start.days(to: day) / 7)[day.mondayIndex] == 0
    }

    /// Dry days a week the plan asks for in the week containing `day`.
    public func dryDaysPlanned(weekOf day: Day) -> Int {
        guard day >= start else { return now.dryDays }
        return week(at: start.days(to: day) / 7).filter { $0 == 0 }.count
    }

    /// Plan and today's-pace totals from the start through the end date.
    public var totals: (plan: Double, pace: Double) {
        var plan = 0.0, pace = 0.0
        var d = start
        while d < endDay {
            plan += allowance(on: d) ?? 0
            pace += usual(on: d)
            d = d.adding(days: 1)
        }
        return (plan, pace)
    }

    public struct Step: Equatable, Sendable {
        public let start: Day
        public let weekly: Double
        public let dryDays: Int
        public let biggest: Double
    }

    /// Every change in the planned week, in order.
    public var steps: [Step] {
        var out: [Step] = []
        var last = ""
        for w in 0...totalWeeks {
            let wk = week(at: w)
            let key = "\(Format.amount(wk.reduce(0, +)))|\(wk.filter { $0 == 0 }.count)|\(Format.amount(wk.max() ?? 0))"
            if key != last {
                out.append(Step(start: start.adding(days: w * 7), weekly: wk.reduce(0, +), dryDays: wk.filter { $0 == 0 }.count, biggest: wk.max() ?? 0))
                last = key
            }
        }
        return out
    }
}

// MARK: - Rules

/// A dry stretch from a custom rule, like Lent.
public struct DryStretch: Codable, Equatable, Hashable, Sendable {
    public var name: String
    public var from: Day
    public var to: Day
    public init(name: String, from: Day, to: Day) {
        self.name = name
        self.from = from
        self.to = to
    }
}

/// A rule the calendar can't show, and how it's kept track of.
public struct HabitRule: Codable, Equatable, Hashable, Sendable {
    public enum Tracking: String, Codable, Sendable {
        /// Checked against the times drinks are logged.
        case logTimes
        /// A quick yes or no in the bedtime check-in.
        case checkIn
    }
    public var text: String
    public var tracking: Tracking

    public init(text: String, tracking: Tracking) {
        self.text = text
        self.tracking = tracking
    }

    public var howTracked: String {
        switch tracking {
        case .logTimes: return "Checked from the times you log"
        case .checkIn: return "A quick yes or no in your bedtime check-in"
        }
    }
}

/// Clear lines to live by: dry weekdays, dry weeks each month, dry months, dry stretches and a
/// daily limit. Only the rules decide which days are dry; a day the rules leave open counts as a
/// usual day for them (their average drinking day if they don't drink on it today).
public struct RulesPlan: Codable, Equatable, Sendable {
    public var start: Day
    public var now: TypicalWeek
    public var occasions: [Occasion]
    /// 0 = Monday … 6 = Sunday.
    public var dryWeekdays: Set<Int>
    /// 0 none, 1 the first full week, 2 the first and third full weeks.
    public var dryWeeksPerMonth: Int
    /// 1 = January … 12 = December.
    public var dryMonths: Set<Int>
    public var stretches: [DryStretch]
    public var dailyLimit: Double?
    public var occasionsBend: Bool
    public var habits: [HabitRule]

    public init(start: Day, now: TypicalWeek, occasions: [Occasion] = [], dryWeekdays: Set<Int>, dryWeeksPerMonth: Int,
                dryMonths: Set<Int>, stretches: [DryStretch] = [], dailyLimit: Double? = nil, occasionsBend: Bool = true,
                habits: [HabitRule] = []) {
        self.start = start
        self.now = now
        self.occasions = occasions
        self.dryWeekdays = dryWeekdays
        self.dryWeeksPerMonth = min(2, max(0, dryWeeksPerMonth))
        self.dryMonths = dryMonths
        self.stretches = stretches
        self.dailyLimit = dailyLimit
        self.occasionsBend = occasionsBend
        self.habits = habits
    }

    /// Monday that starts the month's first full week (the first Monday on or after the 1st).
    static func firstFullWeek(year: Int, month: Int) -> Day {
        let first = Day(year: year, month: month, day: 1)
        return first.adding(days: (7 - first.mondayIndex) % 7)
    }

    /// Whether the rules make `day` dry (before any occasion bends them).
    public func ruleSaysDry(_ day: Day) -> Bool {
        if dryWeekdays.contains(day.mondayIndex) || dryMonths.contains(day.month) { return true }
        if stretches.contains(where: { day >= $0.from && day <= $0.to }) { return true }
        if dryWeeksPerMonth > 0 {
            let first = RulesPlan.firstFullWeek(year: day.year, month: day.month)
            for k in 0..<dryWeeksPerMonth {
                let s = first.adding(days: 14 * k)
                if day >= s && day < s.adding(days: 7) { return true }
            }
        }
        return false
    }

    /// Whether a special occasion bends the rules on `day`: only on days they'd drink on anyway.
    func isBent(_ day: Day) -> Bool {
        occasionsBend && now.days[day.mondayIndex] > 0 && occasions.contains(where: { $0.contains(day) })
    }

    public func isPlannedDry(on day: Day) -> Bool {
        guard day >= start else { return false }
        return ruleSaysDry(day) && !isBent(day)
    }

    /// What the rules allow on a day. A day an occasion bends is as usual for that occasion, never
    /// more; a day the rules leave open that they don't drink on today counts as an average drinking day.
    public func allowance(on day: Day) -> Double? {
        guard day >= start else { return nil }
        if isPlannedDry(on: day) { return 0 }
        let m = Occasion.multiplier(on: day, in: occasions)
        let wd = day.mondayIndex
        // The limit trims what they have on a drinking day, as often as that day comes.
        let limit = dailyLimit ?? .infinity
        if ruleSaysDry(day) { return now.often[wd] * min(now.amounts[wd] * m, limit) }
        let d = now.dayShape(wd)
        return d.often * min(d.amount * m, limit)
    }

    public func usual(on day: Day) -> Double {
        now.days[day.mondayIndex] * Occasion.multiplier(on: day, in: occasions)
    }

    /// Totals for the year from the start: drinks on the rules, at today's pace, and dry days.
    public var yearTotals: (plan: Double, pace: Double, dryDays: Int, dryNow: Int) {
        var plan = 0.0, pace = 0.0, dry = 0, dryNow = 0
        for i in 0..<365 {
            let d = start.adding(days: i)
            plan += allowance(on: d) ?? 0
            pace += usual(on: d)
            if isPlannedDry(on: d) { dry += 1 }
            if now.days[d.mondayIndex] == 0 { dryNow += 1 }
        }
        return (plan, pace, dry, dryNow)
    }
}

// MARK: - Maintain

/// No change: their usual week is the line to stay at or under. It starts as our best guess (from
/// their history or their answers) and they correct it: drinks a week in half drinks, dry days one
/// at a time. Special occasions keep their usual bump.
public struct SteadyPlan: Codable, Equatable, Sendable {
    public var start: Day
    /// The week we guessed.
    public var guess: TypicalWeek
    public var occasions: [Occasion]
    public var dryDays: Int
    public var scale: Double

    public init(start: Day, guess: TypicalWeek, occasions: [Occasion] = []) {
        self.start = start
        self.guess = guess
        self.occasions = occasions
        self.dryDays = guess.dryDays
        self.scale = 1
    }

    /// Their usual week, as corrected.
    public var week: [Double] { guess.shaped(dryDays: dryDays, scale: scale) }
    public var usual: TypicalWeek { TypicalWeek(week) }
    public var weekly: Double { week.reduce(0, +) }

    public var canAddDryDay: Bool { dryDays < 7 }
    public var canRemoveDryDay: Bool { dryDays > 0 }
    public var canAddWeekly: Bool { guess.shaped(dryDays: dryDays, scale: TypicalWeek.maxScale).reduce(0, +) > weekly + 0.05 }
    public var canRemoveWeekly: Bool { weekly > 0.05 }
    public mutating func stepWeekly(up: Bool) { scale = guess.scale(toTotal: weekly.nextHalf(up: up), dryDays: dryDays) }

    public func allowance(on day: Day) -> Double? {
        guard day >= start else { return nil }
        return week[day.mondayIndex] * Occasion.multiplier(on: day, in: occasions)
    }

    public func isPlannedDry(on day: Day) -> Bool { day >= start && week[day.mondayIndex] == 0 }

    /// The running total over `days` days from the start, day by day.
    public func runningTotal(days: Int) -> [Double] {
        var total = 0.0
        return (0..<max(0, days)).map { (i: Int) -> Double in
            total += allowance(on: start.adding(days: i)) ?? 0
            return total
        }
    }
}

// MARK: - Any kind

public enum DrinkingPlan: Codable, Equatable, Sendable {
    case steps(StagedPlan)
    case rules(RulesPlan)
    case steady(SteadyPlan)

    public var start: Day {
        switch self {
        case .steps(let p): return p.start
        case .rules(let p): return p.start
        case .steady(let p): return p.start
        }
    }

    public var now: TypicalWeek {
        switch self {
        case .steps(let p): return p.now
        case .rules(let p): return p.now
        case .steady(let p): return p.usual
        }
    }

    /// The times they drink more, from their answers.
    public var occasions: [Occasion] {
        switch self {
        case .steps(let p): return p.occasions
        case .rules(let p): return p.occasions
        case .steady(let p): return p.occasions
        }
    }

    /// Their usual week (with its occasion bumps) for the days before they started tracking: from the
    /// 13 weeks before today (or January 1, if that's earlier) up to their first log or the plan's
    /// start, whichever came first. Nil when tracking reaches back that far already.
    public func estimate(totals: DayTotals, today: Day) -> TrendSummary.Estimate? {
        let tracking = [totals.firstDay, start].compactMap { $0 }.min() ?? start
        let from = min(Day(year: today.year, month: 1, day: 1), today.adding(days: -91))
        guard tracking > from else { return nil }
        var pairs: [(Day, Double)] = []
        var d = from
        while d < tracking {
            pairs.append((d, now.days[d.mondayIndex] * Occasion.multiplier(on: d, in: occasions)))
            d = d.adding(days: 1)
        }
        return TrendSummary.Estimate(totals: DayTotals(pairs), before: tracking)
    }

    public func allowance(on day: Day) -> Double? {
        switch self {
        case .steps(let p): return p.allowance(on: day)
        case .rules(let p): return p.allowance(on: day)
        case .steady(let p): return p.allowance(on: day)
        }
    }

    public func isPlannedDry(on day: Day) -> Bool {
        switch self {
        case .steps(let p): return p.isPlannedDry(on: day)
        case .rules(let p): return p.isPlannedDry(on: day)
        case .steady(let p): return p.isPlannedDry(on: day)
        }
    }

    /// The plan's allowance over a range of days (days before the plan count at `before` per day).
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
}
