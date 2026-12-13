import SwiftUI
import DeetsCore

/// The pages inside Weight.
enum WeightPage: String, CaseIterable {
    case weighIns = "Weigh-ins", trend = "Trend"
}

/// Weight and body fat from Apple Health (Withings Health Mate writes there): a year of weigh-ins,
/// a dot a day that shrinks as you near your goal, and the weekly trend against the plan.
struct WeightView: View {
    @ObservedObject private var health = WeightHealth.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("weightPlan") private var planJSON = ""

    @State private var page: WeightPage = .weighIns
    @State private var year = AppClock.today.year
    @State private var editingPlan = false

    private var plan: WeightPlan? {
        guard !planJSON.isEmpty, let data = planJSON.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(WeightPlan.self, from: data)
    }

    var body: some View {
        let today = AppClock.today
        let log = WeightLog(weighIns: health.weighIns)
        let plan = self.plan

        VStack(spacing: 0) {
            header(log, today: today)
                .foregroundStyle(Theme.ink)
                .frame(height: 44)
                .padding(.horizontal, 24)

            switch health.access {
            case .unavailable:
                weightNote("Apple Health isn’t available on this device.", size: 13)
                    .padding(.horizontal, 24).padding(.top, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer()
            case .notAsked:
                if health.checked {
                    ConnectWeight { Task { await health.connect() } }.padding(.horizontal, 24)
                }
                Spacer()
            case .asked:
                if log.isEmpty {
                    Group {
                        if health.loaded { NoWeighInsYet() } else { GettingWeight() }
                    }
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    TabView(selection: $page) {
                        WeighInsPage(log: log, plan: plan, unit: health.unit, year: year, today: today,
                                     onPlan: { editingPlan = true })
                            .tag(WeightPage.weighIns)
                        WeightTrendPage(log: log, plan: plan, unit: health.unit, today: today,
                                        onPlan: { editingPlan = true })
                            .tag(WeightPage.trend)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                }
            }
        }
        .task { await health.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await health.refresh() } }
        }
        .sheet(isPresented: $editingPlan) {
            if let start = plan ?? WeightPlan.suggested(log: log, unit: health.unit, today: today) {
                WeightPlanView(start: start, isNew: plan == nil, log: log, unit: health.unit, today: today,
                               onSave: save, onRemove: { planJSON = "" })
            }
        }
    }

    @ViewBuilder
    private func header(_ log: WeightLog, today: Day) -> some View {
        HStack(spacing: 0) {
            if health.access == .asked && !log.isEmpty {
                HStack(spacing: 14) {
                    ForEach(WeightPage.allCases, id: \.self) { item in
                        Button { withAnimation(.easeOut(duration: 0.3)) { page = item } } label: {
                            Text(item.rawValue)
                                .font(.system(size: 17, weight: page == item ? .semibold : .regular))
                                .foregroundStyle(page == item ? Theme.ink : Theme.muted)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.rawValue)
                        .accessibilityAddTraits(page == item ? .isSelected : [])
                    }
                }
                Spacer(minLength: 6)
                if page == .weighIns {
                    YearPicker(year: $year, first: min(log.first?.day.year ?? today.year, today.year), last: today.year,
                               chevronWidth: 32)
                }
            } else {
                Text("Weight").font(.system(size: 17, weight: .semibold))
                Spacer()
            }
        }
    }

    private func save(_ plan: WeightPlan) {
        if let data = try? JSONEncoder().encode(plan), let text = String(data: data, encoding: .utf8) {
            planJSON = text
        }
    }
}

// MARK: - Shared bits

private func weightNote(_ text: String, size: CGFloat) -> some View {
    Text(text)
        .font(.system(size: size, weight: .light))
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
}

private let monthShort = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
private let monthLong = ["January", "February", "March", "April", "May", "June", "July", "August",
                         "September", "October", "November", "December"]

private extension Day {
    /// "Jun 1, 2027"
    var withYear: String { "\(shortTitle), \(String(year))" }
    var monthStart: Day { Day(year: year, month: month, day: 1) }
    var monthEnd: Day {
        month == 12 ? Day(year: year, month: 12, day: 31) : Day(year: year, month: month + 1, day: 1).adding(days: -1)
    }
}

private func percent(_ v: Double) -> String {
    let r = (v * 2).rounded() / 2
    return r == r.rounded() ? "\(Int(r))%" : String(format: "%.1f%%", r)
}

/// "Plan: 178 lb by Jun 1, 2027 · body fat 20% or lower"
private func planSummary(_ plan: WeightPlan, unit: WeightUnit) -> String {
    let weight = plan.kind == .byDate
        ? "\(unit.goal(plan.goal)) \(unit.rawValue) by \(plan.end.withYear)"
        : "stay at or under \(unit.goal(plan.goal)) \(unit.rawValue)"
    return "Plan: \(weight)" + (plan.bodyFat.map { " · body fat \(percent($0)) or lower" } ?? "")
}

