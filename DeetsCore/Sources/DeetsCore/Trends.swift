import Foundation

/// One plan year, as the History and Trends screens see it.
public struct TrendSummary: Sendable {
    public struct Week: Sendable, Equatable {
        /// The week's Monday (may fall in the previous December).
        public let start: Day
        /// Days from January 1 to `start` (negative for a week that starts in December).
        public let offset: Int
        /// Standard drinks on this year's days of the week, up to today.
        public let amount: Double
        /// The week hasn't started yet.
        public let isFuture: Bool
        /// Average of this and up to three earlier weeks (nil for future weeks).
        public let average: Double?
        /// Some of the week is our estimate from before they started tracking.
        public let isEstimated: Bool
    }

    /// What we think they drank before they started tracking, so a new year doesn't start from zero.
    public struct Estimate: Sendable {
        /// Estimated standard drinks for days before `before` (days on or after it are ignored).
        public let totals: DayTotals
        /// The first tracked day.
        public let before: Day
        public init(totals: DayTotals, before: Day) {
            self.totals = totals
            self.before = before
        }

        /// The logged days, with the estimate filling the untracked days before `before`.
        public func merged(with logged: DayTotals) -> DayTotals {
            DayTotals(logged.byDay.map { ($0.key, $0.value) }
                + totals.byDay.filter { $0.key < before && logged[$0.key] == 0 }.map { ($0.key, $0.value) })
        }
    }

    public let year: Int
    public let annualPlan: Double
    public let daysInYear: Int
    public let isCurrentYear: Bool
    /// Days of the year that are over (all of them for a past year).
    public let finishedDays: Int
    /// Standard drinks per day from January 1, for the days that count so far
    /// (finished days, plus today once something is logged today).
    public let daily: [Double]
    public let yearToDate: Double
    /// Year-end projection for the current year; the final total for a past year.
    public let projectedYearEnd: Double
    public let weeklyPace: Double
    public let weeklyPlan: Double
    public let weeks: [Week]
    /// Finished days since the first recorded drink (or January 1, if that's later).
    public let trackedDays: Int
    public let dryDays: Int
    public let longestDryRun: Int
    /// Change against the same stretch of last year (-0.38 = 38% less); nil without last year's data.
    public let changeVsLastYear: Double?
    /// How many days from January 1 are our estimate rather than their log.
    public let estimatedDays: Int

    public var projectedDifference: Double { projectedYearEnd - annualPlan }

    /// With an `estimate`, days before tracking started count at the estimate: in the running total,
    /// the weeks and the 13-week pace. Dry days, dry runs and last year's comparison stay logged-only.
    public init(totals logged: DayTotals, annualPlan: Double, year: Int, today: Day, estimate: Estimate? = nil) {
        let totals = estimate?.merged(with: logged) ?? logged
        let n = Day.daysInYear(year)
        let jan1 = Day(year: year, month: 1, day: 1)
        let current = year == today.year
        let finished = year < today.year ? n : (current ? today.dayOfYear - 1 : 0)
        let counted = finished + (current && totals[today] > 0 ? 1 : 0)
        let estimated = estimate.map { min(counted, max(0, jan1.days(to: $0.before))) } ?? 0

        var values: [Double] = []
        values.reserveCapacity(counted)
        var d = jan1
        for _ in 0..<counted {
            values.append(totals[d])
            d = d.adding(days: 1)
        }
        let ytd = values.reduce(0, +)

        let projected: Double
        let pace: Double
        if current {
            let s = PlanSummary(totals: totals, annualPlan: annualPlan, today: today)
            projected = s.projectedYearEnd
            pace = s.weeklyPace
        } else {
            projected = ytd
            pace = counted > 0 ? ytd / Double(counted) * 7 : 0
        }

        let lastIndex = year < today.year ? n - 1 : (current ? today.dayOfYear - 1 : -1)
        var built: [Week] = []
        var recent: [Double] = []
        for start in Weeks.starts(inYear: year) {
            let offset = jan1.days(to: start)
            let future = max(offset, 0) > lastIndex
            var amount = 0.0
            let lo = max(offset, 0), hi = min(offset + 7, counted)
            if !future && lo < hi {
                for i in lo..<hi { amount += values[i] }
            }
            var average: Double? = nil
            if !future {
                recent.append(amount)
                if recent.count > 4 { recent.removeFirst() }
                average = recent.reduce(0, +) / Double(recent.count)
            }
            built.append(Week(start: start, offset: offset, amount: amount, isFuture: future, average: average,
                              isEstimated: !future && max(offset, 0) < estimated))
        }

        var startIndex = finished
        if let first = logged.firstDay {
            startIndex = min(max(0, jan1.days(to: first)), finished)
        }
        var dry = 0, run = 0, best = 0
        if startIndex < finished {
            for i in startIndex..<finished {
                if values[i] == 0 {
                    dry += 1
                    run += 1
                    best = max(best, run)
                } else {
                    run = 0
                }
            }
        }

        var change: Double? = nil
        let lastJan1 = Day(year: year - 1, month: 1, day: 1)
        if counted > 0, estimated == 0, let first = logged.firstDay, first <= lastJan1.adding(days: 31) {
            let last = logged.sum(from: lastJan1, through: lastJan1.adding(days: counted - 1))
            if last > 0 { change = ytd / last - 1 }
        }

        self.year = year
        self.annualPlan = annualPlan
        self.daysInYear = n
        self.isCurrentYear = current
        self.finishedDays = finished
        self.daily = values
        self.yearToDate = ytd
        self.projectedYearEnd = projected
        self.weeklyPace = pace
        self.weeklyPlan = annualPlan * 7 / Double(n)
        self.weeks = built
        self.trackedDays = finished - startIndex
        self.dryDays = dry
        self.longestDryRun = best
        self.changeVsLastYear = change
        self.estimatedDays = estimated
    }
}

