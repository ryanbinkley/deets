import SwiftUI
import SwiftData
import DeetsCore

/// The year so far against the plan, the projection to Dec 31, and each week of the year.
struct TrendsView: View {
    @Query private var entries: [Entry]
    @Query private var plans: [YearPlan]
    @Query private var records: [PlanRecord]
    @AppStorage("showWHO") private var showWHO = true

    /// The year's plan: from the drinking plan when there is one, otherwise the number set in Settings.
    private func annualPlan(_ year: Int, totals: DayTotals, today: Day) -> Double {
        if let current = PlanRecordStore.current(records) {
            return PlanTracker(plan: current.plan, totals: totals, today: today).yearTotal(year, totals: totals)
        }
        return PlanStore.amount(for: year, in: plans)
    }

    var body: some View {
        let today = AppClock.today
        let year = today.year
        let totals = entries.totals
        let t = TrendSummary(totals: totals, annualPlan: annualPlan(year, totals: totals, today: today),
                             year: year, today: today)
        let diff = Int(t.projectedDifference.rounded())

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Trends").font(.system(size: 17, weight: .semibold))
                    Spacer()
                    Text(String(year)).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.muted)
                }
                .foregroundStyle(Theme.ink)
                .frame(height: 44)

                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(Format.whole(t.projectedYearEnd))
                        .font(.system(size: 72, weight: .ultraLight))
                        .tracking(-3)
                        .foregroundStyle(Theme.accent)
                    Text("projected").font(.system(size: 17, weight: .light)).foregroundStyle(Theme.muted)
                }
                .padding(.top, 10)
                Text("At your last 13 weeks’ pace of \(String(format: "%.1f", t.weeklyPace)) a week, you’ll finish the year \(Format.whole(Double(abs(diff)))) \(diff > 0 ? "over" : "under") your plan.")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .lineSpacing(3)
                    .padding(.top, 8)

                YearChart(trend: t)
                    .frame(height: 190)
                    .padding(.top, 14)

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
                WeeklyChart(trend: t, showWHO: showWHO)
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

/// Running total against the plan, with the projection and the three labels.
private struct YearChart: View {
    let trend: TrendSummary

    var body: some View {
        GeometryReader { geo in
            let layout = YearChartLayout(trend: trend, width: geo.size.width, height: geo.size.height)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    ctx.stroke(Path(Segment(DeetsCore.Point(0, layout.baseline + 0.5), DeetsCore.Point(layout.plotWidth, layout.baseline + 0.5))),
                               with: .color(Theme.line), lineWidth: 1)
                    ctx.stroke(Path(layout.planLine), with: .color(Theme.ink), style: Theme.planStroke)
                    ctx.stroke(Path(polyline: layout.actual), with: .color(Theme.accent),
                               style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    if let p = layout.projection {
                        ctx.stroke(Path(p), with: .color(Theme.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 4]))
                    }
                    for label in layout.labels {
                        if let leader = label.leader {
                            ctx.stroke(Path(leader), with: .color(Theme.muted), lineWidth: 0.75)
                        }
                    }
                    if let now = layout.current {
                        ctx.fill(dot(now, 3.5), with: .color(Theme.accent))
                    }
                    ctx.fill(dot(layout.planLine.b, 3.5), with: .color(Theme.paper))
                    ctx.stroke(dot(layout.planLine.b, 3.5), with: .color(Theme.ink), lineWidth: 1.25)
                    if let p = layout.projection {
                        ctx.fill(dot(p.b, 3.5), with: .color(Theme.paper))
                        ctx.stroke(dot(p.b, 3.5), with: .color(Theme.accent), lineWidth: 1.5)
                    }
                }
                ForEach(layout.labels) { label in
                    ChartLabelView(label: label)
                }
                MonthLetters(centers: layout.monthCenters, y: geo.size.height - 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Running total for \(String(trend.year)): \(Format.amount(trend.yearToDate)) so far against a plan of \(Format.whole(trend.annualPlan)), projected to finish at \(Format.whole(trend.projectedYearEnd)).")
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

/// Each week of the year on the same timeline; future weeks are empty.
private struct WeeklyChart: View {
    let trend: TrendSummary
    let showWHO: Bool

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
                    ctx.stroke(hLine(layout.planY), with: .color(Theme.ink), style: Theme.planStroke)
                    for bar in layout.bars {
                        let r = CGRect(x: bar.frame.x, y: bar.frame.y, width: bar.frame.width, height: bar.frame.height)
                        ctx.fill(Path(r), with: .color(bar.isOver ? Theme.accent : Theme.dot))
                    }
                    ctx.stroke(Path(polyline: layout.average), with: .color(Theme.ink),
                               style: StrokeStyle(lineWidth: 1.25, lineJoin: .round))
                    ctx.stroke(hLine(layout.baseline + 0.5), with: .color(Theme.line), lineWidth: 1)
                }
                MonthLetters(centers: layout.monthCenters, y: geo.size.height - 7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weekly standard drinks for \(String(trend.year)), against a weekly plan of \(Format.amount(trend.weeklyPlan)).")
    }
}
