import SwiftUI
import SwiftData
import DeetsCore

/// Today when there's a plan: the last 7 days against it, where the plan is (a step, or the rules),
/// and the time since it started; then what they said they want.
struct TodayPlanBlocks: View {
    let plan: DrinkingPlan
    let record: PlanRecord
    let totals: DayTotals
    let checks: [RuleCheck]
    let today: Day
    var onAdjust: () -> Void = {}

    var body: some View {
        let t = PlanToday(plan: plan, totals: totals, today: today)
        let scale = DotScale(values: (0..<91).map { totals[today.adding(days: -$0)] })
        VStack(alignment: .leading, spacing: 0) {
            PeriodBlock(title: "Last 7 days", note: dryNote(t),
                        window: t.last7, numberSize: 72) {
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
            // Tap the plan to adjust it.
            Button(action: onAdjust) {
                VStack(alignment: .leading, spacing: 0) {
                    switch plan {
                    case .steps(let p): StepBlock(plan: p, today: t, now: today)
                    case .rules(let r): RulesBlock(rules: r, today: today, checks: checks)
                    case .steady(let p): SteadyBlock(plan: p, today: t, now: today)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Adjust your plan")
            Spacer(minLength: 16)
            PeriodBlock(title: "Since \(plan.start.shortTitle)", note: t.sinceNote, window: t.sinceStart, numberSize: 44) {
                EmptyView()
            }
            let why = record.answers.why.trimmingCharacters(in: .whitespacesAndNewlines)
            if !why.isEmpty {
                Text("You said: “\(why)”")
                    .font(.system(size: 14, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(2)
                    .padding(.top, 16)
            }
        }
    }
}

extension TodayPlanBlocks {
    /// "1 of 2 dry days", or "3 dry days · plan 2" once they've kept more than the plan asks.
    func dryNote(_ t: PlanToday) -> String {
        // The plan's dry days for a week, also in a first week that started partway through.
        let goal: Int
        switch plan {
        case .steps:
            goal = t.tracker.progress?.dryDays ?? t.dryPlanned
        case .steady(let s):
            goal = s.dryDays
        case .rules(let r):
            goal = (0..<7).filter { r.ruleSaysDry(today.adding(days: $0 - 6)) }.count
        }
        let kept = t.dryKept
        if kept <= goal { return "\(kept) of \(goal) dry day\(goal == 1 ? "" : "s")" }
        return "\(kept) dry day\(kept == 1 ? "" : "s") · plan \(goal)"
    }
}

/// "Your plan · Step 2 of 5": this step's weekly amount and dry days, the staircase with each
/// finished week marked, and what's next.
struct StepBlock: View {
    let plan: StagedPlan
    let today: PlanToday
    let now: Day

    var body: some View {
        let progress = today.tracker.progress
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel("Your plan")
                Spacer()
                if let progress {
                    Text("Step \(progress.step) of \(progress.of)").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
            }
            if let progress {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(Format.amount(progress.weekly))
                        .font(.system(size: 44, weight: .ultraLight))
                        .tracking(-1.8)
                    Text("a week · \(progress.dryDays) dry day\(progress.dryDays == 1 ? "" : "s")")
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(Theme.muted)
                }
                .padding(.top, 6)
                .accessibilityElement(children: .combine)
                Staircase(plan: plan, today: today, now: now)
                    .frame(height: 56)
                    .padding(.top, 8)
                Text(caption(progress))
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
    }

    private func caption(_ p: PlanTracker.Progress) -> String {
        if p.done { return "You’ve reached your plan. It holds here from now on." }
        if today.tracker.weeksHeld > 0, let last = today.weeks.last, Format.isOver(last.amount, plan: last.plan) {
            return "Last week went a little over, so this step waits a week. No rush."
        }
        guard let next = p.next, let start = p.nextStart else { return "" }
        return "Next: \(Format.amount(next.weekly)) a week from \(start.shortTitle), if this week comes in at or under the plan."
    }
}

/// The plan's weekly amounts as a dashed staircase (as it's played out, so a held week shows as a
/// longer tread), each finished week as a short orange mark, and a dot for this week.
struct Staircase: View {
    let plan: StagedPlan
    let today: PlanToday
    let now: Day

    var body: some View {
        let tracker = today.tracker
        let weeks = max(plan.totalWeeks + tracker.weeksHeld, today.weeks.count + 1)
        let planned = (0..<weeks).map { cw in plan.week(at: tracker.planWeek(calendarWeek: cw)).reduce(0, +) }
        WeeksChart(planned: planned, actual: today.weeks.map(\.amount), floor: plan.now.total,
                   currentWeek: Double(plan.start.days(to: now)) / 7, label: label)
    }

    private var label: String {
        let steps = plan.steps
        guard let first = steps.first, let last = steps.last else { return "Your plan" }
        return "Plan steps from \(Format.amount(first.weekly)) down to \(Format.amount(last.weekly)) a week."
    }
}

/// Weekly amounts: the plan as a dashed line in ink (a staircase when it steps down), each finished
/// week as a short orange mark, and a ring for this week.
struct WeeksChart: View {
    let planned: [Double]
    let actual: [Double]
    /// The y axis reaches at least this high.
    let floor: Double
    let currentWeek: Double
    let label: String

    var body: some View {
        Canvas { ctx, size in
            let weeks = max(1, planned.count)
            let top = max(floor, planned.max() ?? 0, actual.max() ?? 0) * 1.05
            let b = size.height - 4, h = size.height - 8
            let x = { (w: Double) in 5 + CGFloat(w / Double(weeks)) * (size.width - 10) }
            let y = { (v: Double) in b - CGFloat(v / max(top, 0.1)) * h }
            var line = Path()
            for (w, v) in planned.enumerated() {
                if w == 0 { line.move(to: CGPoint(x: 0, y: y(v))) } else { line.addLine(to: CGPoint(x: x(Double(w)), y: y(v))) }
                line.addLine(to: CGPoint(x: x(Double(w + 1)), y: y(v)))
            }
            ctx.stroke(line, with: .color(Theme.ink), style: Theme.planStroke)
            for (w, amount) in actual.enumerated() {
                var mark = Path()
                mark.move(to: CGPoint(x: x(Double(w) + 0.1), y: y(amount)))
                mark.addLine(to: CGPoint(x: x(Double(w) + 0.9), y: y(amount)))
                ctx.stroke(mark, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
            if currentWeek >= 0, currentWeek < Double(weeks), !planned.isEmpty {
                let v = planned[min(planned.count - 1, Int(currentWeek))]
                let r = CGRect(x: x(currentWeek) - 4, y: y(v) - 4, width: 8, height: 8)
                ctx.fill(Path(ellipseIn: r), with: .color(Theme.paper))
                ctx.stroke(Path(ellipseIn: r), with: .color(Theme.ink), lineWidth: 1.5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
    }
}

/// "Your usual · Maintaining": the usual week, each finished week against it, and how last week went.
struct SteadyBlock: View {
    let plan: SteadyPlan
    let today: PlanToday
    let now: Day

    var body: some View {
        let weeks = max(12, today.weeks.count + 4)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel("Your usual")
                Spacer()
                Text("Maintaining").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Format.amount(plan.weekly))
                    .font(.system(size: 44, weight: .ultraLight))
                    .tracking(-1.8)
                Text("a week · \(plan.dryDays) dry day\(plan.dryDays == 1 ? "" : "s")")
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.top, 6)
            .accessibilityElement(children: .combine)
            // The line includes special occasions, week by week.
            WeeksChart(planned: (0..<weeks).map { w in today.weeks.indices.contains(w) ? today.weeks[w].plan : plan.weekly },
                       actual: today.weeks.map(\.amount), floor: plan.weekly,
                       currentWeek: Double(plan.start.days(to: now)) / 7,
                       label: "Your usual week, \(Format.amount(plan.weekly)) drinks, with each finished week against it.")
                .frame(height: 56)
                .padding(.top, 8)
            Text(caption)
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
    }

    private var caption: String {
        guard let last = today.weeks.last else { return "Each week we’ll show how you did against your usual." }
        if Format.isOver(last.amount, plan: last.plan) {
            return "Last week was \(Format.amount(last.amount - last.plan)) over your usual."
        }
        return "Last week was at or under your usual. Steady."
    }
}

/// "Your rules": the rules in a sentence, whether today is a dry day, and how the other rules are going.
struct RulesBlock: View {
    let rules: RulesPlan
    let today: Day
    let checks: [RuleCheck]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel("Your rules")
                Spacer()
                Text(nextDry).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
            }
            Text(PlanSuggestion.text(for: rules).suggest)
                .font(.system(size: 17, weight: .light))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            if let limit = rules.dailyLimit {
                Text("No more than \(Format.plain(limit)) on any day.")
                    .font(.system(size: 15, weight: .light))
                    .padding(.top, 4)
            }
            ForEach(rules.habits, id: \.self) { h in
                HStack {
                    Text(h.text).font(.system(size: 15, weight: .light))
                    Spacer()
                    Text(adherence(h)).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
                .padding(.top, 6)
            }
        }
    }

    private var nextDry: String {
        if rules.isPlannedDry(on: today) { return "Today is a dry day" }
        for i in 1...60 {
            let d = today.adding(days: i)
            if rules.isPlannedDry(on: d) { return i == 1 ? "Tomorrow is a dry day" : "Next dry day: \(d.weekdayName) \(d.shortTitle)" }
        }
        return ""
    }

    private func adherence(_ h: HabitRule) -> String {
        guard h.tracking == .checkIn else { return "From your log times" }
        let k = PlanRecordStore.kept(h.text, in: checks)
        return k.of == 0 ? "Asked at bedtime" : "\(k.kept) of \(k.of) nights"
    }
}

/// For people without a plan yet (everyone who started before plans existed).
struct MakePlanRow: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Make a plan").font(.system(size: 16))
                    Text("A few questions, then a plan that steps down or rules to live by.")
                        .font(.system(size: 13, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
            .overlay(alignment: .top) { Hairline() }
        }
        .buttonStyle(.plain)
    }
}
