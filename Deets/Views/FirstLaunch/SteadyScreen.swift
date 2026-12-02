import SwiftUI
import DeetsCore

/// Keep it steady: our best guess at their usual week as one line, with − and + to correct it.
/// There's no plan against today's pace: the line is both.
struct SteadyAdjustScreen: View {
    let model: FirstLaunchModel
    let onStart: () -> Void

    var body: some View {
        if let plan = model.steady {
            VStack(spacing: 0) {
                SteadyHeader(plan: plan)
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    .padding(.bottom, 10)
                    .background(Theme.paper)
                    .overlay(alignment: .bottom) { Hairline() }
                ScrollView {
                    controls(plan)
                        .padding(.horizontal, 24)
                        .padding(.top, 16)
                        .padding(.bottom, 24)
                }
                PrimaryButton(title: "Keep it steady", action: onStart)
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
            }
            .animation(.easeOut(duration: 0.25), value: plan)
        }
    }

    private func update(_ change: (inout SteadyPlan) -> Void) {
        guard var p = model.steady else { return }
        change(&p)
        model.steady = p
    }

    private func controls(_ plan: SteadyPlan) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("This is our best guess at your usual week. If it’s not quite right, adjust it here. Each week we’ll show how you did against it, so you’ll see if you start drifting higher.")
                .font(.system(size: 15, weight: .light))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 16)
            card(title: "Drinks a week", now: Format.amount(plan.guess.total),
                 stepper: GoalStepper(value: Format.amount(plan.weekly),
                                      canLess: plan.canRemoveWeekly, canMore: plan.canAddWeekly,
                                      less: { update { $0.stepWeekly(up: false) } }, more: { update { $0.stepWeekly(up: true) } },
                                      lessLabel: "Half a drink less a week", moreLabel: "Half a drink more a week"))
            card(title: "Dry days a week", now: String(plan.guess.dryDays),
                 stepper: GoalStepper(value: String(plan.dryDays),
                                      canLess: plan.canRemoveDryDay, canMore: plan.canAddDryDay,
                                      less: { update { $0.dryDays -= 1 } }, more: { update { $0.dryDays += 1 } },
                                      lessLabel: "One fewer dry day", moreLabel: "One more dry day"))
            if !plan.occasions.isEmpty {
                SectionLabel("Special occasions").padding(.top, 14)
                Text(plan.occasions.map(\.name).joined(separator: " · "))
                    .font(.system(size: 15, weight: .light))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                Text("Your line already includes them as usual.")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 4)
            }
        }
    }

    private func card(title: String, now: String, stepper: GoalStepper) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 17))
                Text("Our guess \(now)").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
            }
            Spacer()
            stepper
        }
        .padding(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line, lineWidth: 1))
        .padding(.bottom, 12)
    }
}

/// "Your usual", the weekly number, six months of it as one running-total line, and a usual week.
struct SteadyHeader: View {
    let plan: SteadyPlan
    static let days = 26 * 7

    var body: some View {
        let running = plan.runningTotal(days: SteadyHeader.days)
        let end = plan.start.adding(days: SteadyHeader.days)
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel("Your usual · from \(plan.start.shortTitle)")
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Format.amount(plan.weekly)).font(.system(size: 44, weight: .ultraLight)).tracking(-1.5)
                        .contentTransition(.numericText())
                    Text("drinks a week").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
                VStack(alignment: .leading, spacing: 3) {
                    Text(Format.whole(running.last ?? 0)).font(.system(size: 44, weight: .ultraLight)).tracking(-1.5)
                        .contentTransition(.numericText())
                    Text("by \(end.shortTitle)").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
                Spacer()
            }
            .padding(.top, 8)
            OneLineChart(start: plan.start, running: running)
                .frame(height: 130)
                .padding(.top, 8)
            WeekRow(label: "A week", days: plan.week, scale: max(plan.week.max() ?? 0, 0.01))
                .padding(.top, 4)
            HStack(spacing: 0) {
                HStack(spacing: 4) {
                    Circle().stroke(Theme.muted, lineWidth: 1).frame(width: 6, height: 6)
                    Text("dry day")
                }
                .frame(width: 64, alignment: .leading)
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, d in
                    Text(d).frame(maxWidth: .infinity)
                }
            }
            .font(.system(size: 10, weight: .light))
            .foregroundStyle(Theme.muted)
            .accessibilityHidden(true)
        }
    }
}

/// A running total as a single dashed line in ink, with month initials under it.
struct OneLineChart: View {
    let start: Day
    let running: [Double]

    var body: some View {
        Canvas { ctx, size in
            let n = max(1, running.count)
            let pw = size.width - 40
            let b = size.height - 22, h = b - 10
            let top = max(running.last ?? 0, 1) * 1.06
            let x = { (d: Int) in CGFloat(d) / CGFloat(n) * pw }
            let y = { (v: Double) in b - CGFloat(v / top) * h }
            var line = Path()
            line.move(to: CGPoint(x: 0, y: b))
            for (i, v) in running.enumerated() { line.addLine(to: CGPoint(x: x(i + 1), y: y(v))) }
            ctx.stroke(line, with: .color(Theme.ink), style: Theme.planStroke)
            var axis = Path()
            axis.move(to: CGPoint(x: 0, y: b + 0.5))
            axis.addLine(to: CGPoint(x: pw, y: b + 0.5))
            ctx.stroke(axis, with: .color(Theme.line), lineWidth: 1)
            let last = running.last ?? 0
            let endPoint = CGPoint(x: x(n), y: y(last))
            let r = CGRect(x: endPoint.x - 3.5, y: endPoint.y - 3.5, width: 7, height: 7)
            ctx.fill(Path(ellipseIn: r), with: .color(Theme.paper))
            ctx.stroke(Path(ellipseIn: r), with: .color(Theme.ink), lineWidth: 1.25)
            ctx.draw(Text(Format.whole(last)).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink),
                     at: CGPoint(x: endPoint.x + 8, y: endPoint.y), anchor: .leading)
            var d = 0
            while d < n {
                let day = start.adding(days: d)
                let next = Day(year: day.month == 12 ? day.year + 1 : day.year, month: day.month % 12 + 1, day: 1)
                let e = min(n, start.days(to: next))
                if e - d >= 10 {
                    let letter = String(Array("JFMAMJJASOND")[day.month - 1])
                    ctx.draw(Text(letter).font(.system(size: 10, weight: .light)).foregroundStyle(Theme.muted),
                             at: CGPoint(x: x(d + (e - d) / 2), y: b + 14))
                }
                d = max(e, d + 1)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("At your usual week, about \(Format.whole(running.last ?? 0)) drinks by \(start.adding(days: running.count).shortTitle).")
    }
}
