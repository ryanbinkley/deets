import Foundation

/// A strength workout from Apple Health: when it started, how long it was, and the effort rated
/// for it on the Apple Watch (1 to 10), if any.
public struct StrengthSession: Codable, Hashable, Sendable {
    public var start: Date
    public var minutes: Double
    public var effort: Double?

    public init(start: Date, minutes: Double, effort: Double? = nil) {
        self.start = start
        self.minutes = minutes
        self.effort = effort
    }

    public var end: Date { start.addingTimeInterval(minutes * 60) }
}

/// An effort score from Apple Health: the one you rate after a workout, or the Watch's estimate.
public struct EffortReading: Hashable, Sendable {
    public var start: Date
    public var end: Date
    public var value: Double
    /// Rated by you, rather than estimated by the Watch. A rating wins over an estimate.
    public var rated: Bool

    public init(start: Date, end: Date, value: Double, rated: Bool) {
        self.start = start
        self.end = end
        self.value = value
        self.rated = rated
    }
}

extension StrengthSession {
    /// Each workout with the effort score that belongs to it: the score whose time overlaps the
    /// workout's (give or take two minutes), or failing that, one saved within three hours after
    /// it ended (a rating made later). A rating beats the Watch's estimate.
    public static func withEfforts(_ sessions: [StrengthSession], _ efforts: [EffortReading]) -> [StrengthSession] {
        var out = sessions
        var rated = Array(repeating: false, count: out.count)
        let slack: TimeInterval = 120
        // Estimates first, so ratings written after them replace them.
        for e in efforts.sorted(by: { (a: EffortReading, b: EffortReading) -> Bool in !a.rated && b.rated }) {
            var best: Int?
            var bestOverlap: TimeInterval = -1
            for (i, s) in out.enumerated() {
                let overlap = min(e.end, s.end.addingTimeInterval(slack)).timeIntervalSince(max(e.start, s.start.addingTimeInterval(-slack)))
                if overlap >= 0 && overlap > bestOverlap {
                    best = i
                    bestOverlap = overlap
                }
            }
            if best == nil {
                var closest: TimeInterval = .infinity
                for (i, s) in out.enumerated() {
                    let after = e.start.timeIntervalSince(s.end)
                    if after >= 0 && after <= 3 * 3600 && after < closest {
                        best = i
                        closest = after
                    }
                }
            }
            guard let i = best, e.value > 0 else { continue }
            if rated[i] && !e.rated { continue }
            out[i].effort = min(10, max(1, e.value))
            rated[i] = rated[i] || e.rated
        }
        return out
    }
}

/// One day's activity: its steps, its highest heart rate, how many times it went over the plan's
/// heart rate, short rowing sprints that no reading over it already counted, and any strength
/// workouts.
public struct ActivityDay: Codable, Hashable, Sendable {
    public let day: Day
    public var steps: Double
    public var maxHeartRate: Double?
    public var timesOver: Int
    public var sprints: Int
    public var strength: [StrengthSession]

    public init(day: Day, steps: Double = 0, maxHeartRate: Double? = nil, timesOver: Int = 0, sprints: Int = 0,
                strength: [StrengthSession] = []) {
        self.day = day
        self.steps = steps
        self.maxHeartRate = maxHeartRate
        self.timesOver = timesOver
        self.sprints = sprints
        self.strength = strength
    }

    private enum CodingKeys: String, CodingKey {
        case day, steps, maxHeartRate, timesOver, sprints, strength
    }

