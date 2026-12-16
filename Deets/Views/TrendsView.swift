import SwiftUI
import SwiftData
import DeetsCore

/// The year so far against the plan, the projection to Dec 31, and each week of the year.
struct TrendsView: View {
    @Query private var entries: [Entry]
    @Query private var plans: [YearPlan]
    @Query private var records: [PlanRecord]
    @AppStorage("showWHO") private var showWHO = true
    /// The day of the year (1-based) or the week a finger is on, while dragging on a chart.
    @State private var scrubDay: Int?
    @State private var scrubWeek: Int?

    /// The year's plan: from the drinking plan when there is one (with the estimate standing in for
    /// the days before they started tracking), otherwise the number set in Settings.
    private func annualPlan(_ year: Int, totals: DayTotals, estimate: TrendSummary.Estimate?, today: Day) -> Double {
        if let current = PlanRecordStore.current(records) {
            let filled = estimate?.merged(with: totals) ?? totals
            return PlanTracker(plan: current.plan, totals: totals, today: today).yearTotal(year, totals: filled)
        }
        return PlanStore.amount(for: year, in: plans)
    }

    var body: some View {
        let today = AppClock.today
        let year = today.year
        let totals = entries.totals
        // Before they started tracking, their usual week from the plan stands in, so a new year
        // doesn't start from zero.
        let estimate = PlanRecordStore.current(records)?.plan.estimate(totals: totals, today: today)
        let t = TrendSummary(totals: totals, annualPlan: annualPlan(year, totals: totals, estimate: estimate, today: today),
                             year: year, today: today, estimate: estimate)
        let paceEstimated = t.estimatedDays > t.finishedDays - 91
        let diff = Int(t.projectedDifference.rounded())

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(Format.whole(t.projectedYearEnd))
                        .font(.system(size: 72, weight: .ultraLight))
                        .tracking(-3)
                        .foregroundStyle(Theme.accent)
                    Text("projected").font(.system(size: 17, weight: .light)).foregroundStyle(Theme.muted)
                }
                .padding(.top, 10)
                Text("At your last 13 weeks’ pace\(paceEstimated ? " (partly estimated)" : "") of \(String(format: "%.1f", t.weeklyPace)) a week, you’ll finish the year \(Format.whole(Double(abs(diff)))) \(diff > 0 ? "over" : "under") your plan.")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .lineSpacing(3)
                    .padding(.top, 8)

                YearChart(trend: t, scrubDay: $scrubDay)
                    .frame(height: 190)
                    .padding(.top, 14)
                if t.estimatedDays > 0 {
                    Text("The lighter line before \(Day(year: year, month: 1, day: 1).adding(days: t.estimatedDays).shortTitle) is our estimate from your answers, from before you started tracking.")
                        .font(.system(size: 12, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }

                SectionLabel("Each week · \(String(year))").padding(.top, 20)
                HStack(spacing: 14) {
                    KeyItem(text: "over plan") { Rectangle().fill(Theme.accent).frame(width: 8, height: 8) }
                    KeyItem(text: "average") { Rectangle().fill(Theme.ink).frame(width: 14, height: 1.25) }
                    KeyItem(text: "Plan") { DashLine().stroke(Theme.ink, style: Theme.planStroke).frame(width: 14, height: 1.25) }
                    if showWHO {
                        KeyItem(text: "WHO") { Rectangle().fill(Theme.dot).frame(width: 14, height: 1) }
                    }
                }
                .padding(.top, 6)
                WeeklyChart(trend: t, showWHO: showWHO, scrubWeek: $scrubWeek)
                    .frame(height: 140)
                    .padding(.top, 8)

                Hairline().padding(.top, 14)
                HStack(alignment: .top, spacing: 12) {
                    Stat(value: "\(t.dryDays)", label: "dry days of \(t.trackedDays)")
                    Stat(value: changeText(t.changeVsLastYear), label: "vs. this time \(String(year - 1))")
                    Stat(value: "\(t.longestDryRun)", label: "longest dry run, days")
                }
                .padding(.top, 16)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }
}

// MARK: - Meditation's trend

/// Meditation's year so far against its plan, laid out like Drinks' Trends: the running total
/// (in hours, or in sessions on a sessions plan), the projection to Dec 31 at the last 13 weeks'
/// pace, each week, and a few numbers. A monthly plan counts twelve times over for the year.
struct MeditationTrendPage: View {
    let days: MeditationDays
    let plan: MeditationPlan?
    let today: Day
    let onPlan: () -> Void

