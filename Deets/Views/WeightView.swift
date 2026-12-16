import SwiftUI
import DeetsCore

/// The pages inside Weight.
enum WeightPage: String, CaseIterable {
    case weighIns = "Weigh-ins", trend = "Trend"
}

/// Weight and body fat from Apple Health (Withings Health Mate writes there): a year of weigh-ins,
/// a dot a day that grows with your weight across your usual range, and the trend against the plan.
/// Pull either page down to read Apple Health again.
struct WeightView: View {
    @ObservedObject private var health = WeightHealth.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("weightPlan") private var planJSON = ""
    /// Where the dots on Weigh-ins start and stop growing, in kilograms; 0 until set (then the
    /// usual range from the weigh-ins is used).
    @AppStorage("weightDotLow") private var dotLow = 0.0
    @AppStorage("weightDotHigh") private var dotHigh = 0.0

    @State private var page: WeightPage = .weighIns
    @State private var year = AppClock.today.year
    @State private var editingPlan = false
    @State private var editingDots = false

    private var plan: WeightPlan? {
        guard !planJSON.isEmpty, let data = planJSON.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(WeightPlan.self, from: data)
    }

    var body: some View {
        let today = AppClock.today
        let log = WeightLog(weighIns: health.weighIns)
        let plan = self.plan
        let usual = WeightDots.usualRange(log.between(today.adding(days: -364), today).map(\.kg), unit: health.unit)
            ?? WeightDots.usualRange(log.weighIns.map(\.kg), unit: health.unit)
        let dots: (low: Double, high: Double)? = dotLow > 0 && dotHigh > dotLow ? (low: dotLow, high: dotHigh) : usual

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
                        PullToRead {
                            WeighInsPage(log: log, plan: plan, unit: health.unit, year: year, today: today, dots: dots,
                                         onPlan: { editingPlan = true }, onDots: { editingDots = true })
                        }
                        .tag(WeightPage.weighIns)
                        PullToRead {
                            WeightTrendPage(log: log, plan: plan, unit: health.unit, today: today,
                                            onPlan: { editingPlan = true })
                        }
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
        .sheet(isPresented: $editingDots) {
            if let dots {
                WeightDotsView(low: dots.low, high: dots.high, usual: usual, unit: health.unit) { low, high in
                    dotLow = low
                    dotHigh = high
                }
                .presentationDetents([.medium, .large])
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

/// "75%" for a most-days plan's share.
private func sharePercent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }

/// "Plan: 178 lb by Jun 1, 2027 · body fat 20% or lower"
private func planSummary(_ plan: WeightPlan, unit: WeightUnit) -> String {
    let goal = "\(unit.goal(plan.goal)) \(unit.rawValue)"
    let weight: String
    switch plan.kind {
    case .byDate: weight = "\(goal) by \(plan.end.withYear)"
    case .stay: weight = "stay at or under \(goal)"
    case .mostDays: weight = "\(goal) or under on \(sharePercent(plan.daysShare)) of days"
    }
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
    /// The weights where dots start and stop growing (kg).
    let dots: (low: Double, high: Double)?
    let onPlan: () -> Void
    let onDots: () -> Void

    @State private var picked: Day?

    var body: some View {
        let yearEnd = min(today, Day(year: year, month: 12, day: 31))
        let jan1 = Day(year: year, month: 1, day: 1)
        let inYear = log.between(jan1, yearEnd)
        let latest = inYear.last
        let shown = picked ?? latest?.day ?? yearEnd
        let legend = dots.map {
            "Dots grow from \(unit.goal($0.low)) to \(unit.goal($0.high)) \(unit.rawValue); under \(unit.goal($0.low)) is a point."
        } ?? "A dot for each weigh-in."

        VStack(alignment: .leading, spacing: 0) {
            headline(latest: latest, inYear: inYear, jan1: jan1, yearEnd: yearEnd)

            if year == today.year {
                WeightPlanLink(plan: plan, unit: unit, action: onPlan)
            }

            VStack(spacing: 0) {
                ForEach(1...12, id: \.self) { month in
                    WeighInMonthRow(year: year, month: month, log: log, unit: unit,
                                    low: dots?.low ?? 0, high: dots?.high ?? 0,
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

            Button(action: onDots) {
                HStack(spacing: 0) {
                    Text(legend).foregroundStyle(Theme.muted)
                    Text(" Change").foregroundStyle(Theme.ink)
                }
                .font(.system(size: 11, weight: .light))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(minHeight: 28, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dot sizes: \(legend)")
            .padding(.top, 2)

            WeighInDetail(log: log, plan: plan, unit: unit, day: shown, last: yearEnd)
                .padding(.top, 8)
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
                weightNote("Nothing new from Apple Health since \(latest.day.shortTitle). If you’ve weighed in since, open Health Mate so it syncs, then pull down here.", size: 12)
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
        if plan.kind == .mostDays {
            // "23 of 28 days at or under 179 lb · last 30 days", marigold when that's the plan's share.
            let d = plan.daysAtOrUnder(log, from: today.adding(days: -29), through: today)
            guard d.counted > 0 else { return ("", "No weigh-ins in the last 30 days", false) }
            return ("\(d.met) of \(d.counted) days at or under \(unit.goal(plan.goal)) \(unit.rawValue)", " · last 30 days",
                    plan.meetsShare(met: d.met, counted: d.counted) ?? false)
        }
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

/// One month: a marigold dot per weigh-in, bigger for heavier days, and the month's average.
private struct WeighInMonthRow: View {
    let year: Int
    let month: Int
    let log: WeightLog
    let unit: WeightUnit
    /// The usual range (kg): the smallest dot at `low`, the largest at `high` and up, a point under `low`.
    let low: Double
    let high: Double
    let last: Day
    let selected: Day?

    static let height: CGFloat = 26
    static let minHeight: CGFloat = 20
    static let labelWidth: CGFloat = 28
    static let averageWidth: CGFloat = 44
    private static let bleed: CGFloat = 10

    /// A weigh-in's dot: its area grows with weight across the range; under the range, a point.
    static func radius(_ kg: Double, low: Double, high: Double, biggest: CGFloat) -> CGFloat {
        guard let size = WeightDots.size(kg, low: low, high: high) else { return 0.9 }
        let smallest: CGFloat = 1.8
        return (smallest * smallest + CGFloat(size) * (biggest * biggest - smallest * smallest)).squareRoot()
    }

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
                        Self.radius(kg, low: low, high: high, biggest: biggest)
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
                cell("Week of \(weekStart.shortTitle)", week.value.map { unit.number($0) } ?? "—",
                     sub(weekStart, weekStart.adding(days: 6), count: week.count), Theme.ink)
                cell(monthLong[day.month - 1], month.value.map { unit.number($0) } ?? "—",
                     sub(day.monthStart, day.monthEnd, count: month.count), Theme.ink)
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

    /// The weigh-ins, or on a most-days plan, how many of those days were at or under the goal.
    private func sub(_ from: Day, _ through: Day, count n: Int) -> String {
        guard let plan, plan.kind == .mostDays, n > 0 else { return count(n) }
        let d = plan.daysAtOrUnder(log, from: from, through: through)
        return "\(d.met) of \(d.counted) on plan"
    }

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

/// Weight and body fat over a week, a month, a year, everything or the plan: each weigh-in on the
/// shorter stretches and weekly averages on the longer ones, a straight trend line through them,
/// and the plan's line dashed.
private struct WeightTrendPage: View {
    let log: WeightLog
    let plan: WeightPlan?
    let unit: WeightUnit
    let today: Day
    let onPlan: () -> Void

    @AppStorage("weightTrendRange") private var rangeRaw = WeightRange.month.rawValue
    /// The point picked on the charts (its day on the axis); nil shows the latest.
    @State private var picked: Day?

    /// A point on the charts: one weigh-in, or a week's average.
    struct Point {
        /// Where it sits on the axis (a week's sits mid-week, or today for this week).
        let day: Day
        let kg: Double
        let bodyFat: Double?
        let count: Int
        /// The week it averages; nil for a single weigh-in.
        let weekStart: Day?
    }

    var body: some View {
        let ranges = WeightRange.allCases.filter { $0 != .plan || plan != nil }
        let current = WeightRange(rawValue: rangeRaw).flatMap { ranges.contains($0) ? $0 : nil } ?? .month
        let span = current.days(log: log, plan: plan, today: today)
        let series = self.series(current, span: span)
        let shown = picked.flatMap { d in series.first(where: { $0.day == d }) } ?? series.last

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ForEach(ranges, id: \.self) { r in
                    Button { rangeRaw = r.rawValue; picked = nil } label: {
                        Text(r.rawValue)
                            .font(.system(size: 13, weight: r == current ? .medium : .regular))
                            .foregroundStyle(r == current ? Theme.paper : Theme.ink)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 11)
                            .frame(height: 32)
                            .background(Capsule().fill(r == current ? Theme.ink : Color.clear))
                            .overlay(Capsule().stroke(r == current ? Theme.ink : Theme.line, lineWidth: 1))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(r == current ? .isSelected : [])
                }
                Spacer(minLength: 0)
            }

            if let shown {
                HStack(spacing: 8) {
                    Text(caption(shown))
                        .font(.system(size: 13, weight: .light))
                        .foregroundStyle(picked == nil ? Theme.muted : Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    if picked != nil {
                        Button("Latest") { picked = nil }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Theme.weight)
                    }
                }
                .frame(minHeight: 30)

                block(.weight, series: series, shown: shown, span: span, range: current)
                    .padding(.top, 2)
                if series.contains(where: { $0.bodyFat != nil }) {
                    block(.bodyFat, series: series, shown: shown, span: span, range: current)
                        .padding(.top, 16)
                }
                weightNote(key(range: current), size: 11).padding(.top, 10)
            } else {
                weightNote(current == .week ? "No weigh-ins in the last 7 days." : "No weigh-ins in this stretch.", size: 13)
                    .padding(.top, 16)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// Each weigh-in for Week and Month; weekly averages for the longer stretches.
    private func series(_ range: WeightRange, span: (from: Day, through: Day)) -> [Point] {
        if range.isDaily {
            return log.between(span.from, today).map {
                Point(day: $0.day, kg: $0.kg, bodyFat: $0.bodyFat, count: 1, weekStart: nil)
            }
        }
        return log.weeks(from: span.from, through: today).map {
            Point(day: min($0.start.adding(days: 3), today), kg: $0.kg, bodyFat: $0.bodyFat, count: $0.count,
                  weekStart: $0.start)
        }
    }

    /// What the big numbers are: "Today’s weigh-in", or "Average for this week so far · 3 weigh-ins".
    private func caption(_ p: Point) -> String {
        guard let start = p.weekStart else {
            if p.day == today { return "Today’s weigh-in" }
            if p.day == today.adding(days: -1) { return "Yesterday’s weigh-in" }
            return "Weigh-in on \(p.day.weekdayName), \(p.day.shortTitle)"
        }
        let count = "\(p.count) weigh-in\(p.count == 1 ? "" : "s")"
        if start == today.weekStart { return "Average for this week so far · \(count)" }
        return "Average for the week of \(start.shortTitle) · \(count)"
    }

    private func key(range: WeightRange) -> String {
        var parts = [range.isDaily ? "Dots: each weigh-in." : "Line: weekly averages."]
        if range == .plan { parts.append("Faint dots: each weigh-in.") }
        parts.append("Straight line: the trend.")
        if let plan {
            let weight = plan.kind == .byDate ? "the plan’s pace to \(unit.goal(plan.goal)) \(unit.rawValue)"
                                              : "\(unit.goal(plan.goal)) \(unit.rawValue)"
            parts.append("Dashed: \(weight)" + (plan.bodyFat.map { " and \(percent($0)) body fat." } ?? "."))
        }
        return parts.joined(separator: " ")
    }

    @ViewBuilder
    private func block(_ measure: WeightMeasure, series: [Point], shown: Point, span: (from: Day, through: Day),
                       range: WeightRange) -> some View {
        let isWeight = measure == .weight
        let rows = series.compactMap { p -> (Day, Double)? in
            if isWeight { return (p.day, unit.value(p.kg)) }
            return p.bodyFat.map { (p.day, $0) }
        }
        let value: Double? = isWeight ? unit.value(shown.kg) : shown.bodyFat
        let faint: [(Day, Double)] = range != .plan ? [] : log.between(span.from, today).compactMap { w -> (Day, Double)? in
            if isWeight { return (w.day, unit.value(w.kg)) }
            return w.bodyFat.map { (w.day, $0) }
        }
        let trend = log.trend(measure, from: span.from, through: today)
        let trendLine: [(Day, Double)] = trend.map { t -> [(Day, Double)] in
            if isWeight { return [(t.start, unit.value(t.startValue)), (t.end, unit.value(t.endValue))] }
            return [(t.start, t.startValue), (t.end, t.endValue)]
        } ?? []
        // A week or a month moves by the week; longer stretches by the month.
        let rate: Double? = trend.map { range.isDaily ? $0.perWeek : $0.perMonth }
        let rateText: String? = rate.map { r -> String in
            (isWeight ? unit.change(r) : points(r)) + (range.isDaily ? " a week" : " a month")
        }
        let good = rate.map { r in isWeight ? isGood(r, plan: plan) : (plan?.bodyFat != nil && r < 0) } ?? false
        // The goal gets its own label on the longer stretches; a week or a month keeps to the
        // weigh-ins, with the plan's pace dashed where it passes.
        let goal: Double? = range.isDaily ? nil : (isWeight ? plan.map { unit.value($0.goal) } : plan?.bodyFat)
        let dashed = planLine(isWeight: isWeight, span: span)
        let minSpan: Double = isWeight ? (unit == .lb ? 8.0 : 4.0) * (range.isDaily ? 0.5 : 1.0) : (range.isDaily ? 2.0 : 4.0)
        let scale = WeightScale(values: rows.map(\.1) + faint.map(\.1) + dashed.map(\.1) + trendLine.map(\.1),
                                goal: goal, minSpan: minSpan)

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
                Text(value.map { String(format: "%.1f", $0) } ?? "—")
                    .font(.system(size: 34, weight: .ultraLight))
                    .tracking(-1)
                    .foregroundStyle(Theme.ink)
                Text(isWeight ? unit.rawValue : "%").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                Spacer(minLength: 4)
                if let rateText {
                    HStack(spacing: 0) {
                        Text("Trend ").foregroundStyle(Theme.muted)
                        Text(rateText).fontWeight(.medium).foregroundStyle(good ? Theme.weight : Theme.ink)
                    }
                    .font(.system(size: 13, weight: .light))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
            }
            .accessibilityElement(children: .combine)
            WeightChart(from: span.from, through: span.through, today: today, line: rows, pointDots: range.isDaily,
                        faint: faint, plan: dashed, trend: trendLine, goal: goal,
                        goalTag: goal.map { isWeight ? unit.goal(unit.kg($0)) : percent($0) },
                        scale: scale, selected: rows.firstIndex(where: { $0.0 == shown.day }),
                        showSelection: picked != nil, height: isWeight ? 168 : 104, picked: $picked,
                        days: series.map(\.day))
                .padding(.top, 6)
            WeightAxis(from: span.from, through: span.through, range: range)
                .padding(.top, 4)
        }
    }

    /// The plan's dashed line across the chart: from its start (or the chart's) along its pace to
    /// the goal by its date, then level; a stay-under plan and body fat are level throughout.
    private func planLine(isWeight: Bool, span: (from: Day, through: Day)) -> [(Day, Double)] {
        guard let plan else { return [] }
        let a = max(span.from, plan.start)
        guard a <= span.through else { return [] }
        if isWeight {
            guard plan.kind == .byDate else {
                return [(a, unit.value(plan.goal)), (span.through, unit.value(plan.goal))]
            }
            guard plan.end <= span.through else {
                return [(a, unit.value(plan.pace(on: a))), (span.through, unit.value(plan.pace(on: span.through)))]
            }
            var line: [(Day, Double)] = [(a, unit.value(plan.pace(on: a))), (max(a, plan.end), unit.value(plan.goal))]
            if plan.end < span.through { line.append((span.through, unit.value(plan.goal))) }
            return line
        }
        guard let fat = plan.bodyFat else { return [] }
        return [(a, fat), (span.through, fat)]
    }

    /// "Plan: 178 lb by Jun 1 ›" above a chart.
    private func planLabel(_ plan: WeightPlan, isWeight: Bool) -> String {
        let goal = "\(unit.goal(plan.goal)) \(unit.rawValue)"
        let what: String
        if isWeight {
            switch plan.kind {
            case .byDate: what = "\(goal) by \(plan.end.shortTitle)"
            case .stay: what = "at or under \(goal)"
            case .mostDays: what = "\(goal) on \(sharePercent(plan.daysShare)) of days"
            }
        } else {
            what = "\(percent(plan.bodyFat ?? 0)) or lower"
        }
        return "Plan: \(what) ›"
    }
}

/// A trend chart: the weigh-ins (dots joined up) or weekly averages as a marigold line, each
/// weigh-in faint on the plan's stretch, the straight trend line, the plan dashed, and gridlines
/// labelled at the right. Drag across it to pick a point.
private struct WeightChart: View {
    let from: Day
    let through: Day
    let today: Day
    let line: [(Day, Double)]
    /// Draw each point as a dot too (Week and Month, where each point is a weigh-in).
    let pointDots: Bool
    let faint: [(Day, Double)]
    let plan: [(Day, Double)]
    let trend: [(Day, Double)]
    let goal: Double?
    let goalTag: String?
    let scale: WeightScale
    let selected: Int?
    let showSelection: Bool
    let height: CGFloat
    @Binding var picked: Day?
    /// The days that can be picked.
    let days: [Day]

    static let labelWidth: CGFloat = 30

    var body: some View {
        Canvas { ctx, size in
            let w = size.width - Self.labelWidth
            let total = Double(max(1, from.days(to: through)))
            func x(_ d: Day) -> CGFloat { CGFloat(Double(from.days(to: d)) / total) * w }
            func y(_ v: Double) -> CGFloat { size.height - CGFloat(scale.fraction(v)) * size.height }
            func path(_ points: [(Day, Double)]) -> Path {
                var p = Path()
                guard let first = points.first else { return p }
                p.move(to: CGPoint(x: x(first.0), y: y(first.1)))
                for q in points.dropFirst() { p.addLine(to: CGPoint(x: x(q.0), y: y(q.1))) }
                return p
            }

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
            var faintDots = Path()
            for (d, v) in faint {
                faintDots.addEllipse(in: CGRect(x: x(d) - 1.6, y: y(v) - 1.6, width: 3.2, height: 3.2))
            }
            ctx.fill(faintDots, with: .color(Theme.weight.opacity(0.3)))
            if plan.count >= 2 {
                ctx.stroke(path(plan), with: .color(Theme.ink), style: Theme.planStroke)
            }
            if !line.isEmpty {
                ctx.stroke(path(line), with: .color(Theme.weight),
                           style: StrokeStyle(lineWidth: pointDots ? 1.5 : 2.25, lineCap: .round, lineJoin: .round))
            }
            if pointDots {
                let r: CGFloat = line.count <= 7 ? 3.5 : 2.75
                var dots = Path()
                for (d, v) in line { dots.addEllipse(in: CGRect(x: x(d) - r, y: y(v) - r, width: r * 2, height: r * 2)) }
                ctx.fill(dots, with: .color(Theme.weight))
            }
            if trend.count >= 2 {
                ctx.stroke(path(trend), with: .color(Theme.ink.opacity(0.6)),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
            if let selected, line.indices.contains(selected) {
                let p = CGPoint(x: x(line[selected].0), y: y(line[selected].1))
                if showSelection {
                    var mark = Path()
                    mark.move(to: CGPoint(x: p.x, y: 0))
                    mark.addLine(to: CGPoint(x: p.x, y: size.height))
                    ctx.stroke(mark, with: .color(Theme.ink.opacity(0.35)), lineWidth: 1)
                }
                let ring = Path(ellipseIn: CGRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9))
                ctx.fill(ring, with: .color(Theme.paper))
                ctx.stroke(ring, with: .color(Theme.weight), lineWidth: 2)
            }
            if let goal, let goalTag, goal >= scale.low, goal <= scale.high {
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

    /// The point nearest the finger.
    private func pick(at px: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        let total = Double(max(1, from.days(to: through)))
        let day = from.adding(days: Int((Double(px / width) * total).rounded()))
        guard let best = days.min(by: { abs($0.days(to: day)) < abs($1.days(to: day)) }) else { return }
        if best != picked { picked = best }
    }

    private var accessibilityText: String {
        guard let first = line.first, let last = line.last else { return "No weigh-ins" }
        var text = "\(pointDots ? "Weigh-ins" : "Weekly averages") from \(String(format: "%.1f", first.1)) to \(String(format: "%.1f", last.1))"
        if let goalTag { text += ". Plan: \(goalTag)" }
        return text
    }
}

/// Day, week, month or year labels under a trend chart.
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
                    .position(x: item.x, y: 7)
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }

    /// Each label and where its middle goes.
    private func labels(width: CGFloat) -> [(text: String, x: CGFloat)] {
        let total = Double(max(1, from.days(to: through)))
        func x(_ d: Day) -> CGFloat { CGFloat(Double(from.days(to: d)) / total) * width }
        var out: [(text: String, x: CGFloat)] = []
        switch range {
        case .week:
            // Each day's initial, under its weigh-in.
            for i in 0...max(0, from.days(to: through)) {
                let d = from.adding(days: i)
                out.append((text: d.initial, x: x(d)))
            }
            return out
        case .month:
            // Each Monday.
            var d = from
            while d <= through {
                let px = x(d)
                if d.weekday == 2 && px >= 14 && px <= width - 14 { out.append((text: d.shortTitle, x: px)) }
                d = d.adding(days: 1)
            }
            return out
        case .year, .all, .plan:
            break
        }
        // Months (or years) from the first whole month, each label just after its month begins.
        var m = from.monthStart
        if m < from { m = m.monthEnd.adding(days: 1) }
        while m <= through {
            let show: Bool
            switch range {
            case .year: show = m.month % 3 == 1
            case .all: show = m.month == 1
            default: show = true
            }
            let px = x(m)
            if show && px <= width - 18 && (out.last.map { px + 10 - $0.x >= 28 } ?? true) {
                let text = range == .all || (range == .year && m.month == 1) ? String(m.year) : monthShort[m.month - 1]
                out.append((text: text, x: px + 10))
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

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    kindChip("Reach it by a date", .byDate)
                    kindChip("Stay at or under it", .stay)
                }
                kindChip("At or under it most days", .mostDays)
            }
            .padding(.top, 6)

            if plan.kind == .mostDays {
                HStack {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("on").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                        Text(sharePercent(plan.daysShare)).font(.system(size: 22, weight: .ultraLight)).foregroundStyle(Theme.ink)
                        Text("of days").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    stepButton("−", "Share of days: lower") { moveShare(-1) }
                    stepButton("+", "Share of days: raise") { moveShare(1) }
                }
                .padding(.top, 4)
            }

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
        if plan.kind == .mostDays {
            return ("At or under \(unit.goal(plan.goal)) \(unit.rawValue) on \(sharePercent(plan.daysShare)) of days",
                    " · each day’s first weigh-in counts", false)
        }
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
        if plan.kind == .mostDays {
            let d = plan.daysAtOrUnder(log, from: today.adding(days: -29), through: today)
            let share = Int((Double(d.met) / Double(max(1, d.counted)) * 100).rounded())
            return "Last 30 days: \(d.met) of \(d.counted) days at or under \(unit.goal(plan.goal)) \(unit.rawValue) (\(share)%)"
        }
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

    /// Five points of the share at a time, from 50% to 95%.
    private func moveShare(_ steps: Double) {
        let next = ((plan.daysShare + steps * 0.05) * 20).rounded() / 20
        plan.share = min(max(next, WeightPlan.shareRange.lowerBound), WeightPlan.shareRange.upperBound)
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

// MARK: - Dot sizes

/// Where the dots on Weigh-ins start and stop growing.
private struct WeightDotsView: View {
    let usual: (low: Double, high: Double)?
    let unit: WeightUnit
    let onSave: (Double, Double) -> Void

    @Environment(\.dismiss) private var dismiss
    /// In the shown unit, on whole steps.
    @State private var low: Double
    @State private var high: Double

    init(low: Double, high: Double, usual: (low: Double, high: Double)?, unit: WeightUnit,
         onSave: @escaping (Double, Double) -> Void) {
        self.usual = usual
        self.unit = unit
        self.onSave = onSave
        _low = State(initialValue: (unit.value(low) / unit.step).rounded() * unit.step)
        _high = State(initialValue: (unit.value(high) / unit.step).rounded() * unit.step)
    }

    var body: some View {
        let step = unit.step
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Text("Dot sizes").font(.system(size: 17, weight: .medium))
                HStack {
                    Button("Cancel") { dismiss() }
                        .font(.system(size: 17, weight: .light))
                        .foregroundStyle(Theme.muted)
                    Spacer()
                    Button("Save") {
                        onSave(unit.kg(low), unit.kg(high))
                        dismiss()
                    }
                    .font(.system(size: 17, weight: .medium))
                }
            }
            .foregroundStyle(Theme.ink)
            .frame(minHeight: 44)
            .padding(.top, 12)

            Text("Dots on Weigh-ins grow with your weight between these two. Under the smallest, a weigh-in is just a point.")
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

            VStack(alignment: .leading, spacing: 18) {
                stepper("Smallest dot at", value: low,
                        minus: { low = max(step, low - step) }, plus: { low = min(high - 2 * step, low + step) },
                        minusLabel: "Lower the smallest", plusLabel: "Raise the smallest")
                stepper("Largest dot at", value: high,
                        minus: { high = max(low + 2 * step, high - step) }, plus: { high += step },
                        minusLabel: "Lower the largest", plusLabel: "Raise the largest")
            }
            .padding(.top, 20)

            preview.padding(.top, 24)

            if let usual {
                let usualLow = (unit.value(usual.low) / step).rounded() * step
                let usualHigh = (unit.value(usual.high) / step).rounded() * step
                if usualLow != low || usualHigh != high {
                    Button {
                        low = usualLow
                        high = usualHigh
                    } label: {
                        Text("Use your usual range: \(number(usualLow))–\(number(usualHigh)) \(unit.rawValue)")
                            .font(.system(size: 15, weight: .light))
                            .foregroundStyle(Theme.ink)
                            .underline()
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 16)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .background(Theme.paper.ignoresSafeArea())
    }

    private func number(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }

    private func stepper(_ title: String, value: Double, minus: @escaping () -> Void, plus: @escaping () -> Void,
                         minusLabel: String, plusLabel: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(title)
            AmountStepper(value: "\(number(value)) \(unit.rawValue)", minus: minus, plus: plus,
                          minusLabel: minusLabel, plusLabel: plusLabel)
        }
    }

    /// Weigh-ins from just under the range to its top, drawn as on Weigh-ins but twice the size.
    private var preview: some View {
        let values: [Double] = [low - 2 * unit.step, low, low + (high - low) / 4, low + (high - low) / 2,
                                low + (high - low) * 3 / 4, high]
        return HStack(alignment: .bottom, spacing: 0) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                let r = WeighInMonthRow.radius(unit.kg(v), low: unit.kg(low), high: unit.kg(high), biggest: 4.4) * 2
                VStack(spacing: 6) {
                    Circle().fill(Theme.weight)
                        .frame(width: r * 2, height: r * 2)
                        .frame(height: 22)
                    Text(number(v)).font(.system(size: 11, weight: .light)).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A page that fits the screen and can be pulled down to read Apple Health again (Health Mate
/// still has to have passed the weigh-in on).
private struct PullToRead<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content()
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.always)
            .refreshable { await WeightHealth.shared.refresh(force: true) }
        }
    }
}