    /// Days kept from before sprints were counted have none.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(Day.self, forKey: .day)
        steps = try c.decodeIfPresent(Double.self, forKey: .steps) ?? 0
        maxHeartRate = try c.decodeIfPresent(Double.self, forKey: .maxHeartRate)
        timesOver = try c.decodeIfPresent(Int.self, forKey: .timesOver) ?? 0
        sprints = try c.decodeIfPresent(Int.self, forKey: .sprints) ?? 0
        strength = try c.decodeIfPresent([StrengthSession].self, forKey: .strength) ?? []
    }

    /// The sprints the plans count this day: none once counting them has ended.
    public func countedSprints(_ plans: ActivityPlans) -> Int { plans.countsSprints(on: day) ? sprints : 0 }

    /// Times over the heart rate, with the day's counted sprints.
    public func times(_ plans: ActivityPlans) -> Int { timesOver + countedSprints(plans) }

    public var strengthMinutes: Double { strength.reduce(0) { $0 + $1.minutes } }

    /// The hardest rating among the day's strength workouts.
    public var effort: Double? { strength.compactMap(\.effort).max() }

    /// Days from what Apple Health gives: daily steps, each day's highest heart rate, the times over
    /// the plan's heart rate, and strength workouts (on the day they started). A day with none of
    /// these isn't kept.
    public static func build(steps: [Day: Double], maxHeartRate: [Day: Double], times: [Day: Int],
                             sprints: [Day: Int] = [:], sessions: [StrengthSession],
                             calendar: Calendar = .current) -> [ActivityDay] {
        var byDay: [Day: [StrengthSession]] = [:]
        for s in sessions { byDay[Day(s.start, calendar: calendar), default: []].append(s) }
        let keys = Set(steps.keys).union(maxHeartRate.keys).union(times.keys).union(sprints.keys).union(byDay.keys)
        return keys.sorted().compactMap { (day: Day) -> ActivityDay? in
            let d = ActivityDay(day: day, steps: steps[day] ?? 0, maxHeartRate: maxHeartRate[day],
                                timesOver: times[day] ?? 0, sprints: sprints[day] ?? 0,
                                strength: (byDay[day] ?? []).sorted { $0.start < $1.start })
            return d.steps > 0 || d.maxHeartRate != nil || d.timesOver > 0 || d.sprints > 0 || !d.strength.isEmpty ? d : nil
        }
    }
}

/// Times over the plan's heart rate. Every time it goes over counts once, however long it stays
/// there: readings over it less than `gap` apart (a minute) are the same time, so a reading that
/// dips and comes straight back, or a missed reading, doesn't count twice.
public enum HeartRateTimes {
    public static func count(_ readings: [Date], gap: TimeInterval = 60, calendar: Calendar = .current) -> [Day: Int] {
        var out: [Day: Int] = [:]
        var previous: Date?
        for r in readings.sorted() {
            if previous.map({ r.timeIntervalSince($0) > gap }) ?? true {
                out[Day(r, calendar: calendar), default: 0] += 1
            }
            previous = r
        }
        return out
    }

    /// Rowing workouts this short or shorter (two minutes) are sprints.
    public static let sprintLength: TimeInterval = 120

    /// Short rowing sprints, a day each, leaving out any with a reading over the heart rate during
    /// it (or within `gap` of it), since that reading already counted as a time.
    public static func sprints(_ workouts: [DateInterval], readings: [Date], gap: TimeInterval = 60,
                               calendar: Calendar = .current) -> [Day: Int] {
        let sorted = readings.sorted()
        var out: [Day: Int] = [:]
        for w in workouts where w.duration <= sprintLength {
            let from = w.start.addingTimeInterval(-gap), to = w.end.addingTimeInterval(gap)
            // The first reading at or after `from`.
            var lo = 0, hi = sorted.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if sorted[mid] < from { lo = mid + 1 } else { hi = mid }
            }
            if lo < sorted.count && sorted[lo] <= to { continue }
            out[Day(w.start, calendar: calendar), default: 0] += 1
        }
        return out
    }
}

/// The weekly plans: strength sessions, steps (on average) and times over a heart rate, and what
/// makes a day active on Days.
public struct ActivityPlans: Codable, Equatable, Sendable {
    public var strengthPerWeek: Int
    public var stepsPerWeek: Int
    public var timesPerWeek: Int
    /// Going over this many beats a minute counts as a time at max heart rate.
    public var heartRate: Int
    /// A day with this many steps or more is an active day.
    public var activeSteps: Int
    /// When counting times over the heart rate started: weeks before it aren't held to that plan.
    public var since: Day?
    /// Short rowing sprints count as times over the heart rate through this day, until a heart rate
    /// monitor can say whether they got there. A day in the past turns it off.
    public var rowingUntil: Day

    /// A month of counting rowing sprints, from Dec 16, 2026.
    public static let rowingDefault = Day(year: 2027, month: 1, day: 15)
    /// What turning it off sets.
    public static let rowingOff = Day(year: 2000, month: 1, day: 1)

    public init(strengthPerWeek: Int = 3, stepsPerWeek: Int = 60_000, timesPerWeek: Int = 8, heartRate: Int = 150,
                activeSteps: Int = 10_000, since: Day? = nil, rowingUntil: Day = ActivityPlans.rowingDefault) {
        self.strengthPerWeek = strengthPerWeek
        self.stepsPerWeek = stepsPerWeek
        self.timesPerWeek = timesPerWeek
        self.heartRate = heartRate
        self.activeSteps = activeSteps
        self.since = since
        self.rowingUntil = rowingUntil
    }

