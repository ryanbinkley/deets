import Foundation

/// Pounds or kilograms: whichever Apple Health is set to show. Everything is kept in kilograms
/// and turned into the shown unit at the last moment.
public enum WeightUnit: String, Codable, Sendable, CaseIterable {
    case lb, kg

    public static let kgPerPound = 0.45359237

    public func value(_ kg: Double) -> Double { self == .lb ? kg / Self.kgPerPound : kg }
    public func kg(_ value: Double) -> Double { self == .lb ? value * Self.kgPerPound : value }

    /// What the plan's goal moves by: a pound, or half a kilogram.
    public var step: Double { self == .lb ? 1 : 0.5 }

    /// "182.8"
    public func number(_ kg: Double) -> String { String(format: "%.1f", value(kg)) }

    /// "182.8 lb"
    public func text(_ kg: Double) -> String { "\(number(kg)) \(rawValue)" }

    /// The goal as set: "178" (or "80.5" in kilograms).
    public func goal(_ kg: Double) -> String {
        let v = value(kg)
        let rounded = (v / step).rounded() * step
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }

    /// "−1.7 lb" or "+0.4 lb" (a true minus sign, as everywhere else).
    public func change(_ kg: Double) -> String {
        let v = value(kg)
        let shown = String(format: "%.1f", abs(v))
        if shown == "0.0" { return "0.0 \(rawValue)" }
        return "\(v < 0 ? "−" : "+")\(shown) \(rawValue)"
    }

    /// "1.7 lb", no sign.
    public func amount(_ kg: Double) -> String { "\(String(format: "%.1f", abs(value(kg)))) \(rawValue)" }
}

/// One reading from Apple Health: a weight in kilograms, or a body fat percentage (21.8 for 21.8%).
public struct WeightSample: Codable, Hashable, Sendable {
    public var date: Date
    public var value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

/// A day's weigh-in: its first weight (mornings are the steadiest) and the body fat taken with it.
public struct WeighIn: Codable, Hashable, Sendable {
    public let day: Day
    public let kg: Double
    public let bodyFat: Double?

    public init(day: Day, kg: Double, bodyFat: Double?) {
        self.day = day
        self.kg = kg
        self.bodyFat = bodyFat
    }
}

public enum WeightMeasure: Sendable {
    case weight, bodyFat
}

/// An average over some days, and how many weigh-ins went into it.
public struct WeightAverage: Equatable, Sendable {
    public let value: Double?
    public let count: Int
}

/// A Monday-to-Sunday week's averages.
public struct WeightWeek: Equatable, Sendable {
    public let start: Day
    public let kg: Double
    public let bodyFat: Double?
    public let count: Int
}

/// Every weigh-in, a day each, oldest first.
public struct WeightLog: Sendable {
    public let weighIns: [WeighIn]
    private let index: [Day: Int]

    public init(weighIns: [WeighIn]) {
        // One a day, the first kept, in order.
        var seen = Set<Day>()
        let sorted = weighIns.sorted { $0.day < $1.day }.filter { seen.insert($0.day).inserted }
        self.weighIns = sorted
        var index: [Day: Int] = [:]
        for (i, w) in sorted.enumerated() { index[w.day] = i }
        self.index = index
    }

    /// From Apple Health's readings: each day's first weight, with the body fat reading nearest to
    /// it that day (Withings writes both from the same step on the scale; another app may write
    /// only one). A day with body fat but no weight isn't a weigh-in.
    public init(weights: [WeightSample], bodyFat: [WeightSample], calendar: Calendar = .current) {
        var firstWeight: [Day: WeightSample] = [:]
        for s in weights where s.value > 0 {
            let day = Day(s.date, calendar: calendar)
            if let kept = firstWeight[day], kept.date <= s.date { continue }
            firstWeight[day] = s
        }
        var fats: [Day: [WeightSample]] = [:]
        for s in bodyFat where s.value > 0 && s.value < 100 { fats[Day(s.date, calendar: calendar), default: []].append(s) }
        let list = firstWeight.map { day, w -> WeighIn in
            let fat = fats[day]?.min { abs($0.date.timeIntervalSince(w.date)) < abs($1.date.timeIntervalSince(w.date)) }
            return WeighIn(day: day, kg: w.value, bodyFat: fat?.value)
        }
        self.init(weighIns: list)
    }