    @State private var scrubDay: Int?
    @State private var scrubWeek: Int?

    var body: some View {
        let sessions = plan?.measure == .sessions
        let unit = sessions ? "sessions" : "hours"
        let year = today.year
        let totals = DayTotals(days.byDay.map { (item: (key: Day, value: [MeditationSession])) -> (Day, Double) in
            (item.key, sessions ? Double(item.value.count) : item.value.reduce(0.0) { $0 + $1.minutes } / 60)
        })
        let yearPlan: Double = plan.map { (p: MeditationPlan) -> Double in
            (p.period == .year ? p.amount : p.amount * 12) / (p.measure == .minutes ? 60 : 1)
        } ?? 0
        let t = TrendSummary(totals: totals, annualPlan: yearPlan, year: year, today: today)
        let amount: (Double) -> String = sessions ? { (v: Double) -> String in Format.whole(v) }
                                                  : { (v: Double) -> String in Format.amount(v) }

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(Format.whole(t.projectedYearEnd))
                        .font(.system(size: 72, weight: .ultraLight))
                        .tracking(-3)
                        .foregroundStyle(Theme.meditate)
                    Text("\(unit) projected").font(.system(size: 17, weight: .light)).foregroundStyle(Theme.muted)
                }
                .padding(.top, 10)
                Text(sentence(t, unit: unit, sessions: sessions))
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                planLink(unit: unit)
                    .padding(.top, 4)

                YearChart(trend: t, scrubDay: $scrubDay, color: Theme.meditate, showsPlan: plan != nil,
                          amount: amount, noun: unit)
                    .frame(height: 190)
                    .padding(.top, 10)

                SectionLabel("Each week · \(String(year))").padding(.top, 20)
                HStack(spacing: 14) {
                    KeyItem(text: plan == nil ? "meditated" : "on plan") {
                        Rectangle().fill(Theme.meditate).frame(width: 8, height: 8)
                    }
                    if plan != nil {
                        KeyItem(text: "not") { Rectangle().fill(Theme.dot).frame(width: 8, height: 8) }
                    }
                    KeyItem(text: "average") { Rectangle().fill(Theme.ink).frame(width: 14, height: 1.25) }
                    if plan != nil {
                        KeyItem(text: "Plan") { DashLine().stroke(Theme.ink, style: Theme.planStroke).frame(width: 14, height: 1.25) }
                    }
                }
                .padding(.top, 6)
                WeeklyChart(trend: t, showWHO: false, scrubWeek: $scrubWeek, color: Theme.meditate,
                            showsPlan: plan != nil, unit: unit, zero: "no sessions", amount: amount)
                    .frame(height: 140)
                    .padding(.top, 8)

                Hairline().padding(.top, 14)
                HStack(alignment: .top, spacing: 12) {
                    Stat(value: "\(t.trackedDays - t.dryDays)", label: "days meditated of \(t.trackedDays)")
                    Stat(value: changeText(t.changeVsLastYear), label: "vs. this time \(String(year - 1))")
                    Stat(value: "\(Self.longestRun(t.daily))", label: "longest run, days")
                }
                .padding(.top, 16)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    /// "At your last 13 weeks’ pace of 2.4 hours a week, you’ll finish the year 12 hours past your plan."
    private func sentence(_ t: TrendSummary, unit: String, sessions: Bool) -> String {
        let pace = sessions ? Format.amount(t.weeklyPace) : String(format: "%.1f", t.weeklyPace)
        let lead = "At your last 13 weeks’ pace of \(pace) \(unit) a week, you’ll finish the year"
        guard plan != nil else { return "\(lead) with about \(Format.whole(t.projectedYearEnd)) \(unit)." }
        let diff = Int(t.projectedDifference.rounded())
        if diff == 0 { return "\(lead) right on your plan." }
        return "\(lead) \(Format.whole(Double(abs(diff)))) \(unit) \(diff > 0 ? "past" : "short of") your plan."
    }

    /// "Plan: 240 hours a year ›", or a way to make one.
    private func planLink(unit: String) -> some View {
        let text: String
        if let plan {
            let yearly = plan.period == .month ? " (\(MeditationPlan.amountText(plan.amount * 12, plan.measure)) a year)" : ""
            text = "Plan: \(plan.title)\(yearly)"
        } else {
            text = "Make a plan to see the year against it"
        }
        return Button(action: onPlan) {
            HStack(spacing: 6) {
                Text(text).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .light))
            }
            .font(.system(size: 13, weight: .light))
            .foregroundStyle(Theme.muted)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(text)
    }