/// "−0.8 pts", "+0.3 pts", or "0.0 pts" when it rounds to nothing.
private func points(_ change: Double) -> String {
    let shown = String(format: "%.1f", abs(change))
    return shown == "0.0" ? "0.0 pts" : "\(change < 0 ? "−" : "+")\(shown) pts"
}

/// Whether a change is the way the plan wants: down when losing, up when gaining.
private func isGood(_ change: Double, plan: WeightPlan?) -> Bool {
    guard let plan else { return false }
    return plan.losing ? change < 0 : change > 0
}

private struct ConnectWeight: View {
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Your weight, from Apple Health")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 20)
            weightNote("Withings Health Mate and most scales save each weigh-in to Apple Health. Deets reads your weight and body fat to show your year and the trend toward your plan.", size: 15)
                .padding(.top, 12)
            weightNote("Deets only reads them. It keeps a copy on this iPhone so Weight opens straight away, and never sends it to iCloud.", size: 15)
                .padding(.top, 10)
            Button(action: action) {
                Text("Connect Apple Health")
                    .font(.system(size: 17))
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(Theme.paper)
                    .background(Capsule().fill(Theme.ink))
            }
            .buttonStyle(.plain)
            .padding(.top, 28)
        }
    }
}

private struct GettingWeight: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("Getting your weigh-ins…").font(.system(size: 15, weight: .light)).foregroundStyle(Theme.muted)
        }
        .padding(.top, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NoWeighInsYet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("No weigh-ins in Apple Health yet")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            weightNote("In Health Mate, connect Apple Health and let it share Weight and Body Fat Percentage. If they’re in Health but not here, check Settings › Privacy & Security › Health › Deets.", size: 15)
                .padding(.top, 10)
        }
    }
}

/// "Plan: 178 lb by Jun 1, 2027 · body fat 20% or lower ›", or "Make a weight plan ›".
private struct WeightPlanLink: View {
    let plan: WeightPlan?
    let unit: WeightUnit
    let action: () -> Void

    var body: some View {
        let text = plan.map { planSummary($0, unit: unit) } ?? "Make a weight plan"
        Button(action: action) {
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
        .accessibilityIdentifier("WeightPlanLink")
        .accessibilityLabel(text)
        .accessibilityHint(plan == nil ? "Set a goal weight" : "Change your weight plan")
    }
}

// MARK: - Weigh-ins

/// A year of weigh-ins, a dot a day sized by how far it is from the goal, with each month's average.
private struct WeighInsPage: View {
    let log: WeightLog
    let plan: WeightPlan?
    let unit: WeightUnit
    let year: Int
    let today: Day
    let onPlan: () -> Void

    @State private var picked: Day?

    var body: some View {
        let yearEnd = min(today, Day(year: year, month: 12, day: 31))
        let jan1 = Day(year: year, month: 1, day: 1)
        let inYear = log.between(jan1, yearEnd)
        let latest = inYear.last
        // Dots are sized against the goal; without a plan, against the year's lightest day.
        let sizeGoal = plan?.goal ?? (inYear.map(\.kg).min() ?? 0)
        let shown = picked ?? latest?.day ?? yearEnd

        VStack(alignment: .leading, spacing: 0) {
            headline(latest: latest, inYear: inYear, jan1: jan1, yearEnd: yearEnd)

            if year == today.year {
                WeightPlanLink(plan: plan, unit: unit, action: onPlan)
            }

            VStack(spacing: 0) {
                ForEach(1...12, id: \.self) { month in
                    WeighInMonthRow(year: year, month: month, log: log, unit: unit, goal: sizeGoal,
                                    last: yearEnd, selected: picked ?? latest?.day)
                }
            }
            .overlay {
                GeometryReader { geo in
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                            pick(at: drag.location, size: geo.size, last: yearEnd)
                        })
                }
            }
            .sensoryFeedback(.selection, trigger: picked)
            .padding(.top, 6)
            .layoutPriority(1)

            Text(plan.map { "A dot for each weigh-in. They shrink as you near \(unit.goal($0.goal)) \(unit.rawValue)." }
                 ?? "A dot for each weigh-in; smaller ones are lighter days.")
                .font(.system(size: 11, weight: .light))
                .foregroundStyle(Theme.muted)
                .padding(.top, 6)