    public var isEmpty: Bool { weighIns.isEmpty }
    public var first: WeighIn? { weighIns.first }
    public var last: WeighIn? { weighIns.last }
    public var hasBodyFat: Bool { weighIns.contains { $0.bodyFat != nil } }

    public func on(_ day: Day) -> WeighIn? { index[day].map { weighIns[$0] } }

    /// The most recent weigh-in on or before `day`.
    public func latest(onOrBefore day: Day) -> WeighIn? {
        // Binary search for the last weigh-in not after `day`.
        var lo = 0, hi = weighIns.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if weighIns[mid].day <= day { lo = mid + 1 } else { hi = mid }
        }
        return lo > 0 ? weighIns[lo - 1] : nil
    }

    /// The weigh-ins from `from` through `through`.
    public func between(_ from: Day, _ through: Day) -> ArraySlice<WeighIn> {
        guard from <= through else { return [] }
        var lo = 0, hi = weighIns.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if weighIns[mid].day < from { lo = mid + 1 } else { hi = mid }
        }
        var end = lo
        while end < weighIns.count && weighIns[end].day <= through { end += 1 }
        return weighIns[lo..<end]
    }

    public func average(_ measure: WeightMeasure, from: Day, through: Day) -> WeightAverage {
        let values = between(from, through).compactMap { measure == .weight ? $0.kg : $0.bodyFat }
        return WeightAverage(value: values.isEmpty ? nil : values.reduce(0, +) / Double(values.count), count: values.count)
    }

    /// Each week from `from`'s week through `through`'s that has a weigh-in.
    public func weeks(from: Day, through: Day) -> [WeightWeek] {
        var out: [WeightWeek] = []
        var start = from.weekStart
        let last = through.weekStart
        while start <= last {
            let end = start.adding(days: 6)
            let w = average(.weight, from: start, through: end)
            if let kg = w.value {
                out.append(WeightWeek(start: start, kg: kg,
                                      bodyFat: average(.bodyFat, from: start, through: end).value, count: w.count))
            }
            start = start.adding(days: 7)
        }
        return out
    }

    /// The change over a stretch: its last week of weigh-ins against its first (a week's average
    /// at each end, so one heavy morning doesn't decide it).
    public func change(_ measure: WeightMeasure, from: Day, through: Day) -> Double? {
        let inside = between(from, through).filter { measure == .weight || $0.bodyFat != nil }
        guard let a = inside.first, let b = inside.last, a.day < b.day else { return nil }
        let start = average(measure, from: a.day, through: min(b.day, a.day.adding(days: 6))).value
        let end = average(measure, from: max(a.day, b.day.adding(days: -6)), through: b.day).value
        guard let start, let end else { return nil }
        return end - start
    }

    /// Where things stand: the last seven days' average up to the latest weigh-in, so one heavy
    /// morning doesn't move a plan.
    public func recent(asOf today: Day) -> Double? {
        guard let last = latest(onOrBefore: today) else { return nil }
        return average(.weight, from: last.day.adding(days: -6), through: last.day).value
    }

    /// The straight line that best fits a stretch's weigh-ins (least squares), drawn from its first
    /// weigh-in to its last. Nil without readings on at least two different days.
    public func trend(_ measure: WeightMeasure, from: Day, through: Day) -> WeightTrend? {
        let points = between(from, through).compactMap { w -> (x: Double, y: Double)? in
            let v: Double? = measure == .weight ? w.kg : w.bodyFat
            return v.map { (x: Double(from.days(to: w.day)), y: $0) }
        }
        guard let first = points.first, let last = points.last, last.x > first.x else { return nil }
        let n = Double(points.count)
        let mx = points.reduce(0.0) { $0 + $1.x } / n
        let my = points.reduce(0.0) { $0 + $1.y } / n
        var sxy = 0.0, sxx = 0.0
        for p in points {
            sxy += (p.x - mx) * (p.y - my)
            sxx += (p.x - mx) * (p.x - mx)
        }
        let slope = sxy / sxx
        return WeightTrend(start: from.adding(days: Int(first.x)), end: from.adding(days: Int(last.x)),
                           startValue: my + slope * (first.x - mx), endValue: my + slope * (last.x - mx),
                           perDay: slope)
    }
}

/// A straight-line trend through a stretch's weigh-ins (weight in kilograms, body fat in percent).
public struct WeightTrend: Equatable, Sendable {
    public let start: Day
    public let end: Day
    public let startValue: Double
    public let endValue: Double
    /// How much it moves a day.
    public let perDay: Double