    /// The most days in a row with something counted.
    static func longestRun(_ daily: [Double]) -> Int {
        var best = 0, run = 0
        for v in daily {
            if v > 0 {
                run += 1
                best = max(best, run)
            } else {
                run = 0
            }
        }
        return best
    }
}

/// What the running-total chart shows for the day under a finger: the date, the total so far (or,
/// ahead of today, the projection) and the plan.
private struct ScrubReadout: View {
    let trend: TrendSummary
    let day: Int
    let color: Color
    let showsPlan: Bool
    let amount: (Double) -> String

    var body: some View {
        let t = trend
        let date = Day(year: t.year, month: 1, day: 1).adding(days: day - 1).shortTitle
        let plan = t.annualPlan * Double(day) / Double(t.daysInYear)
        let isPast = day <= t.daily.count
        let estimated = day <= t.estimatedDays
        let actual: String = isPast ? (estimated ? "about " : "") + amount(t.daily.prefix(day).reduce(0, +)) : "about " + Format.whole(projected(t, day: day))
        VStack(alignment: .leading, spacing: 2) {
            Text(date).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink)
            Text("\(actual) \(isPast ? (estimated ? "so far, estimated" : "so far") : "projected")").font(.system(size: 12)).foregroundStyle(color)
            if showsPlan {
                Text("\(isPast ? amount(plan) : Format.whole(plan)) plan").font(.system(size: 12, weight: .light)).foregroundStyle(Theme.ink)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

/// The projection line's value on a day after today.
private func projected(_ t: TrendSummary, day: Int) -> Double {
    let done = t.daily.count, n = t.daysInYear
    guard n > done else { return t.yearToDate }
    return t.yearToDate + (t.projectedYearEnd - t.yearToDate) * Double(day - done) / Double(n - done)
}

/// "−38%", "+5%", or "—" without last year's data.
private func changeText(_ change: Double?) -> String {
    guard let change else { return "—" }
    let pct = Int((change * 100).rounded())
    return (pct > 0 ? "+" : pct < 0 ? "−" : "") + "\(abs(pct))%"
}

private struct KeyItem<Swatch: View>: View {
    let text: String
    @ViewBuilder var swatch: () -> Swatch

    var body: some View {
        HStack(spacing: 6) {
            swatch()
            Text(text).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
        }
    }
}

private struct DashLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

private struct Stat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 30, weight: .ultraLight)).foregroundStyle(Theme.ink)
            Text(label).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private extension Path {
    init(_ s: Segment) {
        self.init()
        move(to: CGPoint(x: s.a.x, y: s.a.y))
        addLine(to: CGPoint(x: s.b.x, y: s.b.y))
    }

    init(polyline points: [DeetsCore.Point]) {
        self.init()
        guard let first = points.first else { return }
        move(to: CGPoint(x: first.x, y: first.y))
        for p in points.dropFirst() { addLine(to: CGPoint(x: p.x, y: p.y)) }
    }
}

private func dot(_ p: DeetsCore.Point, _ r: CGFloat) -> Path {
    Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
}

private struct MonthLetters: View {
    let centers: [Double]
    let y: CGFloat

    var body: some View {
        ForEach(Array("JFMAMJJASOND".enumerated()), id: \.offset) { i, letter in
            Text(String(letter))
                .font(.system(size: 10, weight: .light))
                .foregroundStyle(Theme.muted)
                .position(x: centers[i], y: y)
        }
    }
}

/// Running total against the plan, with the projection and the three labels. Drag along it and
/// a dot rides each line to the day under your thumb.
private struct YearChart: View {
    let trend: TrendSummary
    @Binding var scrubDay: Int?
    /// Tangerine for Drinks, violet for Meditation.
    var color: Color = Theme.accent
    /// Without a plan there's no dashed line or plan number.
    var showsPlan = true
    var amount: (Double) -> String = Format.amount
    var noun = "standard drinks"

