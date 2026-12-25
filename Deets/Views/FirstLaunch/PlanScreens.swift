import SwiftUI
import DeetsCore

// MARK: - The plan in plain English

/// "You told us…", then the suggestion in a sentence and three big numbers. For rules there's a
/// box to add or change a rule before the calendar.
struct PlanSummaryScreen: View {
    let model: FirstLaunchModel
    let onNext: () -> Void
    @FocusState private var changeFocused: Bool

    private var isRules: Bool { model.step == .rulesSummary }
    private var text: PlanSuggestion.Text? {
        if isRules { return model.rules.map { PlanSuggestion.text(for: $0) } }
        return model.staged.map { PlanSuggestion.text(for: $0) }
    }

    var body: some View {
        FlowScreen {
            VStack(alignment: .leading, spacing: 0) {
                if !model.want.isEmpty {
                    SectionLabel("You told us")
                    Text(model.want)
                        .font(.system(size: 24, weight: .light))
                        .tracking(-0.3)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                        .padding(.bottom, 28)
                }
                if let t = text {
                    SectionLabel(t.heading)
                    Text(t.suggest)
                        .font(.system(size: 17, weight: .light))
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                    Text(t.extra)
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                    Hairline().padding(.top, 26)
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(t.numbers.enumerated()), id: \.offset) { _, n in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(n.value).font(.system(size: 44, weight: .ultraLight)).tracking(-1.5)
                                Text(n.label).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.top, 18)
                }
                if isRules {
                    Text("Anything to add or change?").font(.system(size: 15)).padding(.top, 24)
                    TextField("Three dry days instead of two, or no drinking during Lent…",
                              text: Binding(get: { model.rulesChange }, set: { model.rulesChange = $0 }), axis: .vertical)
                        .font(.system(size: 15, weight: .light))
                        .lineLimit(3...6)
                        .focused($changeFocused)
                        .tint(Theme.accent)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(changeFocused ? Theme.ink : Theme.line, lineWidth: 1))
                        .padding(.top, 8)
                    Text("We’ll build it into the rules on the next screen.")
                        .font(.system(size: 13, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .padding(.top, 6)
                }
                if Testing.shares && !model.editing {
                    TestingFeedbackBox(text: Binding(get: { model.planFeedback }, set: { model.planFeedback = $0 }))
                        .padding(.top, 28)
                }
            }
        } buttons: {
            PrimaryButton(title: isRules ? "Review and adjust the rules" : "Review and adjust the plan") {
                changeFocused = false
                onNext()
            }
        }
    }
}

// MARK: - The plan adjuster

/// Running totals and a week now and at the end stay pinned at the top, so every slider and button
/// visibly moves them. Each change has a goal (− and +) and a pace (how long that stage takes).
struct PlanAdjustScreen: View {
    let model: FirstLaunchModel
    let onStart: () -> Void
    @State private var window: PlanWindow = .ahead

    var body: some View {
        if let plan = model.staged {
            VStack(spacing: 0) {
                PlanHeader(plan: plan, today: model.today, window: $window)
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
                PrimaryButton(title: model.editing ? "Save changes" : "Start this plan", action: onStart)
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
            }
            .animation(.easeOut(duration: 0.25), value: plan)
            .animation(.easeOut(duration: 0.25), value: window)
        }
    }

    private func update(_ change: (inout StagedPlan) -> Void) {
        guard var p = model.staged else { return }
        change(&p)
        model.staged = p
    }

