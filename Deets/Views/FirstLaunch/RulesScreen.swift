import SwiftUI
import DeetsCore

/// Clear rules: the year as a calendar pinned at the top (ring = dry day, dot = drinking day), and
/// every rule adjustable below it, including their own in plain words.
struct RulesAdjustScreen: View {
    let model: FirstLaunchModel
    let onStart: () -> Void
    @State private var beforeWeekends: Set<Int>?
    @State private var window: PlanWindow = .ahead
    @FocusState private var ruleFocused: Bool

    struct Suggestion {
        let text: String
        /// nil for "Only on weekends", which sets the dry days instead.
        let tracking: HabitRule.Tracking?
    }

    static let suggestions = [
        Suggestion(text: "Only on weekends", tracking: nil),
        Suggestion(text: "Nothing before 6 pm", tracking: .logTimes),
        Suggestion(text: "Water between drinks", tracking: .checkIn),
        Suggestion(text: "Not when I’m alone", tracking: .checkIn),
    ]

    var body: some View {
        if let rules = model.rules {
            VStack(spacing: 0) {
                RulesHeader(rules: rules, today: model.today, window: $window)
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    .padding(.bottom, 10)
                    .overlay(alignment: .bottom) { Hairline() }
                ScrollView {
                    controls(rules)
                        .padding(.horizontal, 24)
                        .padding(.top, 16)
                        .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                PrimaryButton(title: model.editing ? "Save changes" : "Start with these rules") {
                    ruleFocused = false
                    onStart()
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .animation(.easeOut(duration: 0.2), value: rules)
            .animation(.easeOut(duration: 0.25), value: window)
        }
    }

    private func update(_ change: (inout RulesPlan) -> Void) {
        guard var r = model.rules else { return }
        change(&r)
        model.rules = r
    }

    @ViewBuilder private func controls(_ r: RulesPlan) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Dry days every week
            row("Dry days every week", value: r.dryWeekdays.isEmpty ? "none" : String(r.dryWeekdays.count))
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    RoundChip(title: String(Array("MTWTFSS")[i]), name: Day.weekdayNames[i], on: r.dryWeekdays.contains(i)) {
                        update { $0.dryWeekdays.formSymmetricDifference([i]) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 10)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Dry days every week")
            if let note = dayNote(r) {
                Text(note).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            Hairline().padding(.vertical, 16)

            // Dry weeks every month
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dry weeks every month").font(.system(size: 17))
                    Text(r.dryWeeksPerMonth == 0 ? "None" : r.dryWeeksPerMonth == 1 ? "The first full week" : "The first and third full weeks")
                        .font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
                Spacer()
                GoalStepper(value: String(r.dryWeeksPerMonth), canLess: r.dryWeeksPerMonth > 0, canMore: r.dryWeeksPerMonth < 2,
                            less: { update { $0.dryWeeksPerMonth -= 1 } }, more: { update { $0.dryWeeksPerMonth += 1 } },
                            lessLabel: "One fewer dry week a month", moreLabel: "One more dry week a month")
            }
            Hairline().padding(.vertical, 16)

            // Dry months
            row("Dry months", value: r.dryMonths.isEmpty ? "none" : String(r.dryMonths.count))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 6), spacing: 8) {
                ForEach(1...12, id: \.self) { m in
                    RoundChip(title: String(Array("JFMAMJJASOND")[m - 1]), name: Day.monthNames[m - 1], on: r.dryMonths.contains(m)) {
                        update { $0.dryMonths.formSymmetricDifference([m]) }
                    }
                }
            }
            .padding(.top, 10)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Dry months")

            // Dry stretches
            if !r.stretches.isEmpty {
                Hairline().padding(.vertical, 16)
                SectionLabel("Dry stretches")
                ForEach(r.stretches, id: \.self) { s in
                    HStack {
                        Text(s.name).font(.system(size: 17))
                            + Text(" · \(s.from.shortTitle) – \(s.to.shortTitle)").font(.system(size: 15, weight: .light)).foregroundColor(Theme.muted)
                        Spacer()
                        RemoveButton(label: "Remove \(s.name)") { update { $0.stretches.removeAll { $0 == s } } }
                    }
                    .padding(.top, 6)
                }
            }
            Hairline().padding(.vertical, 16)

            // Biggest day: half a drink at a time, above today too; "No limit" takes it away.
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Biggest day").font(.system(size: 17))
                    Text("Now \(Format.amount(r.now.biggest))").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                    if r.dailyLimit != nil {
                        Button("No limit") { update { $0.dailyLimit = nil } }
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.ink)
                            .underline()
                            .frame(minHeight: 32)
                            .buttonStyle(.plain)
                    }
                }
                Spacer()
                GoalStepper(value: r.dailyLimit.map { Format.plain($0) } ?? "No limit",
                            canLess: (r.dailyLimit ?? 1) > 0, canMore: r.dailyLimit != nil,
                            less: { update { p in p.dailyLimit = (p.dailyLimit ?? p.now.biggest).nextHalf(up: false) } },
                            more: { update { p in p.dailyLimit = p.dailyLimit?.nextHalf(up: true) } },
                            lessLabel: "Lower the biggest-day limit by half a drink", moreLabel: "Raise the biggest-day limit by half a drink")
            }

            // Special occasions
            if !r.occasions.isEmpty {
                Hairline().padding(.vertical, 16)
                Toggle(isOn: Binding(get: { r.occasionsBend }, set: { v in update { $0.occasionsBend = v } })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Special occasions bend the rules").font(.system(size: 17))
                        Text(r.occasions.map(\.name).joined(separator: " · "))
                            .font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(Theme.ink)
            }

            // Also in effect: rules the calendar can't show.
            if !r.habits.isEmpty {
                Hairline().padding(.vertical, 16)
                SectionLabel("Also in effect")
                ForEach(r.habits, id: \.self) { h in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.text).font(.system(size: 17))
                            Text(h.howTracked).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        RemoveButton(label: "Remove “\(h.text)”") { update { $0.habits.removeAll { $0 == h } } }
                    }
                    .padding(.top, 10)
                }
            }
            Hairline().padding(.vertical, 16)

            // Add a rule
            SectionLabel("Add a rule")
            FlowLayout(spacing: 8) {
                ForEach(RulesAdjustScreen.suggestions, id: \.text) { s in
                    Chip(title: s.text, selected: isOn(s.text, r)) { toggle(s.text, tracking: s.tracking, r) }
                }
            }
            .padding(.top, 10)
            HStack(spacing: 8) {
                TextField("Describe your custom rule", text: Binding(get: { model.customRule }, set: { model.customRule = $0 }))
                    .font(.system(size: 15, weight: .light))
                    .focused($ruleFocused)
                    .tint(Theme.accent)
                    .submitLabel(.done)
                    .onSubmit(submit)
                Button(action: submit) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.paper)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Theme.ink))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.customRule.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(model.customRule.trimmingCharacters(in: .whitespaces).isEmpty ? 0.3 : 1)
                .accessibilityLabel("Add this rule")
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(ruleFocused ? Theme.ink : Theme.line, lineWidth: 1))
            .padding(.top, 12)
            if !model.ruleNote.isEmpty {
                Text(model.ruleNote)
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
    }

    private func row(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 17))
            Spacer()
            Text(value).font(.system(size: 15, weight: .medium))
        }
    }

    private func submit() {
        let text = model.customRule
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        model.addRule(text)
        model.customRule = ""
        ruleFocused = false
    }

    private static let weekdays: Set<Int> = [0, 1, 2, 3, 4]

    private func isOn(_ text: String, _ r: RulesPlan) -> Bool {
        if text == "Only on weekends" { return RulesAdjustScreen.weekdays.isSubset(of: r.dryWeekdays) && !r.dryWeekdays.contains(5) && !r.dryWeekdays.contains(6) }
        return r.habits.contains { $0.text == text }
    }

    private func toggle(_ text: String, tracking: HabitRule.Tracking?, _ r: RulesPlan) {
        if text == "Only on weekends" {
            if isOn(text, r) {
                let back = beforeWeekends ?? PlanSuggestion.rules(now: model.now, occasions: model.occasions, start: model.today).dryWeekdays
                update { $0.dryWeekdays = back == RulesAdjustScreen.weekdays ? [2, 6] : back }
                beforeWeekends = nil
            } else {
                beforeWeekends = r.dryWeekdays
                update { $0.dryWeekdays = RulesAdjustScreen.weekdays }
            }
            return
        }
        if isOn(text, r) {
            update { $0.habits.removeAll { $0.text == text } }
        } else if let tracking {
            update { $0.habits.append(HabitRule(text: text, tracking: tracking)) }
        }
    }

    /// "Sundays, which you keep dry now, and Wednesdays added. Change any of them."
    private func dayNote(_ r: RulesPlan) -> String? {
        let kept = (0..<7).filter { model.now.days[$0] == 0 && r.dryWeekdays.contains($0) }
        let added = (0..<7).filter { model.now.days[$0] > 0 && r.dryWeekdays.contains($0) }
        let names = { (days: [Int]) in PlanSuggestionList.join(days.map { Day.weekdayNames[$0] + "s" }) }
        let keptPart = kept.count <= 2 ? "\(names(kept)), which you keep dry now" : "The \(kept.count) days you keep dry now"
        if !kept.isEmpty && !added.isEmpty { return "\(keptPart), and \(names(added)) added. Change any of them." }
        if !kept.isEmpty { return "\(keptPart). Change any of them." }
        if !added.isEmpty { return "Tap a day to make it dry, or tap again to take it away." }
        return nil
    }
}

