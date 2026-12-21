import SwiftUI
import DeetsCore

/// The pages inside Activity.
enum ActivityPage: String, CaseIterable {
    case days = "Days", trend = "Trend"
}

/// Activity from Apple Health, where the Apple Watch writes it: a year of active days (a strength
/// workout, the active-day steps or going over the plan's heart rate), each dot bigger for a harder
/// day, and the three weekly plans over a week, a month, a year or all time. Pull either page down
/// to read Apple Health again.
struct ActivityView: View {
    @EnvironmentObject private var health: ActivityHealth
    @Environment(\.readOnly) private var readOnly
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(ActivityPlansStore.key) private var plansJSON = ""
    @AppStorage("activityTrendRange") private var rangeRaw = ActivityRange.year.rawValue

    @State private var page: ActivityPage = .days
    @State private var year = AppClock.today.year
    @State private var editingPlans = false

    private var range: ActivityRange { ActivityRange(rawValue: rangeRaw) ?? .year }

    /// Counting times over the heart rate starts the week Activity is first opened (nine weeks
    /// earlier in screenshots, so there's something to show).
    private static func firstWeek(_ today: Day) -> Day {
        AppClock.isDemo ? DemoData.activityStart(today: today) : today.weekStart
    }

    var body: some View {
        let today = AppClock.today
        let log = ActivityLog(days: health.days)
        let plans = ActivityPlansStore.decode(plansJSON) ?? ActivityPlans(since: Self.firstWeek(today))

        VStack(spacing: 0) {
            header(log, today: today)
                .foregroundStyle(Theme.ink)
                .frame(height: 44)
                .padding(.horizontal, 24)

            switch health.access {
            case .unavailable:
                activityNote("Apple Health isn’t available on this device.", size: 13)
                    .padding(.horizontal, 24).padding(.top, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer()
            case .notAsked:
                if health.checked {
                    ConnectActivity { Task { await health.connect() } }.padding(.horizontal, 24)
                }
                Spacer()
            case .asked:
                if log.isEmpty {
                    Group {
                        if health.loaded { NoActivityYet() } else { GettingActivity() }
                    }
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    TabView(selection: $page) {
                        ActivityPullToRead {
                            ActivityDaysPage(log: log, plans: plans, year: year, today: today,
                                             onWeek: { withAnimation(.easeOut(duration: 0.3)) { page = .trend } })
                        }
                        .tag(ActivityPage.days)
                        ActivityPullToRead {
                            ActivityTrendPage(log: log, plans: plans, today: today, range: range,
                                              pick: { (r: ActivityRange) in rangeRaw = r.rawValue },
                                              onPlans: { if !readOnly { editingPlans = true } })
                        }
                        .tag(ActivityPage.trend)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                }
            }
        }
        .task {
            if plansJSON.isEmpty {
                plansJSON = ActivityPlansStore.encode(ActivityPlans(since: Self.firstWeek(AppClock.today)))
            }
            await health.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await health.refresh() } }
        }
        .sheet(isPresented: $editingPlans) {
            ActivityPlansView(start: plans, log: log, today: today) { (saved: ActivityPlans) in
                plansJSON = ActivityPlansStore.encode(saved)
                // A new heart rate means counting the times over it again.
                if saved.heartRate != plans.heartRate { Task { await health.refresh() } }
            }
        }
    }

    @ViewBuilder
    private func header(_ log: ActivityLog, today: Day) -> some View {
        HStack(spacing: 0) {
            if health.access == .asked && !log.isEmpty {
                HStack(spacing: 14) {
                    ForEach(ActivityPage.allCases, id: \.self) { item in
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
                if page == .days {
                    YearPicker(year: $year, first: min(log.first?.year ?? today.year, today.year), last: today.year,
                               chevronWidth: 32)
                } else {
                    Text(ActivityTrendPage.periodText(range, log: log, today: today))
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(Theme.muted)
                }
            } else {
                Text("Activity").font(.system(size: 17, weight: .semibold))
                Spacer()
            }
        }
    }
}

// MARK: - Shared bits

private func activityNote(_ text: String, size: CGFloat) -> some View {
    Text(text)
        .font(.system(size: size, weight: .light))
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
}

private let activityMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
private let activityMonthNames = ["January", "February", "March", "April", "May", "June", "July", "August",
                                  "September", "October", "November", "December"]
private let activityMonthLetters = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]

/// "10k", for the active-day steps.
private func stepsShort(_ plans: ActivityPlans) -> String {
    plans.activeSteps % 1000 == 0 ? "\(plans.activeSteps / 1000)k" : Format.whole(Double(plans.activeSteps))
}

private struct ConnectActivity: View {
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Your activity, from Apple Health")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 20)
            activityNote("Your Apple Watch saves workouts, steps and heart rate to Apple Health. JoshDeets reads them to show your active days and how each week does against your plans: strength training, steps and max heart rate.", size: 15)
                .padding(.top, 12)
            activityNote("JoshDeets only reads them. It keeps a copy on this iPhone so Activity opens straight away, and never sends it to iCloud.", size: 15)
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

private struct GettingActivity: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("Getting your activity…").font(.system(size: 15, weight: .light)).foregroundStyle(Theme.muted)
        }
        .padding(.top, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NoActivityYet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("No activity in Apple Health yet")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            activityNote("Wear your Apple Watch and it fills in. If your workouts, steps and heart rate are in Health but not here, check Settings › Privacy & Security › Health › JoshDeets.", size: 15)
                .padding(.top, 10)
        }
    }
}