    var body: some View {
        GeometryReader { geo in
            let layout = YearChartLayout(trend: trend, width: geo.size.width, height: geo.size.height, amount: amount)
            let labels = layout.labels.filter { showsPlan || $0.role != .plan }
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    ctx.stroke(Path(Segment(DeetsCore.Point(0, layout.baseline + 0.5), DeetsCore.Point(layout.plotWidth, layout.baseline + 0.5))),
                               with: .color(Theme.line), lineWidth: 1)
                    if showsPlan {
                        ctx.stroke(Path(layout.planLine), with: .color(Theme.ink), style: Theme.planStroke)
                    }
                    // Our estimate from before they started tracking is drawn lighter.
                    let line = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                    let split = min(layout.estimatedPoints, layout.actual.count - 1)
                    if split > 0 {
                        ctx.stroke(Path(polyline: Array(layout.actual[0...split])), with: .color(color.opacity(0.35)), style: line)
                        ctx.stroke(Path(polyline: Array(layout.actual[split...])), with: .color(color), style: line)
                    } else {
                        ctx.stroke(Path(polyline: layout.actual), with: .color(color), style: line)
                    }
                    if let p = layout.projection {
                        ctx.stroke(Path(p), with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 4]))
                    }
                    for label in labels {
                        if let leader = label.leader {
                            ctx.stroke(Path(leader), with: .color(Theme.muted), lineWidth: 0.75)
                        }
                    }
                    if let now = layout.current {
                        ctx.fill(dot(now, 3.5), with: .color(color))
                    }
                    if showsPlan {
                        ctx.fill(dot(layout.planLine.b, 3.5), with: .color(Theme.paper))
                        ctx.stroke(dot(layout.planLine.b, 3.5), with: .color(Theme.ink), lineWidth: 1.25)
                    }
                    if let p = layout.projection {
                        ctx.fill(dot(p.b, 3.5), with: .color(Theme.paper))
                        ctx.stroke(dot(p.b, 3.5), with: .color(color), lineWidth: 1.5)
                    }
                }
                ForEach(labels) { label in
                    ChartLabelView(label: label)
                }
                .opacity(scrubDay == nil ? 1 : 0.25)
                MonthLetters(centers: layout.monthCenters, y: geo.size.height - 6)
                if let day = scrubDay {
                    Canvas { ctx, _ in
                        let x = layout.x(day: Double(day))
                        // Starts below the readout in the top-left corner, so it never runs through it.
                        var rule = Path()
                        rule.move(to: CGPoint(x: x, y: x < 110 ? 52 : 4))
                        rule.addLine(to: CGPoint(x: x, y: layout.baseline))
                        ctx.stroke(rule, with: .color(Theme.muted), lineWidth: 0.75)
                        if showsPlan {
                            let plan = trend.annualPlan * Double(day) / Double(trend.daysInYear)
                            let planDot = DeetsCore.Point(x, layout.y(plan))
                            ctx.fill(dot(planDot, 4), with: .color(Theme.paper))
                            ctx.stroke(dot(planDot, 4), with: .color(Theme.ink), lineWidth: 1.25)
                        }
                        let isPast = day <= trend.daily.count
                        let value = isPast ? trend.daily.prefix(day).reduce(0, +) : projected(trend, day: day)
                        let actualDot = DeetsCore.Point(x, layout.y(value))
                        if isPast {
                            ctx.fill(dot(actualDot, 4.5), with: .color(color))
                        } else {
                            ctx.fill(dot(actualDot, 4), with: .color(Theme.paper))
                            ctx.stroke(dot(actualDot, 4), with: .color(color), lineWidth: 1.5)
                        }
                    }
                    .allowsHitTesting(false)
                    // In the empty corner above the lines, so nothing else on the screen moves.
                    ScrubReadout(trend: trend, day: day, color: color, showsPlan: showsPlan, amount: amount)
                        .padding(.top, 2)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let day = layout.day(atX: min(max(0, Double(drag.location.x)), layout.plotWidth))
                    if day != scrubDay { scrubDay = day }
                }
                .onEnded { _ in scrubDay = nil })
            .sensoryFeedback(.selection, trigger: scrubDay.map { $0 / 7 })
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Running total of \(noun) for \(String(trend.year)): \(amount(trend.yearToDate)) so far\(showsPlan ? " against a plan of \(Format.whole(trend.annualPlan))" : ""), projected to finish at \(Format.whole(trend.projectedYearEnd)).")
    }
}

private struct ChartLabelView: View {
    let label: ChartLabel

    var body: some View {
        let inColumn = label.role != .today
        VStack(alignment: .leading, spacing: 0) {
            Text(label.text)
                .font(.system(size: 11, weight: label.role == .projection ? .medium : .light))
                .foregroundStyle(Theme.ink)
                .frame(height: ChartText.lineHeight)
            if label.role == .plan {
                Text("plan").font(.system(size: 9, weight: .light)).foregroundStyle(Theme.muted).frame(height: 10)
            }
        }
        .fixedSize()
        .shadow(color: Theme.paper, radius: 1)
        .shadow(color: Theme.paper, radius: 1)
        .frame(width: label.frame.width, height: label.frame.height, alignment: inColumn ? .topLeading : .top)
        .offset(x: label.frame.x, y: label.frame.y)
    }
}