    @ViewBuilder private func controls(_ plan: StagedPlan) -> some View {
        let stages = plan.stages
        VStack(alignment: .leading, spacing: 0) {
            if plan.gentleOnly {
                Text("Each change takes at least a month until you’ve talked to a doctor.")
                    .font(.system(size: 14, weight: .light))
                    .foregroundStyle(Theme.accent)
                    .padding(.bottom, 14)
            }
            goalCard(plan, stage: stages[0], index: 0, order: "First", title: "Dry days a week",
                     now: String(plan.now.dryDays), goal: String(plan.dryGoal),
                     canLess: plan.canRemoveDryDay, canMore: plan.canAddDryDay,
                     less: { update { $0.dryGoal -= 1 } }, more: { update { $0.dryGoal += 1 } },
                     lessLabel: "One fewer dry day", moreLabel: "One more dry day")
            goalCard(plan, stage: stages[1], index: 1, order: "Then", title: "Biggest day",
                     now: Format.plain(rounded(plan.now.biggest)), goal: Format.plain(plan.biggestGoal),
                     canLess: plan.canLowerBiggest, canMore: plan.canRaiseBiggest,
                     less: { update { $0.stepBiggest(up: false) } }, more: { update { $0.stepBiggest(up: true) } },
                     lessLabel: "Lower the biggest-day limit by half a drink", moreLabel: "Raise the biggest-day limit by half a drink")
            goalCard(plan, stage: stages[2], index: 2, order: "Last", title: "Drinks a week",
                     now: Format.amount(plan.now.total), goal: Format.amount(plan.goalTotal),
                     canLess: plan.canRemoveWeekly, canMore: plan.canAddWeekly,
                     less: { update { $0.stepWeekly(up: false) } }, more: { update { $0.stepWeekly(up: true) } },
                     lessLabel: "Half a drink less a week", moreLabel: "Half a drink more a week")
            Text("One change at a time: each starts when the one before it ends. Drinks a week is what your week adds up to at the end, so more dry days or a lower limit bring it down too.")
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Theme.muted)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
            if let note = plan.limitNote {
                Text(note)
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            if !plan.occasions.isEmpty { occasions(plan) }
            stepsList(plan)
            Text("If a week goes over, the next step waits a week. If life gets in the way, the plan waits for you.")
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Theme.muted)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
    }

    private func rounded(_ x: Double) -> Double { (x * 10).rounded() / 10 }

    private func goalCard(_ plan: StagedPlan, stage: StagedPlan.Stage, index: Int, order: String, title: String,
                          now: String, goal: String, canLess: Bool, canMore: Bool,
                          less: @escaping () -> Void, more: @escaping () -> Void,
                          lessLabel: String, moreLabel: String) -> some View {
        let pace = plan.effectivePaces[index]
        let minIndex = plan.gentleOnly ? Pace.gentleMinimumIndex : 0
        let top = Double(Pace.spans.count - 1 - minIndex)
        let from = plan.start.adding(days: stage.startWeek * 7), to = plan.start.adding(days: (stage.startWeek + stage.weeks) * 7)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel(order)
                Spacer()
                Text("\(from.shortTitle) – \(to.shortTitle)\(stage.changes ? "" : " · no change")")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 17))
                    Text("Now \(now)").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
                Spacer()
                GoalStepper(value: goal, canLess: canLess, canMore: canMore, less: less, more: more,
                            lessLabel: lessLabel, moreLabel: moreLabel)
            }
            .padding(.top, 10)
            HStack(alignment: .firstTextBaseline) {
                Text("Pace").font(.system(size: 14, weight: .light))
                Spacer()
                Text("\(Pace.words[pace]) · \(Pace.spanNames[pace])").font(.system(size: 15, weight: .medium))
            }
            .padding(.top, 14)
            Slider(value: Binding(get: { Double(Pace.spans.count - 1 - pace) },
                                  set: { v in update { $0.paces[index] = Pace.spans.count - 1 - Int(v.rounded()) } }),
                   in: 0...top, step: 1)
                .tint(Theme.accent)
                .accessibilityLabel("\(title) pace")
                .accessibilityValue("\(Pace.words[pace]), \(Pace.spanNames[pace])")
            HStack {
                Text("gentle")
                Spacer()
                Text("quick")
            }
            .font(.system(size: 12, weight: .light))
            .foregroundStyle(Theme.muted)
            .accessibilityHidden(true)
        }
        .padding(16)
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line, lineWidth: 1))
        .padding(.bottom, 12)
    }

    private func occasions(_ plan: StagedPlan) -> some View {
        let keep = Int((plan.occasionKeep * 100).rounded())
        let shown = keep == 0 ? "No extra" : keep == 100 ? "As usual" : "\(keep)% of the usual extra"
        return VStack(alignment: .leading, spacing: 0) {
            SectionLabel("Special occasions").padding(.top, 26)
            Text(plan.occasions.map(\.name).joined(separator: " · "))
                .font(.system(size: 15, weight: .light))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            HStack(alignment: .firstTextBaseline) {
                Text("How much extra").font(.system(size: 14, weight: .light))
                Spacer()
                Text(shown).font(.system(size: 15, weight: .medium))
            }
            .padding(.top, 14)
            Slider(value: Binding(get: { plan.occasionKeep * 100 }, set: { v in update { $0.occasionKeep = (v / 10).rounded() / 10 } }),
                   in: 0...100, step: 10)
                .tint(Theme.accent)
                .accessibilityLabel("How much extra on special occasions")
                .accessibilityValue(shown)
            HStack { Text("none"); Spacer(); Text("as usual") }
                .font(.system(size: 12, weight: .light))
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            Text("From your answers. They stay as they are unless you slide this down, so the plan leaves room to enjoy them.")
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
    }

    private func stepsList(_ plan: StagedPlan) -> some View {
        let all = plan.steps
        var rows: [StagedPlan.Step?] = all.map { Optional($0) }
        if all.count > 6 { rows = [all[0], all[1], all[2], nil, all[all.count - 1]] }
        return VStack(alignment: .leading, spacing: 0) {
            SectionLabel("Steps").padding(.top, 26).padding(.bottom, 6)
            Hairline()
            ForEach(Array(rows.enumerated()), id: \.offset) { _, s in
                HStack {
                    if let s {
                        Text(s.start == plan.start ? "Now" : s.start.shortTitle)
                            .frame(width: 70, alignment: .leading)
                        Text("\(Format.amount(s.weekly)) a week")
                        Spacer()
                        Text("\(s.dryDays) dry · \(Format.amount(s.biggest)) max").foregroundStyle(Theme.muted)
                    } else {
                        Text("…").foregroundStyle(Theme.muted)
                    }
                }
                .font(.system(size: 15, weight: .light))
                .frame(minHeight: 40)
                .overlay(alignment: .bottom) { Hairline() }
            }
        }
    }
}