/// A page that fits the screen and can be pulled down to read Apple Health again.
private struct ActivityPullToRead<Content: View>: View {
    @Environment(\.readOnly) private var readOnly
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content()
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.always)
            .refreshable {
                if readOnly { await Following.shared.refreshAll() } else { await ActivityHealth.shared.refresh(force: true) }
            }
        }
    }
}

// MARK: - Days

/// A year of active days, a green dot each, bigger for a harder day, with this week against the
/// plans and the picked day's details.
private struct ActivityDaysPage: View {
    let log: ActivityLog
    let plans: ActivityPlans
    let year: Int
    let today: Day
    let onWeek: () -> Void

    @State private var picked: Day?

    var body: some View {
        let yearEnd = min(today, Day(year: year, month: 12, day: 31))
        let jan1 = Day(year: year, month: 1, day: 1)
        let counts = Self.counts(log.between(jan1, yearEnd), plans: plans)
        let shown = picked ?? yearEnd
        let legend = "A dot for each active day: a strength workout, \(Format.whole(Double(plans.activeSteps)))+ steps or over \(plans.heartRate) bpm. Bigger for harder: the effort you rated, more steps, a higher heart rate."

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(counts.active)")
                    .font(.system(size: 56, weight: .ultraLight))
                    .tracking(-2)
                    .foregroundStyle(Theme.ink)
                Text(counts.active == 1 ? "active day" : "active days")
                    .font(.system(size: 17, weight: .light))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.top, 10)
            .accessibilityElement(children: .combine)

            Text("\(counts.strength) strength · \(counts.steps) with \(stepsShort(plans)) steps · \(counts.heart) over \(plans.heartRate) bpm")
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.top, 6)

            if year == today.year {
                ActivityWeekLink(log: log, plans: plans, today: today, action: onWeek)
            }

            VStack(spacing: 0) {
                ForEach(1...12, id: \.self) { month in
                    ActivityMonthRow(year: year, month: month, log: log, plans: plans, last: yearEnd, selected: shown)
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

            Text(legend)
                .font(.system(size: 11, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)

            Spacer(minLength: 12)
            ActivityDayDetail(day: shown, entry: log.on(shown), plans: plans, today: today)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: year) { _, _ in picked = nil }
    }

    /// Active days, strength workouts, and days with the active-day steps or over the heart rate.
    static func counts(_ days: ArraySlice<ActivityDay>, plans: ActivityPlans) -> (active: Int, strength: Int, steps: Int, heart: Int) {
        var active = 0, strength = 0, steps = 0, heart = 0
        for d in days {
            let r = ActivityDots.reasons(d, plans: plans)
            if r.strength || r.steps || r.heartRate { active += 1 }
            strength += d.strength.count
            if r.steps { steps += 1 }
            if r.heartRate { heart += 1 }
        }
        return (active, strength, steps, heart)
    }

    private func pick(at point: CGPoint, size: CGSize, last: Day) {
        let month = min(12, max(1, Int(point.y / (size.height / 12)) + 1))
        let pitch = (size.width - ActivityMonthRow.labelWidth - ActivityMonthRow.countWidth) / 31
        let first = Day(year: year, month: month, day: 1)
        let length = SleepPeriods.monthEnd(first).day
        let d = min(length, max(1, Int((point.x - ActivityMonthRow.labelWidth) / pitch) + 1))
        let day = Day(year: year, month: month, day: d)
        guard day <= last, day != picked else { return }
        picked = day
    }
}

/// "This week  2 of 3 strength · 41,200 steps · 3 of 8 over 150 ›": green where a plan is met.
private struct ActivityWeekLink: View {
    let log: ActivityLog
    let plans: ActivityPlans
    let today: Day
    let action: () -> Void

    var body: some View {
        let monday = today.weekStart
        let strength = log.total(.strength, plans: plans, from: monday, through: today)
        let steps = log.total(.steps, plans: plans, from: monday, through: today)
        let times = log.total(.maxHeartRate, plans: plans, from: monday, through: today)
        Button(action: action) {
            HStack(spacing: 0) {
                Text("This week  ").foregroundStyle(Theme.muted)
                part("\(Format.whole(strength)) of \(plans.strengthPerWeek) strength", met: strength >= Double(plans.strengthPerWeek))
                Text(" · ").foregroundStyle(Theme.muted)
                part("\(Format.whole(steps)) steps", met: steps >= Double(plans.stepsPerWeek))
                Text(" · ").foregroundStyle(Theme.muted)
                part("\(Format.whole(times)) of \(plans.timesPerWeek) over \(plans.heartRate)", met: times >= Double(plans.timesPerWeek))
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .light)).foregroundStyle(Theme.muted)
            }
            .font(.system(size: 12, weight: .light))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Show the trend against your plans")
    }

    private func part(_ text: String, met: Bool) -> some View {
        Text(text)
            .fontWeight(met ? .medium : .light)
            .foregroundStyle(met ? Theme.moveText : Theme.muted)
    }
}

/// One month: a green dot per active day, bigger for a harder day, and the month's active days.
private struct ActivityMonthRow: View {
    let year: Int
    let month: Int
    let log: ActivityLog
    let plans: ActivityPlans
    let last: Day
    let selected: Day?

    static let height: CGFloat = 26
    static let minHeight: CGFloat = 20
    static let labelWidth: CGFloat = 28
    static let countWidth: CGFloat = 30
    private static let bleed: CGFloat = 10

    /// A day's dot: its area grows with how hard the day was.
    static func radius(_ level: Double, biggest: CGFloat) -> CGFloat {
        let smallest: CGFloat = 1.8
        return (smallest * smallest + CGFloat(level) * (biggest * biggest - smallest * smallest)).squareRoot()
    }