enum PlanSuggestionList {
    static func join(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        case 2: return items[0] + " and " + items[1]
        default: return items.dropLast().joined(separator: ", ") + " and " + items.last!
        }
    }
}

extension Day {
    static let weekdayNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
}

/// A round letter chip, black when on.
struct RoundChip: View {
    let title: String
    let name: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: on ? .regular : .light))
                .foregroundStyle(on ? Theme.paper : Theme.ink)
                .frame(width: 40, height: 40)
                .background(Circle().fill(on ? Theme.ink : Color.clear))
                .overlay(Circle().stroke(on ? Theme.ink : Theme.line, lineWidth: 1))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct RemoveButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .light))
                .foregroundStyle(Theme.muted)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Lays chips out left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += s.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, s.height)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}

/// 12 months · Rest of 2026 · 2027, then "Your rules · Dec 2026 to Nov 2027" (or the rest of the
/// year, or next year), the totals over that stretch, and its months as small calendars.
struct RulesHeader: View {
    let rules: RulesPlan
    let today: Day
    @Binding var window: PlanWindow

    var body: some View {
        let range = window.range(start: rules.start, naturalDays: rules.naturalDays, today: today)
        let t = rules.totals(in: range)
        VStack(alignment: .leading, spacing: 0) {
            PlanWindowChips(window: $window, ahead: "12 months", today: today)
            SectionLabel("Your rules · \(span(range))")
                .padding(.top, 4)
            HStack(alignment: .top, spacing: 24) {
                total(Format.whole(t.plan), "\(during(range)) on\nyour rules", Theme.ink)
                total(Format.whole(t.pace), "at today’s\npace", Theme.accent)
                Spacer()
            }
            .padding(.top, 6)
            YearCalendar(rules: rules, range: range, dryDays: t.dryDays)
                .padding(.top, 8)
            HStack(spacing: 14) {
                HStack(spacing: 5) {
                    Circle().stroke(Theme.ink, lineWidth: 1.1).frame(width: 7, height: 7)
                    Text("\(t.dryDays) dry days, up from \(t.dryNow)")
                }
                HStack(spacing: 5) {
                    Circle().fill(Theme.muted).frame(width: 4.5, height: 4.5)
                    Text("drinking day")
                }
            }
            .font(.system(size: 12, weight: .light))
            .foregroundStyle(Theme.muted)
            .padding(.top, 6)
        }
    }