            WeighInDetail(log: log, plan: plan, unit: unit, day: shown, last: yearEnd)
                .padding(.top, 14)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: year) { _, _ in picked = nil }
    }

    @ViewBuilder
    private func headline(latest: WeighIn?, inYear: ArraySlice<WeighIn>, jan1: Day, yearEnd: Day) -> some View {
        let thisYear = year == today.year
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(latest.map { unit.number($0.kg) } ?? "—")
                .font(.system(size: 56, weight: .ultraLight))
                .tracking(-2)
                .foregroundStyle(Theme.ink)
            Text(latest.map { "\(unit.rawValue) · \(when($0.day))" } ?? "no weigh-ins in \(String(year))")
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.top, 10)
        .accessibilityElement(children: .combine)

        if let latest {
            let status = statusLine(latest, inYear: inYear, jan1: jan1, yearEnd: yearEnd, thisYear: thisYear)
            HStack(spacing: 0) {
                if !status.lead.isEmpty {
                    Text(status.lead).fontWeight(.medium).foregroundStyle(status.good ? Theme.weight : Theme.ink)
                }
                Text(status.tail).foregroundStyle(Theme.muted)
            }
            .font(.system(size: 13, weight: .light))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.top, 6)
            .accessibilityElement(children: .combine)

            // Health Mate doesn't always pass weigh-ins on straight away.
            if thisYear && latest.day.days(to: today) >= 3 {
                weightNote("Nothing new from Apple Health since \(latest.day.shortTitle). If you’ve weighed in since, open Health Mate so it syncs.", size: 12)
                    .padding(.top, 4)
            }
        }
    }

    private func when(_ day: Day) -> String {
        if day == today { return "today" }
        if day == today.adding(days: -1) { return "yesterday" }
        return day.shortTitle
    }

    private func statusLine(_ latest: WeighIn, inYear: ArraySlice<WeighIn>, jan1: Day, yearEnd: Day,
                            thisYear: Bool) -> (lead: String, tail: String, good: Bool) {
        let fatValue = latest.bodyFat.map { String(format: "%.1f", $0) + "%" }
        guard thisYear else {
            let w = log.average(.weight, from: jan1, through: yearEnd).value
            let f = log.average(.bodyFat, from: jan1, through: yearEnd).value
            let parts = [w.map { "Average \(unit.text($0))" }, f.map { "body fat \(String(format: "%.1f", $0))%" }].compactMap { $0 }
            return ("", parts.joined(separator: " · "), false)
        }
        guard let plan else { return ("", fatValue.map { "Body fat \($0)" } ?? "", false) }
        let margin = plan.margin(latest.kg, on: latest.day)
        let side = latest.kg <= plan.pace(on: latest.day) ? "under" : "over"
        let what = plan.kind == .stay || latest.day >= plan.end
            ? "\(unit.goal(plan.goal)) \(unit.rawValue)" : "the plan’s pace"
        return ("\(unit.amount(latest.kg - plan.pace(on: latest.day))) \(side) \(what)",
                fatValue.map { " · body fat \($0)" } ?? "", margin >= 0)
    }

    private func pick(at point: CGPoint, size: CGSize, last: Day) {
        let month = min(12, max(1, Int(point.y / (size.height / 12)) + 1))
        let pitch = (size.width - WeighInMonthRow.labelWidth - WeighInMonthRow.averageWidth) / 31
        let first = Day(year: year, month: month, day: 1)
        let length = first.monthEnd.day
        let d = min(length, max(1, Int((point.x - WeighInMonthRow.labelWidth) / pitch) + 1))
        let day = Day(year: year, month: month, day: d)
        guard day <= last, day != picked else { return }
        picked = day
    }
}

/// One month: a marigold dot per weigh-in, smaller nearer the goal, and the month's average.
private struct WeighInMonthRow: View {
    let year: Int
    let month: Int
    let log: WeightLog
    let unit: WeightUnit
    let goal: Double
    let last: Day
    let selected: Day?

    static let height: CGFloat = 26
    static let minHeight: CGFloat = 20
    static let labelWidth: CGFloat = 28
    static let averageWidth: CGFloat = 44
    private static let bleed: CGFloat = 10

    var body: some View {
        let first = Day(year: year, month: month, day: 1)
        let end = min(first.monthEnd, last)
        let days = log.between(first, end)
        let average = log.average(.weight, from: first, through: end).value

        return HStack(spacing: 0) {
            Text(monthShort[month - 1])
                .font(.system(size: 11))
                .foregroundStyle(Theme.muted)
                .frame(width: Self.labelWidth, alignment: .leading)
            GeometryReader { geo in
                let pitch = geo.size.width / 31
                let bleed = Self.bleed
                let biggest = pitch / 2
                Canvas { ctx, size in
                    let cy = size.height / 2
                    func circle(_ d: Int, _ r: CGFloat) -> Path {
                        let cx = bleed + pitch * (CGFloat(d) - 0.5)
                        return Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
                    }
                    func radius(_ kg: Double) -> CGFloat {
                        0.6 + CGFloat(WeightDots.size(kg, goal: goal)) * (biggest - 0.6)
                    }
                    var dots = Path()
                    for w in days { dots.addPath(circle(w.day.day, radius(w.kg))) }
                    ctx.fill(dots, with: .color(Theme.weight))
                    if let selected, selected.year == year, selected.month == month {
                        let r = log.on(selected).map { radius($0.kg) + 1.6 } ?? 3.5
                        ctx.stroke(circle(selected.day, r), with: .color(Theme.ink), lineWidth: 1.5)
                    }
                }
                .frame(width: geo.size.width + 2 * bleed, height: geo.size.height)
                .offset(x: -bleed)
            }
            .frame(minHeight: Self.minHeight, maxHeight: Self.height)
            Text(average.map { unit.number($0) } ?? "—")
                .font(.system(size: 11, weight: .light))
                .foregroundStyle(Theme.muted)
                .frame(width: Self.averageWidth, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(average.map { "\(monthLong[month - 1]): \(days.count) weigh-ins, average \(unit.text($0))" }
                            ?? "\(monthLong[month - 1]): no weigh-ins")
    }
}

/// The picked day's weigh-in, and its week's and month's averages and the year's change.
private struct WeighInDetail: View {
    let log: WeightLog
    let plan: WeightPlan?
    let unit: WeightUnit
    let day: Day
    let last: Day

    var body: some View {
        let w = log.on(day)
        let weekStart = day.weekStart
        let week = log.average(.weight, from: weekStart, through: weekStart.adding(days: 6))
        let month = log.average(.weight, from: day.monthStart, through: day.monthEnd)
        let jan1 = Day(year: day.year, month: 1, day: 1)
        let firstInYear = log.between(jan1, last).first
        let change = log.change(.weight, from: jan1, through: last)

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(day.weekdayName), \(day.shortTitle)").font(.system(size: 17))
                Spacer()
                Text(w.map { weighIn($0) } ?? "No weigh-in").font(.system(size: 17, weight: .light))
            }
            .foregroundStyle(Theme.ink)
            .accessibilityElement(children: .combine)
            Hairline().padding(.top, 10)
            HStack(alignment: .top, spacing: 12) {
                cell("Week of \(weekStart.shortTitle)", week.value.map { unit.number($0) } ?? "—", count(week.count), Theme.ink)
                cell(monthLong[day.month - 1], month.value.map { unit.number($0) } ?? "—", count(month.count), Theme.ink)
                cell(String(day.year), change.map { unit.change($0) } ?? "—",
                     firstInYear.map { "since \(monthLong[$0.day.month - 1])" } ?? "",
                     change.map { isGood($0, plan: plan) ? Theme.weight : Theme.ink } ?? Theme.ink)
            }
            .padding(.top, 10)
        }
    }