    var body: some View {
        let first = Day(year: year, month: month, day: 1)
        let end = min(SleepPeriods.monthEnd(first), last)
        let levels: [(day: Int, level: Double)] = log.between(first, end).compactMap { (d: ActivityDay) -> (day: Int, level: Double)? in
            guard let level = ActivityDots.level(d, plans: plans) else { return nil }
            return (day: d.day.day, level: level)
        }
        let inMonth = selected.map { $0.year == year && $0.month == month } ?? false
        let selectedLevel: Double? = inMonth ? selected.flatMap { log.on($0) }.flatMap { ActivityDots.level($0, plans: plans) } : nil

        return HStack(spacing: 0) {
            Text(activityMonths[month - 1])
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
                    var dots = Path()
                    for item in levels { dots.addPath(circle(item.day, Self.radius(item.level, biggest: biggest))) }
                    ctx.fill(dots, with: .color(Theme.move))
                    if inMonth, let selected {
                        let r = selectedLevel.map { Self.radius($0, biggest: biggest) + 1.6 } ?? 3.5
                        ctx.stroke(circle(selected.day, r), with: .color(Theme.ink), lineWidth: 1.5)
                    }
                }
                .frame(width: geo.size.width + 2 * bleed, height: geo.size.height)
                .offset(x: -bleed)
            }
            .frame(minHeight: Self.minHeight, maxHeight: Self.height)
            Text(levels.isEmpty ? "" : "\(levels.count)")
                .font(.system(size: 11, weight: .light))
                .foregroundStyle(Theme.muted)
                .frame(width: Self.countWidth, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(activityMonthNames[month - 1]): \(levels.count) active day\(levels.count == 1 ? "" : "s")")
    }
}

/// The picked day: what made it active, its strength workout, steps and top heart rate.
private struct ActivityDayDetail: View {
    let day: Day
    let entry: ActivityDay?
    let plans: ActivityPlans
    let today: Day