    public var perWeek: Double { perDay * 7 }
    /// An average month (365.25 / 12 days).
    public var perMonth: Double { perDay * 365.25 / 12 }
}

/// A goal weight, reached by a date, kept under, or kept under on a share of days, and a body fat
/// percentage to stay at or under.
public struct WeightPlan: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Get to the goal by `end`, along a straight line from where you were.
        case byDate
        /// Stay at or under the goal.
        case stay
        /// Be at or under the goal on `daysShare` of the days you weigh in (75% to start).
        case mostDays
    }

    public var goal: Double          // kg
    public var kind: Kind
    /// When the plan was made, and the week's average weight then: where the line starts.
    public var start: Day
    public var startWeight: Double   // kg
    public var end: Day
    /// Body fat to stay at or under, in percent; nil for none.
    public var bodyFat: Double?
    /// For a most-days plan, the share of weigh-in days to be at or under the goal (0.75 for 75%).
    public var share: Double?

    public init(goal: Double, kind: Kind, start: Day, startWeight: Double, end: Day, bodyFat: Double?,
                share: Double? = nil) {
        self.goal = goal
        self.kind = kind
        self.start = start
        self.startWeight = startWeight
        self.end = end
        self.bodyFat = bodyFat
        self.share = share
    }

    /// The share a most-days plan asks for: 75% unless set.
    public var daysShare: Double { share ?? 0.75 }

    /// Where a most-days share can be set: 50% to 95%, in steps of 5.
    public static let shareRange: ClosedRange<Double> = 0.5...0.95

    /// Losing toward the goal (or holding under it), rather than gaining toward it.
    public var losing: Bool { kind != .byDate || goal <= startWeight }

    /// Weigh-in days from `from` through `through`, and how many were at or under the goal.
    public func daysAtOrUnder(_ log: WeightLog, from: Day, through: Day) -> (met: Int, counted: Int) {
        let days = log.between(from, through)
        return (days.filter { $0.kg <= goal + 1e-9 }.count, days.count)
    }

    /// Whether `met` of `counted` days reaches the plan's share; nil with no days to count.
    public func meetsShare(met: Int, counted: Int) -> Bool? {
        guard counted > 0 else { return nil }
        return Double(met) / Double(counted) >= daysShare - 1e-9
    }

    /// Where the plan says you'd be on `day`: on the line from the start to the goal, or at the
    /// goal for a stay-under plan (and once the date has passed).
    public func pace(on day: Day) -> Double {
        guard kind == .byDate else { return goal }
        let total = start.days(to: end)
        guard total > 0 else { return goal }
        let t = min(1, max(0, Double(start.days(to: day)) / Double(total)))
        return startWeight + (goal - startWeight) * t
    }

    /// How far a weight is on the good side of the plan on `day`, in kg: under the line when
    /// losing, over it when gaining. Negative is the wrong side.
    public func margin(_ kg: Double, on day: Day) -> Double {
        losing ? pace(on: day) - kg : kg - pace(on: day)
    }

    public func meetsBodyFat(_ percent: Double) -> Bool {
        guard let bodyFat else { return false }
        return percent <= bodyFat + 1e-9
    }

    /// What's left from `weight` (kg) on `today`: the amount, whole weeks to the date, and the
    /// weekly amount that gets there.
    public func toGo(from weight: Double, today: Day) -> (kg: Double, weeks: Int, perWeek: Double) {
        let left = losing ? weight - goal : goal - weight
        let days = max(1, today.days(to: end))
        return (left, Int((Double(days) / 7).rounded()), left / (Double(days) / 7))
    }

    /// Faster than about 1% of body weight a week is more than most advice suggests.
    public static func isFast(perWeek kg: Double, weight: Double) -> Bool { kg > weight * 0.01 + 1e-9 }

    /// A plan to start from: about 5 lb (2.5 kg) below where you are, by the first of the month
    /// six months on, with body fat a couple of points under its recent average.
    public static func suggested(log: WeightLog, unit: WeightUnit, today: Day) -> WeightPlan? {
        guard let now = log.recent(asOf: today) else { return nil }
        let shown = unit.value(now) - (unit == .lb ? 5 : 2.5)
        let goal = unit.kg((shown / unit.step).rounded(.down) * unit.step)
        var m = today.month + 6, y = today.year
        if m > 12 { m -= 12; y += 1 }
        let fat = log.average(.bodyFat, from: today.adding(days: -29), through: today).value
        return WeightPlan(goal: goal, kind: .byDate, start: today, startWeight: now,
                          end: Day(year: y, month: m, day: 1),
                          bodyFat: fat.map { (($0 - 2) * 2).rounded(.down) / 2 })
    }
}

