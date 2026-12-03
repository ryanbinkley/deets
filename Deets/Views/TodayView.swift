import SwiftUI
import SwiftData
import DeetsCore

/// Three rows (last 7 days, last 30 days, year to date), each an amount against its plan,
/// and one button to log a drink.
struct TodayView: View {
    @Query private var entries: [Entry]
    @Query private var plans: [YearPlan]
    @Query private var records: [PlanRecord]
    @Query private var checks: [RuleCheck]
    let onLog: () -> Void
    let onSettings: () -> Void
    let onMakePlan: () -> Void
    var onAdjustPlan: () -> Void = {}

    var body: some View {
        let today = AppClock.today
        let totals = entries.totals
        let plan = PlanStore.amount(for: today.year, in: plans)
        let s = PlanSummary(totals: totals, annualPlan: plan, today: today)
        let scale = DotScale(values: totals.values(inYear: today.year))

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Deets").font(.system(size: 17, weight: .semibold))
                Spacer()
                Button(action: onSettings) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 18, weight: .light))
                        .frame(width: 44, height: 44, alignment: .trailing)
                }
                .accessibilityLabel("Settings")
            }
            .foregroundStyle(Theme.ink)
            Text(today.longTitle)
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Theme.muted)

            Spacer(minLength: 16)
            if let current = PlanRecordStore.current(records) {
                TodayPlanBlocks(plan: current.plan, record: current.record, totals: totals, checks: checks, today: today,
                                onAdjust: onAdjustPlan)
            } else {
                yearBlocks(s, totals: totals, scale: scale, today: today)
                MakePlanRow(action: onMakePlan).padding(.top, 16)
            }
            Spacer(minLength: 24)

            Button(action: onLog) {
                HStack(spacing: 10) {
                    Text("+").font(.system(size: 24, weight: .ultraLight)).foregroundStyle(Theme.accent)
                    Text("Log a drink").font(.system(size: 17))
                }
                .frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(Theme.paper)
                .background(Capsule().fill(Theme.ink))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Log a drink")
            .padding(.bottom, 20)
        }
        .padding(.horizontal, 24)
    }

    /// Without a plan: the year's plan in three windows.
    @ViewBuilder private func yearBlocks(_ s: PlanSummary, totals: DayTotals, scale: DotScale, today: Day) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PeriodBlock(title: "Last 7 days", note: streakNote(s), window: s.last7, numberSize: 72) {
                let days = (0..<7).map { today.adding(days: $0 - 6) }
                DotStrip(values: days.dropLast().map { totals[$0] }, today: totals[today], scale: scale, style: .week)
                    .padding(.top, 6)
                HStack(spacing: 0) {
                    ForEach(days, id: \.self) { day in
                        Text(day.initial)
                            .font(.system(size: 11))
                            .foregroundStyle(day == today ? Theme.ink : Theme.muted)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            Spacer(minLength: 16)
            PeriodBlock(title: "Last 30 days", note: "\(s.dryDaysLast30) dry day\(s.dryDaysLast30 == 1 ? "" : "s")",
                        window: s.last30, numberSize: 44) {
                let start = today.adding(days: -29)
                DotStrip(values: (0..<29).map { totals[start.adding(days: $0)] }, today: totals[today], scale: scale, style: .month)
                    .padding(.top, 6)
                HStack {
                    Text(start.shortTitle).foregroundStyle(Theme.muted)
                    Spacer()
                    Text("Today").foregroundStyle(Theme.ink)
                }
                .font(.system(size: 11))
            }
            Spacer(minLength: 16)
            PeriodBlock(title: "\(String(today.year)) YTD", note: yearNote(s), window: s.yearToDate, numberSize: 44) {
                EmptyView()
            }
        }
    }

    private func streakNote(_ s: PlanSummary) -> String {
        if s.dryStreak > 0 { return "\(s.dryStreak)-day dry streak" }
        return s.drankYesterday ? "Drank yesterday" : ""
    }

    private func yearNote(_ s: PlanSummary) -> String {
        let diff = Int(s.projectedDifference.rounded())
        let size = abs(diff) >= 1000 ? Format.amount(Double(abs(diff))) : String(abs(diff))
        return "\(size) \(diff > 0 ? "over" : "under") by Dec 31"
    }
}

/// Header, big number "of" plan, the plan bar, then whatever strip goes underneath.
struct PeriodBlock<Strip: View>: View {
    let title: String
    let note: String
    let window: PlanSummary.Window
    let numberSize: CGFloat
    @ViewBuilder var strip: () -> Strip

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel(title)
                Spacer()
                Text(note).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Format.amount(window.amount))
                    .font(.system(size: numberSize, weight: .ultraLight))
                    .tracking(-numberSize * 0.04)
                    .foregroundStyle(window.isOver ? Theme.accent : Theme.ink)
                Text("of \(Format.amount(window.plan))")
                    .font(.system(size: numberSize > 60 ? 17 : 15, weight: .light))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.top, 6)
            .accessibilityElement(children: .combine)
            PlanBar(amount: window.amount, plan: window.plan, isOver: window.isOver)
                .padding(.top, 12)
            strip()
        }
    }
}

/// The plan sits at the 80% tick. Black fill under plan; orange past the tick when over
/// (to scale up to 25% over, then full).
struct PlanBar: View {
    let amount: Double
    let plan: Double
    let isOver: Bool

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let fraction = plan > 0 ? min(amount / plan * 0.8, 1) : (amount > 0 ? 1 : 0)
            ZStack(alignment: .leading) {
                Rectangle().fill(Theme.line).frame(height: 2)
                Rectangle().fill(isOver ? Theme.accent : Theme.ink).frame(width: width * fraction, height: 2)
                Rectangle().fill(Theme.accent).frame(width: 1, height: 12).offset(x: width * 0.8)
            }
            .frame(height: 12)
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

/// A row of day dots: dry days small, drinking days sized by amount, today ringed at the right.
struct DotStrip: View {
    enum Style { case week, month }
    /// Finished days, oldest first.
    let values: [Double]
    let today: Double
    let scale: DotScale
    let style: Style

    var body: some View {
        Canvas { ctx, size in
            let n = values.count + 1
            let pitch = size.width / CGFloat(n)
            let cy = size.height / 2
            func circle(_ cx: CGFloat, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            }
            for (i, v) in values.enumerated() {
                let cx = pitch * (CGFloat(i) + 0.5)
                if v > 0 {
                    ctx.fill(circle(cx, CGFloat(scale.radius(v))), with: .color(Theme.accent))
                } else if style == .week {
                    ctx.stroke(circle(cx, 3.5), with: .color(Theme.muted), lineWidth: 1)
                } else {
                    ctx.fill(circle(cx, 1.4), with: .color(Theme.dot))
                }
            }
            let cx = pitch * (CGFloat(n) - 0.5)
            if today > 0 {
                ctx.fill(circle(cx, CGFloat(scale.radius(today))), with: .color(Theme.accent))
            } else {
                ctx.stroke(circle(cx, style == .week ? 4.5 : 4), with: .color(Theme.ink), lineWidth: 1.5)
            }
        }
        .frame(height: 24)
        .accessibilityHidden(true)
    }
}