// MARK: - Geometry

public struct Point: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

public struct Rect: Equatable, Sendable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }

    public func expanded(by d: Double) -> Rect {
        Rect(x: x - d, y: y - d, width: width + 2 * d, height: height + 2 * d)
    }

    public func intersects(_ o: Rect) -> Bool {
        !(maxX <= o.minX || minX >= o.maxX || maxY <= o.minY || minY >= o.maxY)
    }
}

public struct Segment: Equatable, Sendable {
    public let a: Point
    public let b: Point
    public init(_ a: Point, _ b: Point) {
        self.a = a
        self.b = b
    }

    /// Whether any part of the segment lies inside `r` (Liang–Barsky clipping).
    public func intersects(_ r: Rect) -> Bool {
        var t0 = 0.0, t1 = 1.0
        let dx = b.x - a.x, dy = b.y - a.y
        func clip(_ p: Double, _ q: Double) -> Bool {
            if p == 0 { return q >= 0 }
            let u = q / p
            if p < 0 {
                if u > t1 { return false }
                if u > t0 { t0 = u }
            } else {
                if u < t0 { return false }
                if u < t1 { t1 = u }
            }
            return true
        }
        return clip(-dx, a.x - r.minX) && clip(dx, r.maxX - a.x)
            && clip(-dy, a.y - r.minY) && clip(dy, r.maxY - a.y) && t0 <= t1
    }
}

// MARK: - Chart layouts

public struct ChartLabel: Identifiable, Equatable, Sendable {
    public enum Role: String, Sendable {
        case today, plan, projection, total
    }
    public let role: Role
    public let text: String
    public let frame: Rect
    /// A thin line back to the label's point, when the label had to move away from it.
    public let leader: Segment?
    public var id: String { role.rawValue }
}

/// Label text metrics at 11 pt (a slightly generous estimate, so real text never overruns).
public enum ChartText {
    public static let charWidth = 6.4
    public static let lineHeight = 11.0
    public static func width(_ text: String) -> Double { (Double(text.count) * charWidth).rounded(.up) + 2 }
}

/// The running-total chart: actual line, even plan line, projection, and their labels.
///
/// Label rules:
/// 1. The lines stop `gutter` points before the right edge. That column holds the end labels
///    (projection and plan, or a past year's total and plan), level with their dots, so they
///    never cross a line. If two would overlap they're pushed apart evenly, with a short tick
///    back to each dot.
/// 2. Today's total sits beside its own dot: spots above, below, left, right and diagonal are
///    tried nearest-first at growing distances, and the first one that touches no line segment,
///    dot or other label (with a 3 pt margin) wins. If it isn't right next to the dot, a thin
///    leader ties it back.
public struct YearChartLayout: Sendable {
    public let plotWidth: Double
    public let baseline: Double
    public let actual: [Point]
    public let planLine: Segment
    public let projection: Segment?
    /// Today's dot (current year with something counted).
    public let current: Point?
    public let labels: [ChartLabel]
    public let monthCenters: [Double]
    /// `actual[0...estimatedPoints]` is our estimate from before they started tracking.
    public let estimatedPoints: Int
    let days: Double
    let plotHeight: Double
    let top: Double