    var body: some View {
        let d = entry ?? ActivityDay(day: day)
        let r = ActivityDots.reasons(d, plans: plans)
        let what: [String] = [r.strength ? "Strength" : "", r.steps ? "\(stepsShort(plans)) steps" : "",
                              r.heartRate ? heartWhat(d) : ""].filter { !$0.isEmpty }

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                cell("Strength", d.strength.isEmpty ? "—" : "\(Format.whole(d.strengthMinutes)) min", strengthSub(d),
                     r.strength ? Theme.moveText : Theme.ink)
                cell("Top heart rate", d.maxHeartRate.map { "\(Format.whole($0)) bpm" } ?? "—", heartSub(d),
                     r.heartRate ? Theme.moveText : Theme.ink)
            }
            Hairline().padding(.top, 10).padding(.bottom, 10)
            // The steps, big in the bottom-left corner, with what made the day active after the date.
            DayReadout(title: "\(day.weekdayName), \(day.shortTitle)\(day == today ? " · today" : "")",
                       value: d.steps > 0 ? Format.whole(d.steps) : "—",
                       unit: d.steps >= Double(plans.activeSteps) || d.steps <= 0 ? "steps" : "steps · \(stepsSub(d))",
                       color: r.steps ? Theme.moveText : Theme.ink,
                       tag: what.isEmpty ? (day == today ? "Nothing yet" : "Rest day") : what.joined(separator: " · "),
                       tagColor: what.isEmpty ? Theme.muted : Theme.moveText)
        }
    }

    private func strengthSub(_ d: ActivityDay) -> String {
        if d.strength.isEmpty { return "no workout" }
        let effort = d.effort.map { "effort \(Format.whole($0)) of 10" }
        if d.strength.count > 1 { return "\(d.strength.count) sessions" + (d.effort.map { " · effort \(Format.whole($0))" } ?? "") }
        return effort ?? "no effort rated"
    }

    private func stepsSub(_ d: ActivityDay) -> String {
        let active = Double(plans.activeSteps)
        if d.steps >= active { return "\(Format.whole(active)) or more" }
        if d.steps <= 0 { return "no steps" }
        return "\(Format.whole(active - d.steps)) short"
    }

    /// "Over 150", or "Rowing sprint" on a day only a counted sprint made active.
    private func heartWhat(_ d: ActivityDay) -> String {
        let over = d.timesOver > 0 || (d.maxHeartRate ?? 0) > Double(plans.heartRate)
        return over || d.countedSprints(plans) == 0 ? "Over \(plans.heartRate)" : "Rowing sprint"
    }

    private func heartSub(_ d: ActivityDay) -> String {
        let rows = d.countedSprints(plans)
        if rows > 0 {
            if d.timesOver == 0 { return "\(rows) rowing sprint\(rows == 1 ? "" : "s")" }
            return "\(d.times(plans)) times, \(rows) rowing"
        }
        if d.timesOver > 0 { return "\(d.timesOver) time\(d.timesOver == 1 ? "" : "s") over \(plans.heartRate)" }
        guard let top = d.maxHeartRate else { return "no readings" }
        return top > Double(plans.heartRate) ? "over \(plans.heartRate)" : "not over \(plans.heartRate)"
    }

    private func cell(_ title: String, _ value: String, _ sub: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted).lineLimit(1)
            Text(value).font(.system(size: 24, weight: .ultraLight)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(sub).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
                .lineLimit(1).minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Trend

/// A slot drawn on the Trend charts: the days it adds up (from the period's start, on Week and
/// Month), and where it sits from the left.
private struct ActivitySlot {
    let index: Int
    let from: Day
    let through: Day
}

/// One bar: where it sits, how tall, and whether it met the plan.
private struct ActivityBar {
    let index: Int
    let value: Double
    let on: Bool
}

/// The period buttons, then a chart per plan: on Week and Month the running total a day at a time
/// against the pace to the period's number; on Year a bar a finished week, and on All time a bar a
/// finished month (a week's worth on average), against the weekly number.
private struct ActivityTrendPage: View {
    let log: ActivityLog
    let plans: ActivityPlans
    let today: Day
    let range: ActivityRange
    let pick: (ActivityRange) -> Void
    let onPlans: () -> Void

    @State private var picked: Int?
    @Environment(\.readOnly) private var readOnly

    /// What a period shows: its slots across, the ones drawn, year lines, axis labels and title.
    private struct Layout {
        let slots: Int
        let drawn: [ActivitySlot]
        let separators: [Int]
        let axis: [(text: String, center: Double)]
        let title: String
        let unit: String
    }

    /// This year, or last year until this year's first week is over.
    static func shownYear(today: Day) -> Int {
        SleepPeriods.finishedWeeks(in: today.year, today: today).isEmpty ? today.year - 1 : today.year
    }

    /// What the page covers: "Dec 7–13", "December", "2026" or "2024–2026".
    static func periodText(_ range: ActivityRange, log: ActivityLog, today: Day) -> String {
        switch range {
        case .week:
            let days = ActivityPace.days(.week, today: today)
            let a = days[0], b = days[days.count - 1]
            return a.month == b.month ? "\(a.shortTitle)–\(b.day)" : "\(a.shortTitle) – \(b.shortTitle)"
        case .month:
            return activityMonthNames[today.month - 1]
        case .year:
            return String(shownYear(today: today))
        case .all:
            let first = min(log.first?.year ?? today.year, today.year)
            return first == today.year ? String(first) : "\(String(first))–\(String(today.year))"
        }
    }

    var body: some View {
        let lay = layout()
        let slot: ActivitySlot? = picked.flatMap { $0 < lay.drawn.count ? lay.drawn[$0] : nil }

        VStack(alignment: .leading, spacing: 0) {
            PeriodChips(items: ActivityRange.allCases, selected: range,
                        title: { (r: ActivityRange) -> String in r.rawValue },
                        pick: { (r: ActivityRange) in
                            picked = nil
                            pick(r)
                        })
            if lay.drawn.isEmpty {
                activityNote(range == .all ? "All time fills in once your first full month is over."
                             : "This fills in once your first full week is over.", size: 15)
                    .padding(.top, 12)
            } else {
                titleRow(slot.map { title(for: $0) } ?? lay.title, picked: slot != nil)
                key(unit: lay.unit)
                VStack(spacing: 14) {
                    ForEach(ActivityMetric.allCases, id: \.self) { m in
                        block(m, lay: lay, slot: slot)
                    }
                }
                .padding(.top, 12)
                .overlay {
                    GeometryReader { geo in
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                                let width = geo.size.width - ActivityBars.labelWidth
                                guard !lay.drawn.isEmpty, width > 0 else { return }
                                let i = Int(drag.location.x / (width / CGFloat(max(1, lay.slots))))
                                let j = min(lay.drawn.count - 1, max(0, lay.drawn.lastIndex(where: { (s: ActivitySlot) -> Bool in s.index <= i }) ?? 0))
                                if j != picked { picked = j }
                            })
                    }
                }
                .sensoryFeedback(.selection, trigger: picked)
                ActivityAxis(labels: lay.axis)
                    .padding(.top, 4)
                activityNote(footnote, size: 11)
                    .padding(.top, 10)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var footnote: String {
        let over = "Each time your heart rate goes over \(plans.heartRate) counts once, however long it stays there."
        let rows = plans.countingSprints(today: today)
            ? " Rowing sprints of 2 minutes or less count too, through \(plans.rowingUntil.shortTitle)." : ""
        let each = over + rows
        guard let since = plans.since else { return each }
        return "\(each) Counted from \(since.weekdayName), \(since.shortTitle), when you started."
    }

    private func layout() -> Layout {
        switch range {
        case .week, .month:
            let days = ActivityPace.days(range, today: today)
            var drawn: [ActivitySlot] = []
            var axis: [(text: String, center: Double)] = []
            for (i, d) in days.enumerated() {
                if d <= today { drawn.append(ActivitySlot(index: i, from: days[0], through: d)) }
                let center = (Double(i) + 0.5) / Double(days.count)
                if range == .week {
                    axis.append((text: d.initial, center: center))
                } else if [1, 8, 15, 22, 29].contains(d.day) {
                    axis.append((text: String(d.day), center: center))
                }
            }
            return Layout(slots: days.count, drawn: drawn, separators: [], axis: axis,
                          title: range == .week ? "This week so far" : "\(activityMonthNames[today.month - 1]) so far",
                          unit: "day")
        case .year:
            let year = Self.shownYear(today: today)
            let first = SleepPeriods.firstWeek(of: year)
            let slots = SleepPeriods.weekSlots(in: year)
            var drawn: [ActivitySlot] = []
            for (i, w) in SleepPeriods.finishedWeeks(in: year, today: today).enumerated() {
                drawn.append(ActivitySlot(index: i, from: w, through: w.adding(days: 6)))
            }
            let axis = (1...12).map { (mo: Int) -> (text: String, center: Double) in
                (text: activityMonthLetters[mo - 1],
                 center: (Double(first.days(to: Day(year: year, month: mo, day: 15))) / 7 + 0.5) / Double(slots))
            }
            return Layout(slots: slots, drawn: drawn, separators: [], axis: axis, title: "Each week", unit: "week")
        case .all:
            let months = SleepPeriods.finishedMonths(from: log.first ?? today, today: today)
            var drawn: [ActivitySlot] = []
            for (i, m) in months.enumerated() {
                drawn.append(ActivitySlot(index: i, from: m, through: SleepPeriods.monthEnd(m)))
            }
            let years = Array(Set(months.map(\.year))).sorted()
            let separators = months.indices.filter { $0 > 0 && months[$0].month == 1 }
            let axis = years.map { (y: Int) -> (text: String, center: Double) in
                let firstIndex = months.firstIndex { $0.year == y } ?? 0
                let count = months.filter { $0.year == y }.count
                return (text: count >= 3 ? String(y) : "",
                        center: (Double(firstIndex) + Double(count) / 2) / Double(max(1, months.count)))
            }
            return Layout(slots: max(1, months.count), drawn: drawn, separators: separators, axis: axis,
                          title: "Each month", unit: "month")
        }
    }

    private func title(for s: ActivitySlot) -> String {
        switch range {
        case .week, .month: return "\(s.through.weekdayName), \(s.through.shortTitle)"
        case .year: return "Week of \(s.from.shortTitle)"
        case .all: return "\(activityMonthNames[s.from.month - 1]) \(String(s.from.year))"
        }
    }

    private func titleRow(_ title: String, picked isPicked: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.system(size: 17)).foregroundStyle(Theme.ink).lineLimit(1)
            if isPicked {
                Button("Show all") { picked = nil }
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.moveText)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
            }
            Spacer(minLength: 4)
            if !readOnly {
            Button(action: onPlans) {
                HStack(spacing: 4) {
                    Text("Plans")
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .light))
                }
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Theme.muted)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Plans")
            .accessibilityHint("Change your activity plans")
            }
        }
    }

    private func key(unit: String) -> some View {
        let running = range.isRunning
        return HStack(spacing: 14) {
            HStack(spacing: 6) {
                Rectangle().fill(Theme.move).frame(width: 8, height: 8)
                Text(running ? "on pace" : "\(unit) on plan")
            }
            HStack(spacing: 6) {
                Rectangle().fill(Theme.dot).frame(width: 8, height: 8)
                Text(running ? "behind" : "not")
            }
            HStack(spacing: 6) {
                ActivityDash().stroke(Theme.ink, style: Theme.planStroke).frame(width: 14, height: 2)
                Text(running ? "pace" : "plan")
            }
        }
        .font(.system(size: 12, weight: .light))
        .foregroundStyle(Theme.muted)
        .accessibilityElement(children: .combine)
    }

    /// Whether a slot is held to the plan: max heart rate isn't before it started.
    private func counts(_ m: ActivityMetric, _ s: ActivitySlot) -> Bool {
        guard let start = m.start(plans) else { return true }
        return range == .year ? s.from >= start.weekStart : s.through >= start
    }

    /// A slot's bar: the running total, the week's total, or the month's weekly rate. Before max
    /// heart rate started counting, what there was anyway (drawn grey).
    private func value(_ m: ActivityMetric, _ s: ActivitySlot, counts: Bool) -> Double {
        var open = plans
        if !counts { open.since = nil }
        switch range {
        case .week, .month, .year:
            return log.total(m, plans: open, from: s.from, through: s.through)
        case .all:
            return log.weeklyRate(m, plans: open, from: s.from, through: s.through) ?? 0
        }
    }

    private func block(_ m: ActivityMetric, lay: Layout, slot: ActivitySlot?) -> ActivityPlanBlock {
        let running = range.isRunning
        let full = running ? ActivityPace.periodTarget(m, plans: plans, days: lay.slots) : m.target(plans)
        func target(_ index: Int) -> Double {
            running ? ActivityPace.pace(m, plans: plans, days: lay.slots, through: index) : m.target(plans)
        }
        var bars: [ActivityBar] = []
        var counted = 0, met = 0
        var sum = 0.0
        for s in lay.drawn {
            let c = counts(m, s)
            let v = value(m, s, counts: c)
            let ok = c && v >= target(s.index) - 1e-9
            bars.append(ActivityBar(index: s.index, value: v, on: ok))
            if c {
                counted += 1
                sum += v
                if ok { met += 1 }
            }
        }
        let top = max(full, bars.map(\.value).max() ?? 0) * 1.12

        var lead = "avg", shown = "—", share = "", tail = "", good = false, valueGood = false
        if let slot {
            let c = counts(m, slot)
            if running {
                let own = log.on(slot.through).map { (d: ActivityDay) -> Double in m.value(d, plans: plans) } ?? 0
                let so = log.total(m, plans: plans, from: slot.from, through: slot.through)
                let pace = target(slot.index)
                lead = "that day"
                shown = m.total(own)
                if !c {
                    tail = "before you started"
                } else {
                    good = so >= pace - 1e-9
                    share = good ? "On pace" : "\(m.total(pace - so)) behind"
                    tail = " by \(slot.through.weekdayName)"
                }
            } else {
                let v = bars.first(where: { (b: ActivityBar) -> Bool in b.index == slot.index })?.value ?? 0
                lead = range == .year ? "that week" : "a week"
                shown = range == .year ? m.total(v) : m.average(v)
                if !c {
                    tail = "before you started"
                } else {
                    good = v >= m.target(plans) - 1e-9
                    let short = m.target(plans) - v
                    share = good ? "On plan" : "\(range == .year ? m.total(short) : m.average(short)) short"
                }
            }
        } else if running {
            let k = lay.drawn.last?.index ?? 0
            let so = log.total(m, plans: plans, from: lay.drawn.first?.from ?? today, through: today)
            let done = so >= full - 1e-9
            lead = "so far"
            shown = "\(m.total(so)) of \(m.tag(full))"
            good = done || so >= target(k) - 1e-9
            share = done ? "Done" : good ? "On pace" : "\(m.total(target(k) - so)) behind"
            valueGood = done
        } else if counted > 0 {
            let average = sum / Double(counted)
            shown = m.average(average)
            share = "\(met) of \(counted)"
            tail = " \(lay.unit)s on plan"
            good = average >= m.target(plans) - 1e-9
            valueGood = good
        } else {
            tail = "nothing counted yet"
        }

        let stairs: [Double]? = running && m.isCount ? (0..<lay.slots).map { (i: Int) -> Double in target(i) } : nil
        let what = running ? "the running total this \(range == .week ? "week" : "month")"
            : range == .year ? "each week this year" : "each month, a week on average"
        let label = "\(m.name), \(what), against a plan of \(m.planText(plans)). \(lead) \(shown). \(share)\(tail)."
        return ActivityPlanBlock(name: m.name, planText: m.planText(plans), valueLead: lead, value: shown,
                                 shareLead: share, shareTail: tail, good: good, valueGood: valueGood,
                                 slots: lay.slots, bars: bars, full: full, stairs: stairs, diagonal: running,
                                 top: top, selected: slot == nil ? nil : picked, separators: lay.separators,
                                 tag: m.tag(full), label: label)
    }
}