    /// Whether a rowing sprint on `day` counts as a time over the heart rate.
    public func countsSprints(on day: Day) -> Bool { day <= rowingUntil }

    /// Whether rowing sprints still count as of `today`.
    public func countingSprints(today: Day) -> Bool { today <= rowingUntil }

    public static let strengthRange = 1...7
    public static let stepsRange = 20_000...150_000
    public static let stepsStep = 5_000
    public static let timesRange = 1...21
    public static let heartRateRange = 120...200
    public static let heartRateStep = 5
    public static let activeStepsRange = 3_000...30_000
    public static let activeStepsStep = 1_000

    private static func moved(_ v: Int, by step: Int, up: Bool, in range: ClosedRange<Int>) -> Int {
        min(range.upperBound, max(range.lowerBound, v + (up ? step : -step)))
    }

    public mutating func stepStrength(up: Bool) { strengthPerWeek = Self.moved(strengthPerWeek, by: 1, up: up, in: Self.strengthRange) }
    public mutating func stepSteps(up: Bool) { stepsPerWeek = Self.moved(stepsPerWeek, by: Self.stepsStep, up: up, in: Self.stepsRange) }
    public mutating func stepTimes(up: Bool) { timesPerWeek = Self.moved(timesPerWeek, by: 1, up: up, in: Self.timesRange) }
    public mutating func stepHeartRate(up: Bool) { heartRate = Self.moved(heartRate, by: Self.heartRateStep, up: up, in: Self.heartRateRange) }
    public mutating func stepActiveSteps(up: Bool) {
        activeSteps = Self.moved(activeSteps, by: Self.activeStepsStep, up: up, in: Self.activeStepsRange)
    }

    private enum CodingKeys: String, CodingKey {
        case strengthPerWeek, stepsPerWeek, timesPerWeek, heartRate, activeSteps, since, rowingUntil
    }

    /// Anything missing (from an older version) takes its starting value.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ActivityPlans()
        strengthPerWeek = try c.decodeIfPresent(Int.self, forKey: .strengthPerWeek) ?? d.strengthPerWeek
        stepsPerWeek = try c.decodeIfPresent(Int.self, forKey: .stepsPerWeek) ?? d.stepsPerWeek
        timesPerWeek = try c.decodeIfPresent(Int.self, forKey: .timesPerWeek) ?? d.timesPerWeek
        heartRate = try c.decodeIfPresent(Int.self, forKey: .heartRate) ?? d.heartRate
        activeSteps = try c.decodeIfPresent(Int.self, forKey: .activeSteps) ?? d.activeSteps
        since = try c.decodeIfPresent(Day.self, forKey: .since)
        rowingUntil = try c.decodeIfPresent(Day.self, forKey: .rowingUntil) ?? Self.rowingDefault
    }
}

/// The three plans, each a number for the week.
public enum ActivityMetric: String, CaseIterable, Codable, Sendable {
    case strength, steps, maxHeartRate

    public var name: String {
        switch self {
        case .strength: return "Strength training"
        case .steps: return "Steps"
        case .maxHeartRate: return "Max heart rate"
        }
    }

    /// The week's number.
    public func target(_ plans: ActivityPlans) -> Double {
        switch self {
        case .strength: return Double(plans.strengthPerWeek)
        case .steps: return Double(plans.stepsPerWeek)
        case .maxHeartRate: return Double(plans.timesPerWeek)
        }
    }

    /// What a day adds: its strength workouts, its steps, or its times over the heart rate (with
    /// the rowing sprints the plans count).
    public func value(_ day: ActivityDay, plans: ActivityPlans) -> Double {
        switch self {
        case .strength: return Double(day.strength.count)
        case .steps: return day.steps
        case .maxHeartRate: return Double(day.times(plans))
        }
    }

    /// Counts (sessions, times) are whole; steps aren't rounded to anything.
    public var isCount: Bool { self != .steps }

    /// When the plan started counting: only max heart rate has one.
    public func start(_ plans: ActivityPlans) -> Day? { self == .maxHeartRate ? plans.since : nil }