/// To Feb 23 · Rest of 2026 · 2027, then "Your plan · Dec 2 to Mar 2" (or the rest of the year, or
/// all of next year), the two totals over that stretch, the running-total chart and a week now and
/// at the end.
struct PlanHeader: View {
    let plan: StagedPlan
    let today: Day
    @Binding var window: PlanWindow

    var body: some View {
        let range = window.range(start: plan.start, naturalDays: plan.naturalDays, today: today)
        let series = PlanSeries(plan, range: range, frameDays: window == .ahead ? max(26, plan.totalWeeks) * 7 : range.days)
        let end = window == .ahead ? plan.endDay : range.last
        VStack(alignment: .leading, spacing: 0) {
            PlanWindowChips(window: $window, ahead: "To \(plan.endDay.shortTitle)", today: today)
            SectionLabel("Your plan · \(window == .ahead ? "\(plan.start.shortTitle) to \(plan.endDay.shortTitle)" : window.span(range))")
                .padding(.top, 4)
            HStack(alignment: .top, spacing: 28) {
                total(Format.whole(series.planTotal), "on your plan", Theme.ink)
                total(Format.whole(series.paceTotal), "at today’s pace", Theme.accent)
                Spacer()
            }
            .padding(.top, 8)
            RunningTotalChart(series: series, end: end)
                .frame(height: 150)
                .padding(.top, 8)
            VStack(spacing: 2) {
                WeekRow(label: "Now", days: plan.now.days, scale: plan.now.biggest)
                WeekRow(label: "By \(plan.endDay.shortTitle)", days: plan.goalWeek, scale: plan.now.biggest)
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
            .padding(.top, 6)
        }
    }

    private func total(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(.system(size: 44, weight: .ultraLight)).tracking(-1.5).foregroundStyle(color)
                .contentTransition(.numericText())
            Text(label).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Cumulative drinks on the plan and at today's pace, day by day, over a stretch of the plan.
struct PlanSeries {
    let start: Day
    let days: Int
    /// The x axis: six months, or longer for longer plans, over the plan's own stretch; the range otherwise.
    let frameDays: Int
    let plan: [Double]
    let pace: [Double]
    /// Today's pace over the whole frame, so the y axis doesn't jump around as the plan's length changes.
    let paceFrame: Double

    init(_ p: StagedPlan, range: PlanWindow.Range, frameDays frame: Int) {
        start = range.start
        days = range.days
        frameDays = max(frame, range.days)
        var a = 0.0, b = 0.0, f = 0.0
        var planOut: [Double] = [], paceOut: [Double] = []
        for i in 0..<frameDays {
            let d = p.start.adding(days: i)
            let u = p.usual(on: d)
            f += u
            if i < days {
                a += p.allowance(on: d) ?? 0
                b += u
                planOut.append(a)
                paceOut.append(b)
            }
        }
        plan = planOut
        pace = paceOut
        paceFrame = f
    }

    var planTotal: Double { plan.last ?? 0 }
    var paceTotal: Double { pace.last ?? 0 }
    var whoTotal: Double { WHO.weeklyLowRisk / 7 * Double(days) }
}

struct RunningTotalChart: View {
    let series: PlanSeries
    let end: Day

    var body: some View {
        Canvas { ctx, size in
            let labelRoom: CGFloat = 44
            let pw = size.width - labelRoom
            let b: CGFloat = size.height - 22, h: CGFloat = b - 10
            let maxV = max(series.paceFrame, series.paceTotal, series.planTotal, series.whoTotal, 1) * 1.06
            let x = { (d: Int) in CGFloat(d) / CGFloat(series.frameDays) * pw }
            let y = { (v: Double) in b - CGFloat(v / maxV) * h }
            let xEnd = x(series.days)

            func line(_ c: [Double]) -> Path {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: b))
                for (i, v) in c.enumerated() { p.addLine(to: CGPoint(x: x(i + 1), y: y(v))) }
                return p
            }
            var who = Path()
            who.move(to: CGPoint(x: 0, y: b))
            who.addLine(to: CGPoint(x: xEnd, y: y(series.whoTotal)))
            ctx.stroke(who, with: .color(Theme.dot), lineWidth: 1)
            ctx.stroke(line(series.pace), with: .color(Theme.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 4]))
            ctx.stroke(line(series.plan), with: .color(Theme.ink), style: Theme.planStroke)

            var axis = Path()
            axis.move(to: CGPoint(x: 0, y: b + 0.5))
            axis.addLine(to: CGPoint(x: pw, y: b + 0.5))
            ctx.stroke(axis, with: .color(Theme.line), lineWidth: 1)
            ctx.fill(Path(ellipseIn: CGRect(x: -3.5, y: b - 3.5, width: 7, height: 7)), with: .color(Theme.accent))
            var tick = Path()
            tick.move(to: CGPoint(x: xEnd, y: b - 4))
            tick.addLine(to: CGPoint(x: xEnd, y: b + 4))
            ctx.stroke(tick, with: .color(Theme.ink), lineWidth: 1)

            let curY = y(series.paceTotal), planY = y(series.planTotal)
            for (cy, color, width) in [(curY, Theme.accent, 1.5), (planY, Theme.ink, 1.25)] {
                let r = CGRect(x: xEnd - 3.5, y: cy - 3.5, width: 7, height: 7)
                ctx.fill(Path(ellipseIn: r), with: .color(Theme.paper))
                ctx.stroke(Path(ellipseIn: r), with: .color(color), lineWidth: width)
            }

            // Labels at the end of each line, pushed apart if they'd overlap.
            var a = curY, c = planY
            if abs(a - c) < 26 {
                let mid = (a + c) / 2
                if a < c { a = mid - 13; c = mid + 13 } else { a = mid + 13; c = mid - 13 }
            }
            let lx = min(size.width - 34, xEnd + 8)
            label(&ctx, Format.whole(series.paceTotal), "pace", Theme.accent, at: CGPoint(x: lx, y: a))
            label(&ctx, Format.whole(series.planTotal), "plan", Theme.ink, at: CGPoint(x: lx, y: c))

            ctx.draw(Text(end.shortTitle).font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.ink),
                     at: CGPoint(x: xEnd, y: b + 14))
            // Month initials under the axis, away from the end date.
            var d = 0
            while d < series.frameDays {
                let day = series.start.adding(days: d)
                let next = Day(year: day.month == 12 ? day.year + 1 : day.year, month: day.month % 12 + 1, day: 1)
                let e = min(series.frameDays, series.start.days(to: next))
                let at = x(d + (e - d) / 2)
                if e - d >= 10 && abs(at - xEnd) > 20 {
                    let letter = String(Array("JFMAMJJASOND")[day.month - 1])
                    ctx.draw(Text(letter).font(.system(size: 10, weight: .light)).foregroundStyle(Theme.muted),
                             at: CGPoint(x: at, y: b + 14))
                }
                d = max(e, d + 1)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Running total from \(series.start.shortTitle) to \(end.shortTitle): \(Format.whole(series.planTotal)) on the plan against \(Format.whole(series.paceTotal)) at today’s pace.")
    }

    private func label(_ ctx: inout GraphicsContext, _ value: String, _ word: String, _ color: Color, at p: CGPoint) {
        ctx.draw(Text(value).font(.system(size: 11, weight: .medium)).foregroundStyle(color), at: p, anchor: .leading)
        ctx.draw(Text(word).font(.system(size: 9, weight: .light)).foregroundStyle(Theme.muted),
                 at: CGPoint(x: p.x, y: p.y + 11), anchor: .leading)
    }
}

/// A week as filled dots sized by the day's amount (one scale for both rows); a dry day is a small ring.
struct WeekRow: View {
    let label: String
    let days: [Double]
    let scale: Double