private struct ActivityDash: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

/// One plan's block: its name and plan, what's shown against it, and its bars.
private struct ActivityPlanBlock: View {
    let name: String
    let planText: String
    let valueLead: String
    let value: String
    let shareLead: String
    let shareTail: String
    let good: Bool
    let valueGood: Bool
    let slots: Int
    let bars: [ActivityBar]
    let full: Double
    let stairs: [Double]?
    let diagonal: Bool
    let top: Double
    let selected: Int?
    let separators: [Int]
    let tag: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    SectionLabel(name)
                    Text("Plan: \(planText)")
                        .font(.system(size: 12, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(valueLead).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
                        Text(value).font(.system(size: 15, weight: .light))
                            .foregroundStyle(valueGood ? Theme.moveText : Theme.ink)
                    }
                    HStack(spacing: 0) {
                        Text(shareLead)
                            .font(.system(size: 12, weight: good ? .medium : .light))
                            .foregroundStyle(good ? Theme.moveText : Theme.ink)
                        Text(shareTail).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
                    }
                }
                .lineLimit(1)
                .fixedSize()
            }
            .accessibilityElement(children: .combine)
            ActivityBars(slots: slots, bars: bars, full: full, stairs: stairs, diagonal: diagonal, top: top,
                         selected: selected, separators: separators, tag: tag)
                .frame(minHeight: 36, maxHeight: 84)
                .accessibilityElement()
                .accessibilityLabel(label)
        }
    }
}