    /// Where day `day` of the year falls (0 = the start of January 1).
    public func x(day: Double) -> Double { day / days * plotWidth }
    /// Which day of the year (1-based, clamped) a point `x` falls on.
    public func day(atX x: Double) -> Int { min(Int(days), max(1, Int((x / plotWidth * days).rounded(.up)))) }
    /// The height for a running total.
    public func y(_ v: Double) -> Double { baseline - v / top * plotHeight }

    /// `amount` writes the running total ("235.6" by default; Meditation's sessions are whole).
    public init(trend t: TrendSummary, width: Double, height: Double, gutter: Double = 44,
                amount: (Double) -> String = Format.amount) {
        let totalText = amount(t.yearToDate)
        let pw = width - gutter
        let b = height - 24
        let h = b - 14
        let top = max(t.annualPlan, t.projectedYearEnd, t.yearToDate, 1) * 1.06
        let n = Double(t.daysInYear)
        self.days = n
        self.plotHeight = h
        self.top = top
        self.estimatedPoints = t.estimatedDays
        func x(_ day: Double) -> Double { day / n * pw }
        func y(_ v: Double) -> Double { b - v / top * h }

        var pts = [Point(0, b)]
        var cum = 0.0
        for (i, v) in t.daily.enumerated() {
            cum += v
            pts.append(Point(x(Double(i + 1)), y(cum)))
        }
        let end = pts[pts.count - 1]
        let plan = Segment(Point(0, b), Point(pw, y(t.annualPlan)))
        let proj: Segment? = t.isCurrentYear && t.daily.count < t.daysInYear
            ? Segment(end, Point(pw, y(t.projectedYearEnd))) : nil
        let now: Point? = t.isCurrentYear && !t.daily.isEmpty ? end : nil
        let lh = ChartText.lineHeight

        // 1. End labels in the right-hand column.
        struct End {
            var role: ChartLabel.Role
            var y: Double
            var text: String
            var height: Double
            var top: Double
        }
        var ends: [End] = []
        if let p = proj {
            ends.append(End(role: .projection, y: p.b.y, text: Format.whole(t.projectedYearEnd), height: lh, top: p.b.y - lh / 2))
        } else if !t.isCurrentYear && !t.daily.isEmpty {
            ends.append(End(role: .total, y: end.y, text: totalText, height: lh, top: end.y - lh / 2))
        }
        // The plan label has a second, smaller line reading "plan".
        ends.append(End(role: .plan, y: plan.b.y, text: Format.whole(t.annualPlan), height: lh + 10, top: plan.b.y - lh / 2))
        if ends.count == 2 {
            let (i, j) = ends[0].top <= ends[1].top ? (0, 1) : (1, 0)
            let gap = ends[i].top + ends[i].height + 3 - ends[j].top
            if gap > 0 {
                ends[i].top -= gap / 2
                ends[j].top += gap / 2
            }
            if ends[i].top < -10 {
                let shift = -10 - ends[i].top
                ends[i].top += shift
                ends[j].top += shift
            }
            if ends[j].top + ends[j].height > b {
                let shift = ends[j].top + ends[j].height - b
                ends[i].top -= shift
                ends[j].top -= shift
            }
        }
        let colX = pw + 8
        var placed: [ChartLabel] = ends.map { e in
            let moved = abs(e.top + lh / 2 - e.y) > 2
            return ChartLabel(role: e.role, text: e.text,
                              frame: Rect(x: colX, y: e.top, width: ChartText.width(e.text), height: e.height),
                              leader: moved ? Segment(Point(pw + 5, e.y), Point(colX - 2, e.top + lh / 2)) : nil)
        }

        // 2. Today's label, beside its dot.
        if let dot = now {
            var segments: [Segment] = []
            for i in 1..<pts.count { segments.append(Segment(pts[i - 1], pts[i])) }
            segments.append(plan)
            if let p = proj { segments.append(p) }
            segments.append(Segment(Point(0, b + 0.5), Point(pw, b + 0.5)))
            var taken = placed.map(\.frame)
            for p in [dot, plan.b] + (proj.map { [$0.b] } ?? []) {
                taken.append(Rect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9))
            }
            let text = totalText
            let w = ChartText.width(text)
            func isClear(_ r: Rect) -> Bool {
                guard r.minX >= 0, r.maxX <= pw - 3, r.minY >= -18, r.maxY <= b - 2 else { return false }
                let g = r.expanded(by: 3)
                return !segments.contains { $0.intersects(g) } && !taken.contains { $0.intersects(g) }
            }
            var pick: (Rect, Double)? = nil
            search: for d in [5.0, 9, 14, 20, 27, 35, 44, 54] {
                let k = d * 0.75
                let spots = [
                    Point(dot.x - w / 2, dot.y - d - lh), Point(dot.x - w / 2, dot.y + d),
                    Point(dot.x - w - d, dot.y - lh / 2), Point(dot.x + d, dot.y - lh / 2),
                    Point(dot.x - w - k, dot.y - k - lh), Point(dot.x + k, dot.y - k - lh),
                    Point(dot.x - w - k, dot.y + k), Point(dot.x + k, dot.y + k)
                ]
                for s in spots {
                    let r = Rect(x: s.x, y: s.y, width: w, height: lh)
                    if isClear(r) {
                        pick = (r, d)
                        break search
                    }
                }
            }
            let (frame, distance) = pick ?? (Rect(x: dot.x - w / 2, y: dot.y - 5 - lh, width: w, height: lh), 5)
            var leader: Segment? = nil
            if distance > 9 {
                let cx = max(frame.minX, min(dot.x, frame.maxX)), cy = max(frame.minY, min(dot.y, frame.maxY))
                let dx = cx - dot.x, dy = cy - dot.y
                let len = max((dx * dx + dy * dy).squareRoot(), 1)
                leader = Segment(Point(dot.x + dx / len * 5, dot.y + dy / len * 5), Point(cx - dx / len * 2, cy - dy / len * 2))
            }
            placed.append(ChartLabel(role: .today, text: text, frame: frame, leader: leader))
        }