    var body: some View {
        HStack(spacing: 0) {
            Text(label)
                .font(.system(size: 12, weight: .light))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 64, alignment: .leading)
            Canvas { ctx, size in
                let pitch = size.width / 7
                let hi = max(scale, 0.01)
                for (i, v) in days.enumerated() {
                    let cx = pitch * (CGFloat(i) + 0.5), cy = size.height / 2
                    if v > 0.01 {
                        let r = sqrt(2.6 * 2.6 + min(1, v / hi) * (9.5 * 9.5 - 2.6 * 2.6))
                        ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r)), with: .color(Theme.accent))
                    } else {
                        ctx.stroke(Path(ellipseIn: CGRect(x: cx - 3, y: cy - 3, width: 6, height: 6)), with: .color(Theme.muted), lineWidth: 1)
                    }
                }
            }
            .frame(height: 22)
        }
        .accessibilityElement()
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        var parts: [String] = []
        for (i, v) in days.enumerated() {
            let amount: String = v > 0.01 ? Format.amount(v) : "dry"
            parts.append(Day.weekdayNames[i] + " " + amount)
        }
        let when: String = label == "Now" ? "now" : label.lowercased()
        return "A week \(when): " + parts.joined(separator: ", ")
    }
}

/// Testing builds only: a box for testers to say, in their own words, what feels right or wrong about
/// the plan we suggested. It's sent with their answers and goes away when Deets is released.
struct TestingFeedbackBox: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel("Testing · for the developer")
            Text("Does this plan feel right? Tell us in your own words what fits and what doesn’t.")
                .font(.system(size: 15, weight: .light))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            TextField("Too fast, too slow, not like me…", text: $text, axis: .vertical)
                .font(.system(size: 15, weight: .light))
                .lineLimit(3...8)
                .focused($focused)
                .tint(Theme.accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.paper))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(focused ? Theme.ink : Theme.line, lineWidth: 1))
                .padding(.top, 10)
            Text("Optional. It’s sent with your answers, and this box goes away when JoshDeets is released.")
                .font(.system(size: 12, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.accent.opacity(0.07)))
    }
}