    /// "3 sessions a week", "60,000 a week, on average", "Over 150 bpm, 8 times a week"
    public func planText(_ plans: ActivityPlans) -> String {
        switch self {
        case .strength: return "\(plans.strengthPerWeek) session\(plans.strengthPerWeek == 1 ? "" : "s") a week"
        case .steps: return "\(Format.whole(Double(plans.stepsPerWeek))) a week, on average"
        case .maxHeartRate: return "Over \(plans.heartRate) bpm, \(plans.timesPerWeek) time\(plans.timesPerWeek == 1 ? "" : "s") a week"
        }
    }

    /// A total: "3", "49,330".
    public func total(_ v: Double) -> String { Format.whole(v) }

    /// An average a week: "2.6", "59,274".
    public func average(_ v: Double) -> String { isCount ? String(format: "%.1f", v) : Format.whole(v) }

    /// The plan's number at the end of its line: "3", "60k", "266k".
    public func tag(_ v: Double) -> String {
        isCount ? Format.whole(v) : (v >= 1000 ? "\(Format.whole(v / 1000))k" : Format.whole(v))
    }
}

/// Every day with activity, one each, oldest first.
public struct ActivityLog: Sendable {
    public let days: [ActivityDay]
    private let index: [Day: Int]

    public init(days: [ActivityDay]) {
        var seen = Set<Day>()
        let sorted = days.sorted { $0.day < $1.day }.filter { seen.insert($0.day).inserted }
        self.days = sorted
        var index: [Day: Int] = [:]
        for (i, d) in sorted.enumerated() { index[d.day] = i }
        self.index = index
    }

    public var isEmpty: Bool { days.isEmpty }
    public var first: Day? { days.first?.day }
    public var last: Day? { days.last?.day }

    public func on(_ day: Day) -> ActivityDay? { index[day].map { days[$0] } }

    /// The days from `from` through `through`.
    public func between(_ from: Day, _ through: Day) -> ArraySlice<ActivityDay> {
        guard from <= through else { return [] }
        var lo = 0, hi = days.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if days[mid].day < from { lo = mid + 1 } else { hi = mid }
        }
        var end = lo
        while end < days.count && days[end].day <= through { end += 1 }
        return days[lo..<end]
    }

    /// What `metric` adds up to from `from` through `through`, counting max heart rate only from
    /// when that plan started.
    public func total(_ metric: ActivityMetric, plans: ActivityPlans, from: Day, through: Day) -> Double {
        let start = metric.start(plans).map { max($0, from) } ?? from
        return between(start, through).reduce(0) { $0 + metric.value($1, plans: plans) }
    }

    /// Whether the plan counts anything in a stretch: max heart rate doesn't before it started.
    public func counts(_ metric: ActivityMetric, plans: ActivityPlans, through: Day) -> Bool {
        metric.start(plans).map { through >= $0 } ?? true
    }

    /// The weekly rate over a stretch (its total over its days, times 7), over the days the plan
    /// counts. Nil when it counts none of them.
    public func weeklyRate(_ metric: ActivityMetric, plans: ActivityPlans, from: Day, through: Day) -> Double? {
        let start = metric.start(plans).map { max($0, from) } ?? from
        guard start <= through else { return nil }
        let days = start.days(to: through) + 1
        return total(metric, plans: plans, from: start, through: through) / Double(days) * 7
    }
}

/// What makes a day active, and how big its dot is.
public enum ActivityDots {
    /// Why a day is active: a strength workout, the active-day steps, or going over the heart rate.
    public static func reasons(_ d: ActivityDay, plans: ActivityPlans) -> (strength: Bool, steps: Bool, heartRate: Bool) {
        (!d.strength.isEmpty,
         d.steps >= Double(plans.activeSteps),
         d.times(plans) > 0 || (d.maxHeartRate ?? 0) > Double(plans.heartRate))
    }

    public static func isActive(_ d: ActivityDay, plans: ActivityPlans) -> Bool {
        let r = reasons(d, plans: plans)
        return r.strength || r.steps || r.heartRate
    }