/// Bars for one plan, green where they met it, with the plan's dashed line and its number at the
/// right: flat for the weekly number, or rising to the period's number on Week and Month (in
/// steps for sessions and times, which come whole).
private struct ActivityBars: View {
    let slots: Int
    let bars: [ActivityBar]
    let full: Double
    let stairs: [Double]?
    let diagonal: Bool
    let top: Double
    let selected: Int?
    let separators: [Int]
    let tag: String

    static let labelWidth: CGFloat = 36

    var body: some View {
        Canvas { ctx, size in
            let plotWidth = size.width - Self.labelWidth
            let base = size.height - 1
            let reach = base - 2
            let slot = plotWidth / CGFloat(max(1, slots))
            let barWidth = max(1, slot * 0.62)
            func y(_ v: Double) -> CGFloat {
                base - CGFloat(top > 0 ? min(1, max(0, v / top)) : 0) * reach
            }
            func line(_ a: CGPoint, _ b: CGPoint) -> Path {
                var p = Path()
                p.move(to: a)
                p.addLine(to: b)
                return p
            }
            if let selected {
                ctx.fill(Path(CGRect(x: CGFloat(selected) * slot, y: 0, width: slot, height: size.height)),
                         with: .color(Theme.line.opacity(0.8)))
            }
            for i in separators {
                ctx.stroke(line(CGPoint(x: CGFloat(i) * slot, y: 0), CGPoint(x: CGFloat(i) * slot, y: size.height)),
                           with: .color(Theme.line), lineWidth: 1)
            }
            var on = Path(), off = Path()
            for b in bars {
                let end = y(b.value)
                let rect = CGRect(x: CGFloat(b.index) * slot + (slot - barWidth) / 2, y: min(end, base - 1),
                                  width: barWidth, height: max(1, base - end))
                if b.on { on.addRect(rect) } else { off.addRect(rect) }
            }
            ctx.fill(off, with: .color(Theme.dot))
            ctx.fill(on, with: .color(Theme.move))
            var plan = Path()
            if let stairs {
                for (i, v) in stairs.enumerated() {
                    let py = y(v)
                    if i == 0 {
                        plan.move(to: CGPoint(x: 0, y: py))
                    } else {
                        plan.addLine(to: CGPoint(x: CGFloat(i) * slot, y: py))
                    }
                    plan.addLine(to: CGPoint(x: CGFloat(i + 1) * slot, y: py))
                }
            } else if diagonal {
                plan.move(to: CGPoint(x: 0, y: base))
                plan.addLine(to: CGPoint(x: plotWidth, y: y(full)))
            } else {
                plan.move(to: CGPoint(x: 0, y: y(full)))
                plan.addLine(to: CGPoint(x: plotWidth, y: y(full)))
            }
            ctx.stroke(plan, with: .color(Theme.ink), style: Theme.planStroke)
            ctx.stroke(line(CGPoint(x: 0, y: base + 0.5), CGPoint(x: plotWidth, y: base + 0.5)),
                       with: .color(Theme.line), lineWidth: 1)
            ctx.draw(Text(tag).font(.system(size: 11)).foregroundStyle(Theme.ink),
                     at: CGPoint(x: plotWidth + 6, y: y(full)), anchor: .leading)
        }
    }
}