    private func weighIn(_ w: WeighIn) -> String {
        unit.text(w.kg) + (w.bodyFat.map { " · \(String(format: "%.1f", $0))% fat" } ?? "")
    }

    private func count(_ n: Int) -> String { n == 0 ? "no weigh-ins" : "\(n) weigh-in\(n == 1 ? "" : "s")" }

    private func cell(_ title: String, _ value: String, _ sub: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted).lineLimit(1)
            Text(value).font(.system(size: 24, weight: .ultraLight)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(sub).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Trend

/// Weekly averages of weight and body fat, against the plan's line, over the plan, a year or
/// everything.
private struct WeightTrendPage: View {
    let log: WeightLog
    let plan: WeightPlan?
    let unit: WeightUnit
    let today: Day
    let onPlan: () -> Void

    @State private var range: WeightRange?
    @State private var picked: Int?

    var body: some View {
        let ranges = WeightRange.allCases.filter { $0 != .plan || plan != nil }
        let current = range.flatMap { ranges.contains($0) ? $0 : nil } ?? (plan != nil ? .plan : .year)
        let span = current.days(log: log, plan: plan, today: today)
        let weeks = log.weeks(from: span.from, through: today)
        let index = picked.flatMap { weeks.indices.contains($0) ? $0 : nil } ?? (weeks.isEmpty ? nil : weeks.count - 1)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ForEach(ranges, id: \.self) { r in
                    Button { range = r; picked = nil } label: {
                        Text(r.rawValue)
                            .font(.system(size: 13, weight: r == current ? .medium : .regular))
                            .foregroundStyle(r == current ? Theme.paper : Theme.ink)
                            .padding(.horizontal, 14)
                            .frame(height: 32)
                            .background(Capsule().fill(r == current ? Theme.ink : Color.clear))
                            .overlay(Capsule().stroke(r == current ? Theme.ink : Theme.line, lineWidth: 1))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(r == current ? .isSelected : [])
                }
                Spacer(minLength: 4)
                if let index {
                    let start = weeks[index].start
                    Text(start == today.weekStart ? "This week" : "Week of \(start.shortTitle)")
                        .font(.system(size: 13, weight: .light))
                        .foregroundStyle(picked == nil ? Theme.muted : Theme.ink)
                        .lineLimit(1)
                    if picked != nil {
                        Button("Latest") { picked = nil }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.weight)
                            .frame(minHeight: 44)
                    }
                }
            }

            if let index {
                block(.weight, weeks: weeks, index: index, span: span, range: current)
                    .padding(.top, 8)
                if weeks.contains(where: { $0.bodyFat != nil }) {
                    block(.bodyFat, weeks: weeks, index: index, span: span, range: current)
                        .padding(.top, 16)
                }
                weightNote(key(range: current), size: 11).padding(.top, 10)
            } else {
                weightNote("No weigh-ins in this stretch.", size: 13).padding(.top, 16)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func key(range: WeightRange) -> String {
        var parts = ["Line: weekly averages."]
        if range == .plan { parts.append("Dots: each weigh-in.") }
        if let plan {
            let weight = plan.kind == .byDate ? "the plan’s pace to \(unit.goal(plan.goal)) \(unit.rawValue)"
                                              : "\(unit.goal(plan.goal)) \(unit.rawValue)"
            parts.append("Dashed: \(weight)" + (plan.bodyFat.map { " and \(percent($0)) body fat." } ?? "."))
        }
        return parts.joined(separator: " ")
    }

    @ViewBuilder
    private func block(_ measure: WeightMeasure, weeks: [WeightWeek], index: Int, span: (from: Day, through: Day),
                       range: WeightRange) -> some View {
        let isWeight = measure == .weight
        let rows = weeks.compactMap { w -> (Day, Double)? in
            if isWeight { return (w.start.adding(days: 3), unit.value(w.kg)) }
            return w.bodyFat.map { (w.start.adding(days: 3), $0) }
        }
        let selectedValue: Double? = isWeight ? unit.value(weeks[index].kg) : weeks[index].bodyFat
        let dots: [(Day, Double)] = range != .plan ? [] : log.between(span.from, today).compactMap { w -> (Day, Double)? in
            if isWeight { return (w.day, unit.value(w.kg)) }
            return w.bodyFat.map { (w.day, $0) }
        }
        let goal: Double? = isWeight ? plan.map { unit.value($0.goal) } : plan?.bodyFat
        let dashed = planLine(isWeight: isWeight, span: span)
        let scale = WeightScale(values: rows.map(\.1) + dots.map(\.1) + dashed.map(\.1), goal: goal,
                                minSpan: isWeight ? (unit == .lb ? 8 : 4) : 4)
        let change = self.change(measure, range: range, span: span)
        let changeText: String? = change.map { c in
            isWeight ? unit.change(c) : points(c)
        }
        let good = change.map { c in isWeight ? isGood(c, plan: plan) : (plan?.bodyFat != nil && c < 0) } ?? false

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel(isWeight ? "Weight" : "Body fat")
                Spacer()
                if let plan, isWeight || plan.bodyFat != nil {
                    Button(action: onPlan) {
                        Text(planLabel(plan, isWeight: isWeight))
                            .font(.system(size: 12, weight: .light))
                            .foregroundStyle(Theme.muted)
                            .frame(minHeight: 32)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(selectedValue.map { String(format: "%.1f", $0) } ?? "—")
                    .font(.system(size: 34, weight: .ultraLight))
                    .tracking(-1)
                    .foregroundStyle(Theme.ink)
                Text(isWeight ? unit.rawValue : "%").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                Spacer(minLength: 4)
                if let changeText {
                    HStack(spacing: 0) {
                        Text(changeText).fontWeight(.medium).foregroundStyle(good ? Theme.weight : Theme.ink)
                        Text(" " + sinceText(range: range)).foregroundStyle(Theme.muted)
                    }
                    .font(.system(size: 13, weight: .light))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
            }
            .accessibilityElement(children: .combine)
            WeightChart(from: span.from, through: span.through, today: today, line: rows, dots: dots,
                        plan: dashed, goal: goal, goalTag: goal.map { isWeight ? unit.goal(unit.kg($0)) : percent($0) },
                        scale: scale, selected: rows.isEmpty ? nil : rowIndex(weeks: weeks, index: index, measure: measure),
                        showSelection: picked != nil, height: isWeight ? 168 : 104, picked: $picked, weeks: weeks)
                .padding(.top, 6)
            WeightAxis(from: span.from, through: span.through, range: range)
                .padding(.top, 4)
        }
    }

    /// The plan's dashed line: from its start (or the chart's) down to the goal by its date, then
    /// level; a stay-under plan and body fat are level throughout.
    private func planLine(isWeight: Bool, span: (from: Day, through: Day)) -> [(Day, Double)] {
        guard let plan else { return [] }
        let a = max(span.from, plan.start)
        if isWeight {
            if plan.kind == .byDate {
                return [(a, unit.value(plan.pace(on: a))), (plan.end, unit.value(plan.goal)),
                        (max(plan.end, span.through), unit.value(plan.goal))]
            }
            return [(a, unit.value(plan.goal)), (span.through, unit.value(plan.goal))]
        }
        guard let fat = plan.bodyFat else { return [] }
        return [(a, fat), (span.through, fat)]
    }

    /// "Plan: 178 lb by Jun 1 ›" above a chart.
    private func planLabel(_ plan: WeightPlan, isWeight: Bool) -> String {
        let goal = "\(unit.goal(plan.goal)) \(unit.rawValue)"
        let what: String
        if isWeight {
            what = plan.kind == .byDate ? "\(goal) by \(plan.end.shortTitle)" : "at or under \(goal)"
        } else {
            what = "\(percent(plan.bodyFat ?? 0)) or lower"
        }
        return "Plan: \(what) ›"
    }

    /// The picked week's place among the points drawn (weeks without body fat aren't drawn there).
    private func rowIndex(weeks: [WeightWeek], index: Int, measure: WeightMeasure) -> Int? {
        if measure == .weight { return index }
        guard weeks[index].bodyFat != nil else { return nil }
        return weeks[..<index].filter { $0.bodyFat != nil }.count
    }

    private func change(_ measure: WeightMeasure, range: WeightRange, span: (from: Day, through: Day)) -> Double? {
        if range == .plan, let plan {
            if measure == .weight, let recent = log.recent(asOf: today) { return recent - plan.startWeight }
            return log.change(measure, from: plan.start.adding(days: -7), through: today)
        }
        return log.change(measure, from: span.from, through: today)
    }

    private func sinceText(range: WeightRange) -> String {
        switch range {
        case .plan: return "since \(plan?.start.shortTitle ?? "the plan began")"
        case .year: return "in a year"
        case .all: return log.first.map { "since \(monthShort[$0.day.month - 1]) \(String($0.day.year))" } ?? ""
        }
    }
}

/// A trend chart: weekly averages as a marigold line, each weigh-in as a faint dot (on the plan's
/// range), the plan dashed, and gridlines labelled at the right. Drag across it to pick a week.
private struct WeightChart: View {
    let from: Day
    let through: Day
    let today: Day
    let line: [(Day, Double)]
    let dots: [(Day, Double)]
    let plan: [(Day, Double)]
    let goal: Double?
    let goalTag: String?
    let scale: WeightScale
    let selected: Int?
    let showSelection: Bool
    let height: CGFloat
    @Binding var picked: Int?
    let weeks: [WeightWeek]

    static let labelWidth: CGFloat = 30

    var body: some View {
        Canvas { ctx, size in
            let w = size.width - Self.labelWidth
            let total = Double(max(1, from.days(to: through)))
            func x(_ d: Day) -> CGFloat { CGFloat(Double(from.days(to: d)) / total) * w }
            func y(_ v: Double) -> CGFloat { size.height - CGFloat(scale.fraction(v)) * size.height }

            for t in scale.ticks {
                var grid = Path()
                grid.move(to: CGPoint(x: 0, y: y(t)))
                grid.addLine(to: CGPoint(x: w, y: y(t)))
                ctx.stroke(grid, with: .color(Theme.line), lineWidth: 1)
                ctx.draw(Text(String(Int(t))).font(.system(size: 10, weight: .light)).foregroundStyle(Theme.muted),
                         at: CGPoint(x: size.width, y: y(t)), anchor: .trailing)
            }
            if today < through {
                var now = Path()
                now.move(to: CGPoint(x: x(today), y: 0))
                now.addLine(to: CGPoint(x: x(today), y: size.height))
                ctx.stroke(now, with: .color(Theme.muted.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
            var faint = Path()
            for (d, v) in dots {
                faint.addEllipse(in: CGRect(x: x(d) - 1.6, y: y(v) - 1.6, width: 3.2, height: 3.2))
            }
            ctx.fill(faint, with: .color(Theme.weight.opacity(0.3)))
            if plan.count >= 2 {
                var dashed = Path()
                dashed.move(to: CGPoint(x: x(plan[0].0), y: y(plan[0].1)))
                for p in plan.dropFirst() { dashed.addLine(to: CGPoint(x: x(p.0), y: y(p.1))) }
                ctx.stroke(dashed, with: .color(Theme.ink), style: Theme.planStroke)
            }
            if !line.isEmpty {
                var path = Path()
                path.move(to: CGPoint(x: x(line[0].0), y: y(line[0].1)))
                for p in line.dropFirst() { path.addLine(to: CGPoint(x: x(p.0), y: y(p.1))) }
                ctx.stroke(path, with: .color(Theme.weight), style: StrokeStyle(lineWidth: 2.25, lineCap: .round, lineJoin: .round))
            }
            if let selected, line.indices.contains(selected) {
                let p = CGPoint(x: x(line[selected].0), y: y(line[selected].1))
                if showSelection {
                    var mark = Path()
                    mark.move(to: CGPoint(x: p.x, y: 0))
                    mark.addLine(to: CGPoint(x: p.x, y: size.height))
                    ctx.stroke(mark, with: .color(Theme.ink.opacity(0.35)), lineWidth: 1)
                }
                let ring = Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
                ctx.fill(ring, with: .color(Theme.paper))
                ctx.stroke(ring, with: .color(Theme.weight), lineWidth: 2)
            }
            if let goal, let goalTag {
                ctx.draw(Text(goalTag).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.ink),
                         at: CGPoint(x: size.width, y: y(goal)), anchor: .trailing)
            }
        }
        .frame(height: height)
        .overlay {
            GeometryReader { geo in
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                        pick(at: drag.location.x, width: geo.size.width - Self.labelWidth)
                    })
            }
        }
        .sensoryFeedback(.selection, trigger: picked)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    /// The week nearest the finger.
    private func pick(at px: CGFloat, width: CGFloat) {
        guard width > 0, !weeks.isEmpty else { return }
        let total = Double(max(1, from.days(to: through)))
        let day = from.adding(days: Int((Double(px / width) * total).rounded()))
        var best = 0
        for (i, w) in weeks.enumerated() where abs(w.start.adding(days: 3).days(to: day)) < abs(weeks[best].start.adding(days: 3).days(to: day)) {
            best = i
        }
        if best != picked { picked = best }
    }

    private var accessibilityText: String {
        guard let first = line.first, let last = line.last else { return "No weigh-ins" }
        var text = "Weekly averages from \(String(format: "%.1f", first.1)) to \(String(format: "%.1f", last.1))"
        if let goalTag { text += ". Plan: \(goalTag)" }
        return text
    }
}

/// Month or year names under a trend chart.
private struct WeightAxis: View {
    let from: Day
    let through: Day
    let range: WeightRange

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width - WeightChart.labelWidth
            ForEach(Array(labels(width: width).enumerated()), id: \.offset) { _, item in
                Text(item.text)
                    .font(.system(size: 10, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .fixedSize()
                    .position(x: item.x + 10, y: 7)
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    private func labels(width: CGFloat) -> [(text: String, x: CGFloat)] {
        let total = Double(max(1, from.days(to: through)))
        var out: [(text: String, x: CGFloat)] = []
        var m = from.monthStart
        if m < from { m = m.monthEnd.adding(days: 1) }
        while m <= through {
            let show: Bool
            switch range {
            case .plan: show = true
            case .year: show = m.month % 3 == 1
            case .all: show = m.month == 1
            }
            let x = CGFloat(Double(from.days(to: m)) / total) * width
            if show && x <= width - 18 && (out.last.map { x - $0.x >= 28 } ?? true) {
                let text = range == .all || (range == .year && m.month == 1) ? String(m.year) : monthShort[m.month - 1]
                out.append((text: text, x: x))
            }
            m = m.monthEnd.adding(days: 1)
        }
        return out
    }
}

// MARK: - Plan

/// A goal weight, by a date or to stay under, and body fat to stay at or under.
struct WeightPlanView: View {
    let isNew: Bool
    let log: WeightLog
    let unit: WeightUnit
    let today: Day
    let onSave: (WeightPlan) -> Void
    let onRemove: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var plan: WeightPlan
    private let original: WeightPlan

    init(start: WeightPlan, isNew: Bool, log: WeightLog, unit: WeightUnit, today: Day,
         onSave: @escaping (WeightPlan) -> Void, onRemove: @escaping () -> Void) {
        self.isNew = isNew
        self.log = log
        self.unit = unit
        self.today = today
        self.onSave = onSave
        self.onRemove = onRemove
        self.original = start
        _plan = State(initialValue: start)
    }

    private var earliestEnd: Day { today.monthEnd.adding(days: 1) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { dismiss() }
                    .font(.system(size: 17, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .frame(minWidth: 64, minHeight: 44, alignment: .leading)
                Spacer()
                Text("Weight plan").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.ink)
                Spacer()
                Button("Save") { save() }
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.weight)
                    .frame(minWidth: 64, minHeight: 44, alignment: .trailing)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    weightSection
                    if log.hasBodyFat || plan.bodyFat != nil { bodyFatSection }
                    weightNote("Weight and body fat come from Apple Health, where Withings Health Mate puts them. Deets only reads them, keeps a copy on this iPhone and never sends it to iCloud.", size: 12)
                        .padding(.top, 12)
                    if !isNew {
                        Button("Remove the plan") { onRemove(); dismiss() }
                            .font(.system(size: 15, weight: .light))
                            .foregroundStyle(Theme.muted)
                            .frame(minHeight: 44)
                            .padding(.top, 12)
                    }
                }
                .padding(.horizontal, 24)
            }
        }
        .background(Theme.paper.ignoresSafeArea())
    }

    private var weightSection: some View {
        let now = log.recent(asOf: today)
        return VStack(alignment: .leading, spacing: 0) {
            SectionLabel("Weight")
            HStack {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(unit.goal(plan.goal)).font(.system(size: 30, weight: .ultraLight))
                    Text(unit.rawValue).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
                .foregroundStyle(Theme.ink)
                Spacer()
                stepButton("−", "Goal weight: lower") { moveGoal(-1) }
                stepButton("+", "Goal weight: raise") { moveGoal(1) }
            }
            .padding(.top, 2)

            HStack(spacing: 6) {
                kindChip("Reach it by a date", .byDate)
                kindChip("Stay at or under it", .stay)
            }
            .padding(.top, 6)

            if plan.kind == .byDate {
                HStack {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("by").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                        Text(plan.end.withYear).font(.system(size: 22, weight: .ultraLight)).foregroundStyle(Theme.ink)
                    }
                    Spacer()
                    stepButton("−", "Date: a month sooner") { moveEnd(-1) }
                    stepButton("+", "Date: a month later") { moveEnd(1) }
                }
                .padding(.top, 4)
            }

            if let now {
                let line = summary(now: now)
                HStack(spacing: 0) {
                    Text(line.lead).fontWeight(.medium).foregroundStyle(line.good ? Theme.weight : Theme.ink)
                    Text(line.tail).foregroundStyle(Theme.muted)
                }
                .font(.system(size: 13, weight: .light))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            }
            weightNote(recentWeight(), size: 12)
                .frame(minHeight: 30)
        }
        .padding(.top, 14)
        .padding(.bottom, 8)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var bodyFatSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel("Body fat")
            if let fat = plan.bodyFat {
                HStack {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(percent(fat)).font(.system(size: 30, weight: .ultraLight)).foregroundStyle(Theme.ink)
                        Text("or lower").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    stepButton("−", "Body fat: lower") { plan.bodyFat = max(3, fat - 0.5) }
                    stepButton("+", "Body fat: raise") { plan.bodyFat = min(60, fat + 0.5) }
                }
                .padding(.top, 2)
                HStack {
                    weightNote(recentFat(fat), size: 12)
                    Spacer(minLength: 8)
                    Button("No body fat plan") { plan.bodyFat = nil }
                        .font(.system(size: 12, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .frame(minHeight: 44)
                }
            } else {
                Button {
                    let avg = log.average(.bodyFat, from: today.adding(days: -29), through: today).value ?? 22
                    plan.bodyFat = ((avg - 2) * 2).rounded(.down) / 2
                } label: {
                    HStack {
                        Text("Add a body fat plan")
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .light))
                    }
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(Theme.ink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 4)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func summary(now: Double) -> (lead: String, tail: String, good: Bool) {
        guard plan.kind == .byDate else {
            return ("Stay at or under \(unit.goal(plan.goal)) \(unit.rawValue)", " · each weigh-in is checked against it", false)
        }
        // From where you are now, as a new line would start.
        let fresh = WeightPlan(goal: plan.goal, kind: .byDate, start: today, startWeight: now, end: plan.end, bodyFat: nil)
        let left = fresh.toGo(from: now, today: today)
        if left.kg <= 0 {
            return ("You’re there already", " · your week averages \(unit.text(now))", true)
        }
        let weeks = "\(left.weeks) week\(left.weeks == 1 ? "" : "s")"
        let tail = WeightPlan.isFast(perWeek: left.perWeek, weight: now)
            ? " · \(unit.amount(left.perWeek)) a week, faster than 1% of your weight a week"
            : " · about \(unit.amount(left.perWeek)) a week"
        return ("\(unit.amount(left.kg)) to go in \(weeks)", tail, false)
    }

    private func recentWeight() -> String {
        let last30 = log.average(.weight, from: today.adding(days: -29), through: today)
        guard let avg = last30.value else { return "No weigh-ins in the last 30 days." }
        if plan.kind == .stay {
            let under = log.between(today.adding(days: -29), today).filter { $0.kg <= plan.goal + 1e-9 }.count
            return "Last 30 days: \(under) of \(last30.count) weigh-ins at or under \(unit.goal(plan.goal)) \(unit.rawValue)"
        }
        let before = log.average(.weight, from: today.adding(days: -59), through: today.adding(days: -30)).value
        guard let before else { return "Last 30 days: \(unit.text(avg)) average" }
        return "Last 30 days: \(unit.text(avg)) average, \(unit.amount(avg - before)) \(avg <= before ? "under" : "over") the 30 before"
    }

    private func recentFat(_ target: Double) -> String {
        let days = log.between(today.adding(days: -29), today).compactMap(\.bodyFat)
        guard !days.isEmpty else { return "No body fat in the last 30 days." }
        let avg = days.reduce(0, +) / Double(days.count)
        let under = days.filter { $0 <= target + 1e-9 }.count
        return "Last 30 days: \(String(format: "%.1f", avg))% average · \(under) of \(days.count) at or under"
    }

    private func moveGoal(_ steps: Double) {
        let shown = (unit.value(plan.goal) / unit.step).rounded() + steps
        plan.goal = unit.kg(min(max(shown * unit.step, unit == .lb ? 70 : 30), unit == .lb ? 500 : 230))
    }

    private func moveEnd(_ months: Int) {
        var m = plan.end.month + months, y = plan.end.year
        if m > 12 { m -= 12; y += 1 }
        if m < 1 { m += 12; y -= 1 }
        let next = Day(year: y, month: m, day: 1)
        guard next >= earliestEnd, next <= today.adding(days: 365 * 3) else { return }
        plan.end = next
    }

    private func kindChip(_ title: String, _ kind: WeightPlan.Kind) -> some View {
        let on = plan.kind == kind
        return Button {
            plan.kind = kind
            if kind == .byDate && plan.end < earliestEnd {
                plan.end = Day(year: today.year + (today.month > 6 ? 1 : 0), month: (today.month + 5) % 12 + 1, day: 1)
            }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: on ? .medium : .regular))
                .foregroundStyle(on ? Theme.paper : Theme.ink)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(Capsule().fill(on ? Theme.ink : Color.clear))
                .overlay(Capsule().stroke(on ? Theme.ink : Theme.line, lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func stepButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(.system(size: 20, weight: .ultraLight))
                .foregroundStyle(Theme.ink)
                .frame(width: 44, height: 44)
                .overlay(Circle().stroke(Theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// A new plan's line starts from this week; so does one switched to a date. Otherwise the line
    /// keeps its start, and a new goal or date just moves where it ends.
    private func save() {
        var out = plan
        if isNew || (plan.kind == .byDate && original.kind != .byDate) {
            out.start = today
            out.startWeight = log.recent(asOf: today) ?? plan.startWeight
        }
        onSave(out)
        dismiss()
    }
}