    private func span(_ r: PlanWindow.Range) -> String {
        switch window {
        case .ahead: return "\(RulesHeader.monthYear(r.start)) to \(RulesHeader.monthYear(r.last))"
        case .restOfYear: return window.span(r)
        case .nextYear: return "Jan to Dec \(String(r.start.year))"
        }
    }

    private func during(_ r: PlanWindow.Range) -> String {
        switch window {
        case .ahead: return "a year"
        case .restOfYear: return "by \(r.last.shortTitle)"
        case .nextYear: return "in \(String(r.start.year))"
        }
    }

    static func monthYear(_ d: Day) -> String {
        "\(Day.monthNames[d.month - 1].prefix(3)) \(String(d.year))"
    }

    private func total(_ value: String, _ label: String, _ color: Color) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Text(value).font(.system(size: 36, weight: .ultraLight)).tracking(-1.2).foregroundStyle(color)
                .contentTransition(.numericText())
            Text(label).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted).lineSpacing(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The range's months (twelve at most), four across, Monday first. Each row of months is only as
/// tall as its longest month; days outside the range are left blank.
struct YearCalendar: View {
    let rules: RulesPlan
    let range: PlanWindow.Range
    let dryDays: Int

    private struct Month {
        let year: Int, month: Int, offset: Int, length: Int
        var weeks: Int { (offset + length + 6) / 7 }
    }

    private var months: [Month] {
        let first = range.start, last = range.last
        let count = min(12, (last.year - first.year) * 12 + last.month - first.month + 1)
        return (0..<count).map { k in
            let m0 = first.month - 1 + k
            let y = first.year + m0 / 12, m = m0 % 12 + 1
            let first = Day(year: y, month: m, day: 1)
            let next = Day(year: m == 12 ? y + 1 : y, month: m % 12 + 1, day: 1)
            return Month(year: y, month: m, offset: first.mondayIndex, length: first.days(to: next))
        }
    }

    private let cell: CGFloat = 11, label: CGFloat = 13, gap: CGFloat = 5

    private var rowHeights: [CGFloat] {
        let ms = months
        return (0..<((ms.count + 3) / 4)).map { r in
            label + CGFloat(ms[(r * 4)..<min(ms.count, r * 4 + 4)].map(\.weeks).max() ?? 6) * cell + gap
        }
    }

    var body: some View {
        let ms = months
        let heights = rowHeights
        Canvas { ctx, size in
            let cw = size.width / 4
            let p = min(cell, (cw - 4) / 7)
            var top: CGFloat = 0
            for r in 0..<heights.count {
                for c in 0..<4 where r * 4 + c < ms.count {
                    let mo = ms[r * 4 + c]
                    let x0 = CGFloat(c) * cw + 2, y0 = top + label
                    let name = String(Day.monthNames[mo.month - 1].prefix(3)) + (mo.month == 1 && r + c > 0 ? " ’\(String(mo.year % 100))" : "")
                    ctx.draw(Text(name).font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.muted),
                             at: CGPoint(x: x0 + 2, y: top - 1), anchor: .topLeading)
                    for dd in 1...mo.length {
                        let day = Day(year: mo.year, month: mo.month, day: dd)
                        guard range.contains(day) else { continue }
                        let pos = mo.offset + dd - 1
                        let cx = x0 + CGFloat(pos % 7) * p + p / 2, cy = y0 + CGFloat(pos / 7) * p + p / 2
                        if rules.isPlannedDry(on: day) {
                            ctx.stroke(Path(ellipseIn: CGRect(x: cx - 3.4, y: cy - 3.4, width: 6.8, height: 6.8)), with: .color(Theme.ink), lineWidth: 1.1)
                        } else {
                            ctx.fill(Path(ellipseIn: CGRect(x: cx - 2.2, y: cy - 2.2, width: 4.4, height: 4.4)), with: .color(Theme.muted))
                        }
                    }
                }
                top += heights[r]
            }
        }
        .frame(height: heights.reduce(0, +) - gap)
        .accessibilityElement()
        .accessibilityLabel("Dry days on these rules: \(dryDays) of \(range.days), from \(range.start.shortTitle) to \(range.last.shortTitle).")
    }
}