/// Labels under the last chart, centred at `center` (a share of the plot's width).
private struct ActivityAxis: View {
    let labels: [(text: String, center: Double)]

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width - ActivityBars.labelWidth
            ForEach(Array(labels.enumerated()), id: \.offset) { _, item in
                Text(item.text)
                    .font(.system(size: 10, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .fixedSize()
                    .position(x: CGFloat(item.center) * width, y: 7)
            }
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

// MARK: - Plans

/// The three weekly numbers, the heart rate that counts, and what makes a day active, each with
/// how the last few weeks went.
struct ActivityPlansView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var plans: ActivityPlans
    /// This year's Oura activity scores, to set beside the active days; nil until they come.
    @State private var ouraScores: [Day: Int]?
    @State private var ouraAsked = false
    let log: ActivityLog
    let today: Day
    let onSave: (ActivityPlans) -> Void

    init(start: ActivityPlans, log: ActivityLog, today: Day, onSave: @escaping (ActivityPlans) -> Void) {
        _plans = State(initialValue: start)
        self.log = log
        self.today = today
        self.onSave = onSave
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    Text("Activity plans").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.ink)
                    HStack {
                        Button("Cancel") { dismiss() }
                            .font(.system(size: 17, weight: .light))
                            .foregroundStyle(Theme.muted)
                            .frame(minHeight: 44)
                        Spacer()
                        Button("Save") { onSave(plans); dismiss() }
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Theme.moveText)
                            .frame(minHeight: 44)
                    }
                }

                activityNote("A number for each week. On Trend, a week’s bar turns green when it gets there.", size: 13)
                    .padding(.top, 10)

                strengthRow
                Hairline()
                stepsRow
                Hairline()
                heartRow
                Hairline()
                activeRow
                Hairline()