        self.plotWidth = pw
        self.baseline = b
        self.actual = pts
        self.planLine = plan
        self.projection = proj
        self.current = now
        self.labels = placed
        self.monthCenters = YearChartLayout.monthCenters(year: t.year, plotWidth: pw)
    }

    /// x of each month's middle, on the same scale as the lines.
    public static func monthCenters(year: Int, plotWidth: Double) -> [Double] {
        let n = Double(Day.daysInYear(year))
        return (1...12).map { m in
            let start = Day(year: year, month: m, day: 1)
            let next = m == 12 ? Day(year: year + 1, month: 1, day: 1) : Day(year: year, month: m + 1, day: 1)
            let mid = Double(start.dayOfYear - 1) + Double(start.days(to: next)) / 2
            return mid / n * plotWidth
        }
    }
}

/// Weekly bars on the same left-to-right scale as the year chart; future weeks stay empty.
public struct WeeklyChartLayout: Sendable {
    public struct Bar: Equatable, Sendable {
        public let frame: Rect
        public let isOver: Bool
        public let isEstimated: Bool
    }
    public let plotWidth: Double
    public let baseline: Double
    public let bars: [Bar]
    public let average: [Point]
    public let planY: Double
    public let whoY: Double
    public let monthCenters: [Double]

    public init(trend t: TrendSummary, width: Double, height: Double, gutter: Double = 44,
                who: Double = WHO.weeklyLowRisk) {
        let pw = width - gutter
        let b = height - 24
        let h = b - 8
        let past = t.weeks.filter { !$0.isFuture }
        let top = max(past.map(\.amount).max() ?? 0, who, t.weeklyPlan) * 1.08
        let n = Double(t.daysInYear)
        let bw = pw / 53 * 0.6
        func y(_ v: Double) -> Double { b - min(v, top) / top * h }
        func center(_ w: TrendSummary.Week) -> Double { min(max(0, (Double(w.offset) + 3.5) / n * pw), pw) }

        self.bars = past.filter { $0.amount > 0 }.map { w in
            let x = min(max(0, center(w) - bw / 2), pw - bw)
            let barTop = y(w.amount)
            return Bar(frame: Rect(x: x, y: barTop, width: bw, height: b - barTop),
                       isOver: Format.isOver(w.amount, plan: t.weeklyPlan), isEstimated: w.isEstimated)
        }
        self.average = past.compactMap { w in w.average.map { Point(center(w), y($0)) } }
        self.planY = y(t.weeklyPlan)
        self.whoY = y(who)
        self.plotWidth = pw
        self.baseline = b
        self.monthCenters = YearChartLayout.monthCenters(year: t.year, plotWidth: pw)
    }
}