    /// 0 to 1 for an active day, nil for one that isn't: the hardest of the effort rated for its
    /// strength workout (the middle size when none was rated), its steps from the active-day number
    /// to twice it, and its highest heart rate from the plan's number to 25 over (the middle size
    /// for a rowing sprint, whose heart rate isn't known).
    public static func level(_ d: ActivityDay, plans: ActivityPlans) -> Double? {
        let r = reasons(d, plans: plans)
        guard r.strength || r.steps || r.heartRate else { return nil }
        var level = 0.0
        if r.strength {
            level = max(level, d.effort.map { 0.1 + 0.09 * min(10, max(1, $0)) } ?? 0.55)
        }
        if r.steps {
            let active = Double(plans.activeSteps)
            level = max(level, 0.15 + 0.85 * min(1, (d.steps - active) / active))
        }
        if r.heartRate, let top = d.maxHeartRate, top > Double(plans.heartRate) {
            level = max(level, 0.15 + 0.85 * min(1, (top - Double(plans.heartRate)) / 25))
        } else if r.heartRate {
            level = max(level, d.countedSprints(plans) > 0 ? 0.55 : 0.15)
        }
        return level
    }
}

/// The periods on Activity's Trend page, picked with the same buttons as the other sections.
public enum ActivityRange: String, CaseIterable, Sendable {
    case week = "Week", month = "Month", year = "Year", all = "All time"

    /// Week and Month draw the running total a day at a time against the pace to the period's number.
    public var isRunning: Bool { self == .week || self == .month }
}

/// How far along a week or month should be.
public enum ActivityPace {
    /// The period's number: the weekly number for a week, and for a month its share of the
    /// weeks (whole for sessions and times).
    public static func periodTarget(_ metric: ActivityMetric, plans: ActivityPlans, days: Int) -> Double {
        let v = metric.target(plans) * Double(days) / 7
        return metric.isCount ? v.rounded() : v
    }

    /// Where the running total should be by the end of day `k` (0 for the first) of a `days`-day
    /// period: a straight line to the period's number (whole for sessions and times).
    public static func pace(_ metric: ActivityMetric, plans: ActivityPlans, days: Int, through k: Int) -> Double {
        let v = metric.target(plans) * Double(days) / 7 * Double(k + 1) / Double(max(1, days))
        return metric.isCount ? v.rounded() : v
    }

    /// The days of today's period: Monday to Sunday for a week, the calendar month for a month.
    public static func days(_ range: ActivityRange, today: Day) -> [Day] {
        switch range {
        case .week:
            let start = today.weekStart
            return (0..<7).map { start.adding(days: $0) }
        case .month:
            let first = Day(year: today.year, month: today.month, day: 1)
            let count = first.days(to: SleepPeriods.nextMonth(first))
            return (0..<count).map { first.adding(days: $0) }
        case .year, .all:
            return []
        }
    }
}

/// One day of Oura's activity, as its API sends it; only the score is read.
public struct OuraDailyActivity: Codable, Hashable, Sendable {
    public let day: String
    public let score: Int?

    public init(day: String, score: Int?) {
        self.day = day
        self.score = score
    }

    /// Scored days, by day.
    public static func scores(_ docs: [OuraDailyActivity]) -> [Day: Int] {
        var out: [Day: Int] = [:]
        for doc in docs {
            if let score = doc.score, let day = Day(key: doc.day) { out[day] = score }
        }
        return out
    }
}

/// The Oura activity score that marks about as many days as Deets counts active, and how many of
/// those are the same days.
public struct OuraActivityMatch: Equatable, Sendable {
    /// Days scoring this or more.
    public let score: Int
    /// How many days scored `score` or more.
    public let days: Int
    /// Deets' active days.
    public let active: Int
    /// Days both active and scoring `score` or more.
    public let both: Int
    /// Days with an Oura score.
    public let scored: Int

    /// Over `from` through `through`: the score whose count of days at or above it is closest to
    /// the active days (the higher score when two are as close). Nil without a scored day.
    public static func find(scores: [Day: Int], log: ActivityLog, plans: ActivityPlans,
                            from: Day, through: Day) -> OuraActivityMatch? {
        let inRange = scores.filter { (d: Day, _: Int) -> Bool in d >= from && d <= through }
        guard !inRange.isEmpty else { return nil }
        let active = Set(log.between(from, through).filter { (d: ActivityDay) -> Bool in
            ActivityDots.isActive(d, plans: plans)
        }.map(\.day))
        var best: (score: Int, days: Int)?
        for t in 0...100 {
            let days = inRange.values.filter { (s: Int) -> Bool in s >= t }.count
            if let b = best, abs(days - active.count) > abs(b.days - active.count) { continue }
            best = (t, days)
        }
        guard let best else { return nil }
        let both = inRange.filter { (d: Day, s: Int) -> Bool in s >= best.score && active.contains(d) }.count
        return OuraActivityMatch(score: best.score, days: best.days, active: active.count, both: both,
                                 scored: inRange.count)
    }
}