                activityNote("From Apple Health: workouts, steps and heart rate, which your Apple Watch writes. JoshDeets only reads them, keeps a copy on this iPhone and never sends it to iCloud.\(OuraLink.shared.isConnected ? " The Oura activity score comes straight from Oura and isn’t kept." : "")", size: 12)
                    .padding(.top, 12)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 12)
        }
        .background(Theme.paper.ignoresSafeArea())
        .presentationDetents([.large])
        .sensoryFeedback(.selection, trigger: plans)
        .task {
            let oura = OuraLink.shared
            if oura.isConnected {
                ouraScores = await oura.activityScores(from: Day(year: today.year, month: 1, day: 1), through: today)
            }
            ouraAsked = true
        }
    }

    /// The last 12 finished weeks the plan counts, newest first.
    private func weeks(_ m: ActivityMetric) -> [Day] {
        (1...12).map { today.weekStart.adding(days: -7 * $0) }.filter { (w: Day) -> Bool in
            m.start(plans).map { w >= $0.weekStart } ?? true
        }
    }

    /// The average week and how many weeks met the plan, over `weeks`.
    private func history(_ m: ActivityMetric) -> (average: Double, met: Int, count: Int)? {
        let list = weeks(m)
        guard !list.isEmpty else { return nil }
        let totals = list.map { log.total(m, plans: plans, from: $0, through: $0.adding(days: 6)) }
        let met = totals.filter { $0 >= m.target(plans) - 1e-9 }.count
        return (totals.reduce(0, +) / Double(totals.count), met, totals.count)
    }

    private var strengthRow: some View {
        let h = history(.strength)
        return VStack(alignment: .leading, spacing: 0) {
            head("Strength training", source: "Workouts")
            stepper(String(plans.strengthPerWeek), plans.strengthPerWeek == 1 ? "session a week" : "sessions a week",
                    size: 30, minus: "Strength training: fewer sessions", plus: "Strength training: more sessions",
                    down: { plans.stepStrength(up: false) }, up: { plans.stepStrength(up: true) })
            if let h {
                historyLine("Last 12 weeks: \(ActivityMetric.strength.average(h.average)) a week · ",
                            "\(h.met) of \(h.count) on plan", good: h.average >= Double(plans.strengthPerWeek) - 1e-9)
            }
            noteLine("Traditional and functional strength workouts. The effort you rate after each one on your Apple Watch sizes its dot on Days.")
        }
        .padding(.top, 12)
    }

    private var stepsRow: some View {
        let h = history(.steps)
        return VStack(alignment: .leading, spacing: 0) {
            head("Steps", source: "Steps")
            stepper(Format.whole(Double(plans.stepsPerWeek)), "a week, on average", size: 30,
                    minus: "Steps: fewer a week", plus: "Steps: more a week",
                    down: { plans.stepSteps(up: false) }, up: { plans.stepSteps(up: true) })
            if let h {
                historyLine("Last 12 weeks: ", "\(Format.whole(h.average)) a week on average",
                            good: h.average >= Double(plans.stepsPerWeek) - 1e-9)
            }
            noteLine("\(Format.whole(Double(plans.stepsPerWeek) / 7)) a day. A short week is fine as long as the average holds.")
        }
        .padding(.top, 12)
    }

    private var heartRow: some View {
        let h = history(.maxHeartRate)
        let since = plans.since
        return VStack(alignment: .leading, spacing: 0) {
            head("Max heart rate", source: "Heart rate")
            stepper(String(plans.timesPerWeek), plans.timesPerWeek == 1 ? "time a week" : "times a week", size: 30,
                    minus: "Max heart rate: fewer times", plus: "Max heart rate: more times",
                    down: { plans.stepTimes(up: false) }, up: { plans.stepTimes(up: true) })
            HStack {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("over").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                    Text(String(plans.heartRate)).font(.system(size: 22, weight: .ultraLight)).foregroundStyle(Theme.ink)
                    Text("bpm").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 4)
                stepButton("−", "Max heart rate: lower the number") { plans.stepHeartRate(up: false) }
                stepButton("+", "Max heart rate: raise the number") { plans.stepHeartRate(up: true) }
            }
            .padding(.top, 2)
            if let h, let since {
                historyLine("Since \(since.shortTitle): \(ActivityMetric.maxHeartRate.average(h.average)) a week · ",
                            "\(h.met) of \(h.count) on plan", good: h.average >= Double(plans.timesPerWeek) - 1e-9)
            } else if let since {
                historyLine("Counted from \(since.weekdayName), \(since.shortTitle)", "", good: false)
            }
            noteLine("Each time your heart rate goes over \(plans.heartRate) counts once, however long it stays there.")
            rowingToggle
        }
        .padding(.top, 12)
    }

    /// Short rowing sprints stand in for a heart rate monitor for a while: on for 30 days from today.
    private var rowingToggle: some View {
        let on = plans.countingSprints(today: today)
        let counting = Binding<Bool>(get: { on }, set: { (v: Bool) in
            plans.rowingUntil = v ? today.adding(days: 30) : ActivityPlans.rowingOff
        })
        let note = on
            ? "Rowing workouts of 2 minutes or less count as times over \(plans.heartRate) through \(plans.rowingUntil.weekdayName), \(plans.rowingUntil.shortTitle), until a heart rate monitor can tell. A sprint with a reading over \(plans.heartRate) counts once."
            : "Turn on to count rowing workouts of 2 minutes or less as times over \(plans.heartRate) for the next 30 days."
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Count rowing sprints").font(.system(size: 15, weight: .light)).foregroundStyle(Theme.ink)
                Spacer(minLength: 4)
                Toggle("Count rowing sprints", isOn: counting).labelsHidden().tint(Theme.move)
            }
            .frame(minHeight: 44)
            noteLine(note)
        }
    }

    private var activeRow: some View {
        let from = today.adding(days: -90), through = today.adding(days: -1)
        let active = log.between(from, through).filter { ActivityDots.isActive($0, plans: plans) }.count
        return VStack(alignment: .leading, spacing: 0) {
            head("An active day", source: "Days")
            noteLine("A dot on Days for a strength workout, going over \(plans.heartRate) bpm, or")
                .padding(.top, 4)
            stepper(Format.whole(Double(plans.activeSteps)), "steps or more", size: 22,
                    minus: "Active day: fewer steps", plus: "Active day: more steps",
                    down: { plans.stepActiveSteps(up: false) }, up: { plans.stepActiveSteps(up: true) })
            historyLine("Last 90 days: ", "\(active) of 90 active", good: false)
            ouraLines
        }
        .padding(.top, 12)
    }

    /// The Oura activity score that marks about as many days this year as the active days do.
    @ViewBuilder private var ouraLines: some View {
        let oura = OuraLink.shared
        let jan1 = Day(year: today.year, month: 1, day: 1)
        let match = ouraScores.flatMap { (s: [Day: Int]) -> OuraActivityMatch? in
            OuraActivityMatch.find(scores: s, log: log, plans: plans, from: jan1, through: today)
        }
        if let match {
            historyLine("Oura activity score: ", "\(match.score) or more on \(match.days) days this year", good: false)
            noteLine("About as many as your \(match.active) active days, and \(match.both) of them are the same days. Oura’s score also counts the week before, so a rest day after a busy week can still score high.")
        } else if oura.isConnected {
            historyLine("Oura activity score: ", ouraAsked ? "Oura didn’t send any this year" : "reading…", good: false)
        } else if oura.isAvailable {
            noteLine("Connect Oura in Sleep to see which Oura activity score gives as many days.")
        }
    }

    private func head(_ name: String, source: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            SectionLabel(name)
            Spacer()
            Text(source).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
        }
    }

    private func stepper(_ value: String, _ unit: String, size: CGFloat, minus: String, plus: String,
                         down: @escaping () -> Void, up: @escaping () -> Void) -> some View {
        HStack {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value).font(.system(size: size, weight: .ultraLight)).foregroundStyle(Theme.ink)
                Text(unit).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            stepButton("−", minus, down)
            stepButton("+", plus, up)
        }
        .padding(.top, 2)
    }

    private func historyLine(_ lead: String, _ value: String, good: Bool) -> some View {
        HStack(spacing: 0) {
            Text(lead)
            Text(value)
                .fontWeight(good ? .medium : .light)
                .foregroundStyle(good ? Theme.moveText : Theme.ink)
        }
        .font(.system(size: 12, weight: .light))
        .foregroundStyle(Theme.muted)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(minHeight: 30, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func noteLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .light))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 10)
    }

    private func stepButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(.system(size: 20, weight: .ultraLight))
                .foregroundStyle(Theme.ink)
                .frame(width: 40, height: 40)
                .overlay(Circle().stroke(Theme.line, lineWidth: 1))
                .frame(width: 46, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