/// Each week of the year on the same timeline; future weeks are empty. Drag along it to see a
/// week's total in a box over the chart.
private struct WeeklyChart: View {
    let trend: TrendSummary
    let showWHO: Bool
    @Binding var scrubWeek: Int?
    /// Weeks over the weekly plan: tangerine on Drinks (too much), violet on Meditation (on plan).
    var color: Color = Theme.accent
    var showsPlan = true
    var unit = "drinks"
    var zero = "dry week"
    var amount: (Double) -> String = Format.amount

    /// Where a week sits across the chart, matching the bars.
    private func center(_ w: TrendSummary.Week, width: Double) -> Double {
        min(max(0, (Double(w.offset) + 3.5) / Double(trend.daysInYear) * width), width)
    }

    var body: some View {
        GeometryReader { geo in
            let layout = WeeklyChartLayout(trend: trend, width: geo.size.width, height: geo.size.height)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    func hLine(_ y: Double) -> Path {
                        Path(Segment(DeetsCore.Point(0, y), DeetsCore.Point(layout.plotWidth, y)))
                    }
                    if showWHO {
                        ctx.stroke(hLine(layout.whoY), with: .color(Theme.dot), lineWidth: 1)
                    }
                    if showsPlan {
                        ctx.stroke(hLine(layout.planY), with: .color(Theme.ink), style: Theme.planStroke)
                    }
                    for bar in layout.bars {
                        let r = CGRect(x: bar.frame.x, y: bar.frame.y, width: bar.frame.width, height: bar.frame.height)
                        ctx.fill(Path(r), with: .color((bar.isOver ? color : Theme.dot).opacity(bar.isEstimated ? 0.4 : 1)))
                    }
                    ctx.stroke(Path(polyline: layout.average), with: .color(Theme.ink),
                               style: StrokeStyle(lineWidth: 1.25, lineJoin: .round))
                    ctx.stroke(hLine(layout.baseline + 0.5), with: .color(Theme.line), lineWidth: 1)
                }
                MonthLetters(centers: layout.monthCenters, y: geo.size.height - 7)
                if let i = scrubWeek, trend.weeks.indices.contains(i) {
                    let w = trend.weeks[i]
                    let x = CGFloat(center(w, width: layout.plotWidth))
                    Canvas { ctx, _ in
                        var rule = Path()
                        rule.move(to: CGPoint(x: x, y: 30))
                        rule.addLine(to: CGPoint(x: x, y: layout.baseline))
                        ctx.stroke(rule, with: .color(Theme.ink), lineWidth: 1)
                    }
                    .allowsHitTesting(false)
                    WeekCallout(week: w, plan: trend.weeklyPlan, color: color, unit: unit, zero: zero, amount: amount)
                        .fixedSize()
                        .position(x: min(max(x, 62), geo.size.width - 62), y: 14)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let x = Double(drag.location.x)
                    let distances: [Double] = trend.weeks.map { abs(center($0, width: layout.plotWidth) - x) }
                    let nearest: Int? = distances.indices.min { distances[$0] < distances[$1] }
                    if nearest != scrubWeek { scrubWeek = nearest }
                }
                .onEnded { _ in scrubWeek = nil })
            .sensoryFeedback(.selection, trigger: scrubWeek)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weekly \(unit == "drinks" ? "standard drinks" : unit) for \(String(trend.year))\(showsPlan ? ", against a weekly plan of \(amount(trend.weeklyPlan))" : "").")
    }
}

/// "Week of Mar 9 · 12.4 drinks", in a small dark box.
private struct WeekCallout: View {
    let week: TrendSummary.Week
    let plan: Double
    let color: Color
    let unit: String
    let zero: String
    let amount: (Double) -> String

    var body: some View {
        let text: String = week.isFuture ? "not yet"
            : week.isEstimated ? "about \(amount(week.amount)), estimated"
            : week.amount > 0 ? "\(amount(week.amount)) \(unit)" : zero
        HStack(spacing: 6) {
            Text("Week of \(week.start.shortTitle)").font(.system(size: 12, weight: .light))
            Text(text).font(.system(size: 12, weight: .medium))
                .foregroundStyle(!week.isFuture && Format.isOver(week.amount, plan: plan) ? color : Theme.paper)
        }
        .foregroundStyle(Theme.paper)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.ink))
    }
}