/// Dot sizes on Weigh-ins: they grow with weight across your usual range, smallest at its bottom
/// and largest at its top and above. Under it, a weigh-in is just a point.
public enum WeightDots {
    /// 0 at `low`, 1 at `high` and above; nil under `low`.
    public static func size(_ kg: Double, low: Double, high: Double) -> Double? {
        guard kg >= low - 1e-9 else { return nil }
        guard high > low else { return 1 }
        return min(1, (kg - low) / (high - low))
    }

    /// Where someone usually is: the 10th to the 90th percentile of their weigh-ins, widened to
    /// whole 5 lb (2.5 kg) and at least 10 lb (5 kg) across. Nil without weigh-ins.
    public static func usualRange(_ kgs: [Double], unit: WeightUnit) -> (low: Double, high: Double)? {
        guard !kgs.isEmpty else { return nil }
        let sorted = kgs.map { unit.value($0) }.sorted()
        func percentile(_ p: Double) -> Double {
            sorted[min(sorted.count - 1, max(0, Int((Double(sorted.count - 1) * p).rounded())))]
        }
        let round = unit == .lb ? 5.0 : 2.5
        let low = (percentile(0.1) / round + 1e-9).rounded(.down) * round
        var high = (percentile(0.9) / round - 1e-9).rounded(.up) * round
        high = max(high, low + 2 * round)
        return (unit.kg(low), unit.kg(high))
    }
}

/// A chart's vertical range and its gridlines on round numbers, in the shown unit.
public struct WeightScale: Equatable, Sendable {
    public let low: Double
    public let high: Double
    public let ticks: [Double]

    /// Room for every value (and the goal, if any), at least `minSpan` tall, with up to three
    /// gridlines that keep clear of the goal's own label.
    public init(values: [Double], goal: Double?, minSpan: Double) {
        let all = values + (goal.map { [$0] } ?? [])
        var lo = (all.min() ?? 0) - minSpan * 0.08
        var hi = (all.max() ?? minSpan) + minSpan * 0.08
        if hi - lo < minSpan {
            let mid = (hi + lo) / 2
            lo = mid - minSpan / 2
            hi = mid + minSpan / 2
        }
        lo = lo.rounded(.down)
        hi = hi.rounded(.up)
        var ticks: [Double] = []
        for step in [1.0, 2, 5, 10, 20, 50, 100] {
            ticks = []
            var v = (lo / step).rounded(.up) * step
            while v < hi - 1e-9 {
                if v > lo + 1e-9, goal.map({ abs($0 - v) > (hi - lo) * 0.1 }) ?? true { ticks.append(v) }
                v += step
            }
            if ticks.count <= 3 { break }
        }
        self.low = lo
        self.high = hi
        self.ticks = ticks
    }

    /// 0 at the bottom, 1 at the top.
    public func fraction(_ v: Double) -> Double { high > low ? (v - low) / (high - low) : 0.5 }
}

/// The stretch of days a trend chart covers.
public enum WeightRange: String, CaseIterable, Sendable {
    case week = "Week", month = "Month", year = "Year", all = "All time", plan = "Plan"

    /// Week and Month draw each weigh-in; the longer stretches draw weekly averages.
    public var isDaily: Bool { self == .week || self == .month }

    /// First day shown, and the last. The plan's stretch runs on to its date, so what's left
    /// shows; the others end today.
    public func days(log: WeightLog, plan: WeightPlan?, today: Day) -> (from: Day, through: Day) {
        switch self {
        case .week:
            return (today.adding(days: -6), today)
        case .month:
            return (today.adding(days: -29), today)
        case .year:
            return (today.adding(days: -363).weekStart, today)
        case .all:
            return ((log.first?.day ?? today).weekStart, today)
        case .plan:
            let through = plan.map { $0.kind == .byDate && $0.end > today ? $0.end : today } ?? today
            return ((plan?.start ?? today).adding(days: -28).weekStart, through)
        }
    }
}
