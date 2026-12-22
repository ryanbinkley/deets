import SwiftUI
import AuthenticationServices
import DeetsCore

/// The pages inside Sleep.
enum SleepPage: String, CaseIterable {
    case nights = "Nights", trend = "Trend"
}

/// The periods on Sleep's Trend page, picked with the same buttons as Weight's.
enum SleepRange: String, CaseIterable {
    case week = "Week", month = "Month", year = "Year", all = "All time"
}

/// Sleep against four plans: a year of nights by sleep score, and the trend over the last week or
/// month (a bar a night), this year (a bar a week) or all time (a bar a month). Numbers come from Apple Health and, when connected, the Oura
/// account. Last night's details stay in the Oura app: Deets is for progress over time.
struct SleepView: View {
    @EnvironmentObject private var health: SleepHealth
    @Environment(\.readOnly) private var readOnly
    @ObservedObject private var oura = OuraLink.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("sleepPlans.v2") private var plansJSON = ""

    @AppStorage("sleepTrendRange") private var rangeRaw = SleepRange.year.rawValue
    @State private var page: SleepPage = .nights
    @State private var year = AppClock.today.year
    @State private var editingPlans = false

    private var range: SleepRange { SleepRange(rawValue: rangeRaw) ?? .year }

    private var savedPlans: SleepPlans? {
        guard !plansJSON.isEmpty, let data = plansJSON.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(SleepPlans.self, from: data)
    }

    var body: some View {
        let today = AppClock.today
        // A partner's copy already has their Oura numbers merged in.
        let all = SleepNights(health: health.nights, oura: health.isPartnerCopy ? [] : oura.nights)
        // Until they're set, plans start where the last 90 nights are.
        let plans = savedPlans ?? SleepPlans.suggested(nights: all, today: today)

        VStack(spacing: 0) {
            header(all, today: today)
                .foregroundStyle(Theme.ink)
                .frame(height: 44)
                .padding(.horizontal, 24)

            switch health.access {
            case .unavailable:
                Text("Apple Health isn’t available on this device.")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 24).padding(.top, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer()
            case .notAsked:
                if health.checked {
                    ConnectSleep { Task { await health.connect() } }.padding(.horizontal, 24)
                }
                Spacer()
            case .asked:
                TabView(selection: $page) {
                    SleepNightsPage(all: all, plan: plans[.score], year: year, today: today, loaded: health.loaded,
                                    waitingForOura: !health.isPartnerCopy && oura.isConnected && !oura.fetchedOnce, onPlans: { editingPlans = true })
                        .tag(SleepPage.nights)
                    SleepTrendPage(all: all, plans: plans, today: today, loaded: health.loaded, range: range,
                                   pick: { (r: SleepRange) in rangeRaw = r.rawValue }, onPlans: { editingPlans = true })
                        .tag(SleepPage.trend)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
        }
        // Both sources at once; a load from the last few minutes (or the one started at launch) is used.
        .task { if !readOnly { await SleepData.refresh() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && !readOnly { Task { await SleepData.refresh() } }
        }
        .sheet(isPresented: $editingPlans) {
            SleepPlansView(start: plans, today: today, onSave: save)
        }
    }

    @ViewBuilder
    private func header(_ all: SleepNights, today: Day) -> some View {
        HStack(spacing: 0) {
            if health.access == .asked {
                HStack(spacing: 14) {
                    ForEach(SleepPage.allCases, id: \.self) { item in
                        Button { withAnimation(.easeOut(duration: 0.3)) { page = item } } label: {
                            Text(item.rawValue)
                                .font(.system(size: 17, weight: page == item ? .semibold : .regular))
                                .foregroundStyle(page == item ? Theme.ink : Theme.muted)
                                .lineLimit(1)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.rawValue)
                        .accessibilityAddTraits(page == item ? .isSelected : [])
                    }
                }
                .minimumScaleFactor(0.85)
                Spacer(minLength: 6)
                if page == .nights {
                    YearPicker(year: $year, first: min(all.first?.year ?? today.year, today.year), last: today.year,
                               chevronWidth: 32)
                } else {
                    Text(periodText(all, today: today))
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(Theme.muted)
                }
            } else {
                Text("Sleep").font(.system(size: 17, weight: .semibold))
                Spacer()
            }
        }
    }

    /// What the Trend page covers: "Dec 9–15", "Nov 16 – Dec 15", "2026" or "2023–2026".
    private func periodText(_ all: SleepNights, today: Day) -> String {
        let last = today.adding(days: -1)
        switch range {
        case .week, .month:
            let first = last.adding(days: range == .week ? -6 : -29)
            if first.month == last.month { return "\(first.shortTitle)–\(last.day)" }
            return "\(first.shortTitle) – \(last.shortTitle)"
        case .year:
            return String(SleepWeeksPage.shownYear(today: today))
        case .all:
            let first = min(all.first?.year ?? today.year, today.year)
            return first == today.year ? String(first) : "\(String(first))–\(String(today.year))"
        }
    }

    private func save(_ plans: SleepPlans) {
        if let data = try? JSONEncoder().encode(plans), let text = String(data: data, encoding: .utf8) {
            plansJSON = text
        }
    }
}

/// Before Deets has asked for Health: what Sleep reads, and the button that asks.
private struct ConnectSleep: View {
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Your sleep, from Apple Health")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 20)
            Text("Oura, Apple Watch and most sleep apps save each night to Apple Health. JoshDeets reads them to follow your sleep plans over weeks, months and years.")
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            Text("JoshDeets only reads them. They stay in Apple Health on your iPhone and aren’t copied to iCloud.")
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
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

private func muted(_ text: String, size: CGFloat) -> some View {
    Text(text)
        .font(.system(size: size, weight: .light))
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
}

private let monthNames = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
private let monthLetters = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
private let fullMonthNames = ["January", "February", "March", "April", "May", "June", "July", "August",
                              "September", "October", "November", "December"]

/// While sleep is still being read: a quiet line and a spinner, rather than an empty page.
private struct Getting: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.muted)
        }
        .padding(.top, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// No sleep in Apple Health at all.
private struct NoSleepYet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("No sleep in Apple Health yet")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.ink)
                .padding(.top, 12)
            muted("With an Oura ring, turn on Apple Health in the Oura app (Settings › Apple Health). Apple Watch and most sleep apps save there too. If your sleep is in Health but not here, check Settings › Privacy & Security › Health › JoshDeets.", size: 15)
                .padding(.top, 10)
        }
    }
}

// MARK: - Nights

/// A year of nights, a dot each, sized by sleep score and blue at the plan's score or higher, with
/// the weeks whose average made it this year and each month's average.
private struct SleepNightsPage: View {
    let all: SleepNights
    let plan: SleepPlan
    let year: Int
    let today: Day
    let loaded: Bool
    /// Oura is connected and its first nights haven't come yet.
    let waitingForOura: Bool
    let onPlans: () -> Void
    @Environment(\.readOnly) private var readOnly

    @State private var picked: Day?

    var body: some View {
        let jan1 = Day(year: year, month: 1, day: 1)
        let last = min(today.adding(days: -1), Day(year: year, month: 12, day: 31))
        let weeks = all.weeks(plan, mondays: SleepPeriods.finishedWeeks(in: year, today: today))
        let target = Format.whole(plan.target)
        // This week so far, Monday night on; nothing yet on a Monday.
        let thisWeek = year == today.year ? all.stretch(plan, from: today.weekStart, through: last) : nil
        // The picked night, or the last one; shown big at the bottom.
        let shown: Day? = picked.flatMap { (d: Day) -> Day? in d.year == year && d <= last ? d : nil }
            ?? (last >= jan1 ? last : nil)

        VStack(alignment: .leading, spacing: 0) {
            if all.isEmpty && !loaded {
                Getting(text: "Getting your sleep…")
            } else if all.isEmpty && !waitingForOura {
                NoSleepYet()
            } else if !all.hasOura {
                if waitingForOura { Getting(text: "Getting your sleep scores from Oura…") } else { NeedsOura() }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(weeks.counted > 0 ? String(weeks.met) : "—")
                        .font(.system(size: 56, weight: .ultraLight))
                        .tracking(-2)
                        .foregroundStyle(Theme.ink)
                    Text(weeks.counted > 0 ? "of \(weeks.counted) weeks averaged \(target)+" : "weeks averaged \(target)+")
                        .font(.system(size: 17, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.top, 10)
                .accessibilityElement(children: .combine)

                Button(action: onPlans) {
                    HStack(spacing: 6) {
                        HStack(spacing: 0) {
                            Text("Plan: a weekly average of \(target)+")
                            if let avg = thisWeek?.average {
                                Text(" · this week ")
                                Text(Format.whole(avg))
                                    .fontWeight(plan.meets(avg) ? .medium : .light)
                                    .foregroundStyle(plan.meets(avg) ? Theme.sleep : Theme.ink)
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        Spacer(minLength: 4)
                        if !readOnly { Image(systemName: "chevron.right").font(.system(size: 11, weight: .light)) }
                    }
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // A partner reads the plan but can't change it; not dimmed, just not a button.
                .allowsHitTesting(!readOnly)
                .accessibilityIdentifier("SleepPlanLink")
                .accessibilityLabel("Plan: a weekly average of \(target) or higher\(thisWeek?.average.map { ", this week \(Format.whole($0))" } ?? "")")
                .accessibilityHint(readOnly ? "" : "Change your sleep plans")

                VStack(spacing: 0) {
                    ForEach(1...12, id: \.self) { month in
                        ScoreMonthRow(year: year, month: month, all: all, plan: plan, last: last, selected: shown)
                    }
                }
                .overlay {
                    GeometryReader { geo in
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                                pick(at: drag.location, size: geo.size, last: last)
                            })
                    }
                }
                .sensoryFeedback(.selection, trigger: picked)
                .padding(.top, 8)
                .layoutPriority(1)

                Text("Grey is below \(target).")
                    .font(.system(size: 11, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 6)

                Spacer(minLength: 14)
                if let shown {
                    NightPeriods(all: all, plan: plan, night: shown, last: last)
                }
            }
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: year) { _, _ in picked = nil }
    }

    private func pick(at point: CGPoint, size: CGSize, last: Day) {
        let month = min(12, max(1, Int(point.y / (size.height / 12)) + 1))
        let pitch = (size.width - ScoreMonthRow.labelWidth - ScoreMonthRow.totalWidth) / 31
        let first = Day(year: year, month: month, day: 1)
        let length = first.days(to: SleepPeriods.nextMonth(first))
        let d = min(length, max(1, Int((point.x - ScoreMonthRow.labelWidth) / pitch) + 1))
        let day = Day(year: year, month: month, day: d)
        guard day <= last, day != picked else { return }
        picked = day
    }
}

/// Without the Oura account there's no sleep score: say so, and offer to connect.
private struct NeedsOura: View {
    @ObservedObject private var oura = OuraLink.shared
    @Environment(\.webAuthenticationSession) private var webAuth
    @Environment(\.readOnly) private var readOnly

    var body: some View {
        if readOnly {
            VStack(alignment: .leading, spacing: 0) {
                Text("Sleep score comes from Oura")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Theme.ink)
                    .padding(.top, 12)
                muted("Their Oura account isn’t connected, so there are no scores here. Trend still follows lowest heart rate, deep + REM and efficiency.", size: 15)
            }
        } else {
            owner
        }
    }

    private var owner: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Sleep score comes from Oura")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            muted("Oura keeps the score to itself: it isn’t in Apple Health. Connect your Oura account to see your nights by score. This Year and All Time already follow lowest heart rate, deep + REM and efficiency from Apple Health.", size: 15)
                .padding(.top, 10)
            if oura.isAvailable && !oura.isConnected {
                Button { Task { await oura.connect(using: webAuth) } } label: {
                    Text(oura.busy ? "Connecting…" : "Connect Oura")
                        .font(.system(size: 17))
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .foregroundStyle(Theme.paper)
                        .background(Capsule().fill(Theme.ink))
                }
                .buttonStyle(.plain)
                .disabled(oura.busy)
                .padding(.top, 24)
            } else if oura.isConnected {
                muted("Getting your nights from Oura…", size: 13).padding(.top, 16)
            }
            if let problem = oura.problem {
                Text(problem)
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(Theme.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
    }
}

/// One month of nights: a dot a night, blue at the plan's score or higher, and the month's average.
private struct ScoreMonthRow: View {
    let year: Int
    let month: Int
    let all: SleepNights
    let plan: SleepPlan
    let last: Day
    let selected: Day?

    static let height: CGFloat = 26
    static let minHeight: CGFloat = 20
    static let labelWidth: CGFloat = 28
    static let totalWidth: CGFloat = 38
    private static let bleed: CGFloat = 10

    var body: some View {
        let first = Day(year: year, month: month, day: 1)
        let length = first.days(to: SleepPeriods.nextMonth(first))
        var scores: [Int: Double] = [:]
        for d in 1...length {
            let day = Day(year: year, month: month, day: d)
            if day > last { break }
            if let v = all.value(.score, on: day) { scores[d] = v }
        }
        let average: Double? = scores.isEmpty ? nil : scores.values.reduce(0, +) / Double(scores.count)
        let onPlan = average.map { plan.meets($0) } == true

        return HStack(spacing: 0) {
            Text(monthNames[month - 1])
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
                    func radius(_ score: Double) -> CGFloat {
                        0.45 + CGFloat(SleepScoreDots.size(score, plan: plan.target)) * (biggest - 0.45)
                    }
                    var kept = Path(), missed = Path()
                    for (d, v) in scores {
                        if plan.meets(v) { kept.addPath(circle(d, radius(v))) } else { missed.addPath(circle(d, radius(v))) }
                    }
                    ctx.fill(missed, with: .color(Theme.dot))
                    ctx.fill(kept, with: .color(Theme.sleep))
                    if let selected, selected.year == year, selected.month == month {
                        let r = scores[selected.day].map { radius($0) + 1.6 } ?? 3.5
                        ctx.stroke(circle(selected.day, r), with: .color(Theme.ink), lineWidth: 1.5)
                    }
                }
                .frame(width: geo.size.width + 2 * bleed, height: geo.size.height)
                .offset(x: -bleed)
            }
            .frame(minHeight: Self.minHeight, maxHeight: Self.height)
            Text(average.map { Format.whole($0) } ?? "—")
                .font(.system(size: 11, weight: onPlan ? .medium : .light))
                .foregroundStyle(onPlan ? Theme.sleep : Theme.muted)
                .frame(width: Self.totalWidth, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(scores.isEmpty ? "\(fullMonthNames[month - 1]): no sleep scores"
                            : "\(fullMonthNames[month - 1]): average score \(Format.whole(average ?? 0)) over \(scores.count) nights")
    }
}

/// The averages of the picked night's week, month and year against the plan (and how many weeks
/// were on plan), then the night's score, big in the bottom-left corner.
private struct NightPeriods: View {
    let all: SleepNights
    let plan: SleepPlan
    let night: Day
    let last: Day

    var body: some View {
        let monthStart = Day(year: night.year, month: night.month, day: 1)
        let today = last.adding(days: 1)
        let week = all.stretch(plan, from: night.weekStart, through: min(last, night.weekStart.adding(days: 6)))
        let month = all.stretch(plan, from: monthStart, through: min(last, SleepPeriods.monthEnd(monthStart)))
        let monthWeeks = all.weeks(plan, mondays: SleepPeriods.finishedWeeks(startingFrom: monthStart,
                                                                            through: SleepPeriods.monthEnd(monthStart), today: today))
        let year = all.stretch(plan, from: Day(year: night.year, month: 1, day: 1), through: last)
        let yearWeeks = all.weeks(plan, mondays: SleepPeriods.finishedWeeks(in: night.year, today: today))
        let score = all.value(.score, on: night)
        let asleep = all[night].map { (n: SleepNight) -> String in
            let m = Int(n.asleep.rounded())
            return "\(m / 60) h \(m % 60) m asleep"
        }
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                cell("Its week", week, week.counted == 0 ? "no nights" : "\(week.counted) night\(week.counted == 1 ? "" : "s")")
                cell(fullMonthNames[night.month - 1], month, weeksText(monthWeeks, nights: month.counted))
                cell(String(night.year), year, weeksText(yearWeeks, nights: year.counted))
            }
            Hairline().padding(.top, 10).padding(.bottom, 10)
            DayReadout(title: "\(night.weekdayName), \(night.shortTitle) night",
                       value: score.map { Format.whole($0) } ?? "—",
                       unit: score == nil ? (asleep ?? "no score") : (asleep.map { "score · \($0)" } ?? "score"),
                       color: score.map { plan.meets($0) } == true ? Theme.sleep : Theme.ink)
        }
    }

    /// "3 of 4 weeks on plan", or the nights until a week is over.
    private func weeksText(_ w: SleepWeeks, nights: Int) -> String {
        if w.counted > 0 { return "\(w.met) of \(w.counted) weeks on plan" }
        return nights == 0 ? "no nights" : "\(nights) night\(nights == 1 ? "" : "s")"
    }

    /// The average, blue when it reaches the plan's number.
    private func cell(_ title: String, _ s: SleepStretch, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
            Text(s.average.map { plan.metric.format($0) } ?? "—")
                .font(.system(size: 24, weight: .ultraLight))
                .foregroundStyle(s.isOnPlan == true ? Theme.sleep : Theme.ink)
            Text(sub)
                .font(.system(size: 12, weight: .light))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Charts shared by This Year and All Time

/// "Weekly averages" (or the picked week), "Show all" to go back, and the way to the plans.
private struct PeriodHeader: View {
    let title: String
    let picked: Bool
    let clear: () -> Void
    let onPlans: () -> Void
    @Environment(\.readOnly) private var readOnly

    var body: some View {
        HStack(spacing: 4) {
            Text(title).font(.system(size: 17)).foregroundStyle(Theme.ink).lineLimit(1)
            if picked {
                Button("Show all", action: clear)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sleep)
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
                .accessibilityHint("Change your sleep plans")
            }
        }
    }
}

private struct ChartKey: View {
    /// What a blue bar is: "week on plan", "night at plan".
    let on: String

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Rectangle().fill(Theme.sleep).frame(width: 8, height: 8)
                Text(on)
            }
            HStack(spacing: 6) {
                Rectangle().fill(Theme.dot).frame(width: 8, height: 8)
                Text("not")
            }
            HStack(spacing: 6) {
                PlanDash().stroke(Theme.ink, style: Theme.planStroke).frame(width: 14, height: 2)
                Text("plan")
            }
        }
        .font(.system(size: 12, weight: .light))
        .foregroundStyle(Theme.muted)
        .accessibilityElement(children: .combine)
    }
}

private struct PlanDash: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

/// One plan's block: its name and plan, the average and weeks on plan for what's shown, and a bar
/// per night, week or month.
private struct PlanBlock: View {
    let plan: SleepPlan
    let slots: Int
    let bars: [SleepStretch]
    let selected: Int?
    let value: String
    let shareLead: String
    let shareTail: String
    let onPlan: Bool
    var separators: [Int] = []
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    SectionLabel(plan.metric.name)
                    Text("Plan: \(plan.text)")
                        .font(.system(size: 12, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("avg").font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
                        Text(value).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.ink)
                    }
                    HStack(spacing: 0) {
                        Text(shareLead)
                            .font(.system(size: 12, weight: onPlan ? .medium : .light))
                            .foregroundStyle(onPlan ? Theme.sleep : Theme.ink)
                        Text(shareTail).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
                    }
                }
                .lineLimit(1)
                .fixedSize()
            }
            .accessibilityElement(children: .combine)
            PlanBars(plan: plan, slots: slots, bars: bars, selected: selected, separators: separators)
                .frame(minHeight: 36, maxHeight: 84)
                .accessibilityElement()
                .accessibilityLabel(label)
        }
    }
}

/// Bars for one plan, the plan's dashed line and its number at the right. A bar is blue when its
/// average (or its night) reaches the plan's number. Where lower is better (heart rate), the bars hang from a line at
/// the top, so a shorter bar is better and bars that end above the dashed line are on plan, the
/// same as the other charts.
private struct PlanBars: View {
    let plan: SleepPlan
    let slots: Int
    let bars: [SleepStretch]
    let selected: Int?
    let separators: [Int]

    static let labelWidth: CGFloat = 36

    var body: some View {
        let scale = SleepBarScale(metric: plan.metric, values: bars.compactMap(\.average), plan: plan.target)
        Canvas { ctx, size in
            let plotWidth = size.width - Self.labelWidth
            let hangs = !plan.metric.higherIsBetter
            let base: CGFloat = hangs ? 1 : size.height - 1   // where the bars start
            let far: CGFloat = hangs ? size.height - 2 : 2    // where the biggest value reaches
            let slot = plotWidth / CGFloat(max(1, slots))
            let barWidth = max(1, slot * 0.62)
            func y(_ v: Double) -> CGFloat { base + CGFloat(scale.fraction(v)) * (far - base) }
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
            for (i, b) in bars.enumerated() {
                guard let average = b.average else { continue }
                let end = y(average)
                let rect = CGRect(x: CGFloat(i) * slot + (slot - barWidth) / 2, y: min(base, end),
                                  width: barWidth, height: max(1, abs(end - base)))
                if b.isOnPlan == true { on.addRect(rect) } else { off.addRect(rect) }
            }
            ctx.fill(off, with: .color(Theme.dot))
            ctx.fill(on, with: .color(Theme.sleep))
            let py = y(plan.target)
            ctx.stroke(line(CGPoint(x: 0, y: py), CGPoint(x: plotWidth, y: py)), with: .color(Theme.ink), style: Theme.planStroke)
            let baseLine: CGFloat = hangs ? base - 0.5 : base + 0.5
            ctx.stroke(line(CGPoint(x: 0, y: baseLine), CGPoint(x: plotWidth, y: baseLine)), with: .color(Theme.line), lineWidth: 1)
            ctx.draw(Text(plan.metric.lineLabel(plan.target)).font(.system(size: 11)).foregroundStyle(Theme.ink),
                     at: CGPoint(x: plotWidth + 6, y: py), anchor: .leading)
        }
    }
}

/// Labels under the last chart, centred at `centers` (a share of the plot's width).
private struct AxisLabels: View {
    let labels: [(text: String, center: Double)]

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width - PlanBars.labelWidth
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

/// Every night's date under a month of bars ("11/23"), standing up so 30 fit; Mondays darker,
/// where the week lines start.
private struct DayAxis: View {
    let days: [Day]

    static let length: CGFloat = 28

    var body: some View {
        GeometryReader { geo in
            let slot = (geo.size.width - PlanBars.labelWidth) / CGFloat(max(1, days.count))
            ForEach(Array(days.enumerated()), id: \.offset) { item in
                Text("\(item.element.month)/\(item.element.day)")
                    .font(.system(size: 9, weight: .light))
                    .foregroundStyle(item.element.weekday == 2 ? Theme.ink : Theme.muted)
                    .fixedSize()
                    // Ends line up under the bars once turned.
                    .frame(width: Self.length, alignment: .trailing)
                    .rotationEffect(.degrees(-90))
                    .position(x: (CGFloat(item.offset) + 0.5) * slot, y: Self.length / 2)
            }
        }
        .frame(height: Self.length)
        .accessibilityHidden(true)
    }
}

/// Drag across the charts to pick a bar; `count` bars can be picked, from the left.
private struct ScrubArea: ViewModifier {
    let slots: Int
    let count: Int
    @Binding var picked: Int?

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { geo in
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                            let width = geo.size.width - PlanBars.labelWidth
                            guard count > 0, width > 0 else { return }
                            let i = min(count - 1, max(0, Int(drag.location.x / (width / CGFloat(max(1, slots))))))
                            if i != picked { picked = i }
                        })
                }
            }
            .sensoryFeedback(.selection, trigger: picked)
    }
}

// MARK: - Trend

/// The period buttons, then the charts for the picked period.
private struct SleepTrendPage: View {
    let all: SleepNights
    let plans: SleepPlans
    let today: Day
    let loaded: Bool
    let range: SleepRange
    let pick: (SleepRange) -> Void
    let onPlans: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PeriodChips(items: SleepRange.allCases, selected: range,
                        title: { (r: SleepRange) -> String in r.rawValue }, pick: pick)
                .padding(.horizontal, 24)
            switch range {
            case .week:
                SleepNightlyPage(all: all, plans: plans, today: today, count: 7, onPlans: onPlans)
            case .month:
                SleepNightlyPage(all: all, plans: plans, today: today, count: 30, onPlans: onPlans)
            case .year:
                SleepWeeksPage(all: all, plans: plans, today: today, onPlans: onPlans)
            case .all:
                SleepMonthsPage(all: all, plans: plans, today: today, loaded: loaded, onPlans: onPlans)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The last 7 or 30 nights, a bar a night, one chart per plan.
private struct SleepNightlyPage: View {
    let all: SleepNights
    let plans: SleepPlans
    let today: Day
    let count: Int
    let onPlans: () -> Void

    @State private var picked: Int?

    var body: some View {
        let last = today.adding(days: -1)
        let nights: [Day] = (0..<count).map { (i: Int) -> Day in last.adding(days: i - count + 1) }
        let night: Day? = picked.flatMap { $0 < nights.count ? nights[$0] : nil }

        VStack(alignment: .leading, spacing: 0) {
            PeriodHeader(title: night.map { "\($0.weekdayName), \($0.shortTitle) night" } ?? "Last \(count) nights",
                         picked: night != nil, clear: { picked = nil }, onPlans: onPlans)
            ChartKey(on: "night at plan")
            VStack(spacing: 14) {
                ForEach(SleepMetric.allCases, id: \.self) { m in
                    block(m, nights: nights, night: night)
                }
            }
            .padding(.top, 12)
            .modifier(ScrubArea(slots: count, count: count, picked: $picked))
            if count <= 7 {
                AxisLabels(labels: axis(nights))
                    .padding(.top, 4)
            } else {
                // A month: every night's date, standing up so 30 fit.
                DayAxis(days: nights)
                    .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// A week: each night's initial.
    private func axis(_ nights: [Day]) -> [(text: String, center: Double)] {
        nights.enumerated().map { (i: Int, d: Day) -> (text: String, center: Double) in
            (text: d.initial, center: (Double(i) + 0.5) / Double(nights.count))
        }
    }

    /// One plan's nightly bars, with the period's average and how it did, or the picked night's. A
    /// month also counts its finished weeks on plan, and lines mark where weeks start.
    private func block(_ m: SleepMetric, nights: [Day], night: Day?) -> PlanBlock {
        let plan = plans[m]
        let bars: [SleepStretch] = nights.map { all.stretch(plan, from: $0, through: $0) }
        let whole = all.stretch(plan, from: nights[0], through: nights[nights.count - 1])
        let mondays = SleepPeriods.finishedWeeks(startingFrom: nights[0], through: nights[nights.count - 1], today: today)
        let weeks = all.weeks(plan, mondays: mondays)
        let separators = nights.count > 7 ? nights.indices.filter { $0 > 0 && nights[$0].weekday == 2 } : []
        let shown = night.map { all.stretch(plan, from: $0, through: $0) } ?? whole
        let lead: String
        let tail: String
        if shown.counted == 0 {
            lead = ""
            tail = night == nil ? "no nights" : "no number"
        } else if night == nil && nights.count > 7 && weeks.counted > 0 {
            lead = "\(weeks.met) of \(weeks.counted)"
            tail = " weeks on plan"
        } else if shown.isOnPlan == true {
            lead = night == nil ? "On plan" : "At plan"
            tail = ""
        } else {
            lead = ""
            tail = night == nil ? "Not on plan" : (m.higherIsBetter ? "Below plan" : "Above plan")
        }
        let soFar = whole.average.map { "Averaging \(m.format($0)), \(whole.isOnPlan == true ? "on plan" : "not on plan")." } ?? "No nights yet."
        let label = "\(m.name), the last \(nights.count) nights against a plan of \(plan.text). \(soFar)"
        return PlanBlock(plan: plan, slots: nights.count, bars: bars, selected: night == nil ? nil : picked,
                         value: shown.average.map { m.format($0) } ?? "—", shareLead: lead, shareTail: tail,
                         onPlan: shown.isOnPlan == true, separators: separators, label: label)
    }
}

// MARK: - This Year

/// Each finished week of this year, one chart per plan. The week in progress isn't drawn: this is
/// for the long run.
private struct SleepWeeksPage: View {
    let all: SleepNights
    let plans: SleepPlans
    let today: Day
    let onPlans: () -> Void

    @State private var picked: Int?

    /// This year, or last year until this year's first week is over.
    static func shownYear(today: Day) -> Int {
        SleepPeriods.finishedWeeks(in: today.year, today: today).isEmpty ? today.year - 1 : today.year
    }

    var body: some View {
        let year = Self.shownYear(today: today)
        let first = SleepPeriods.firstWeek(of: year)
        let slots = SleepPeriods.weekSlots(in: year)
        let weeks = SleepPeriods.finishedWeeks(in: year, today: today)
        let lastNight = min(Day(year: year, month: 12, day: 31), (weeks.last ?? first).adding(days: 6))
        let week: Day? = picked.flatMap { $0 < weeks.count ? weeks[$0] : nil }

        VStack(alignment: .leading, spacing: 0) {
            PeriodHeader(title: week.map { "Week of \($0.shortTitle)" } ?? "Weekly averages", picked: week != nil,
                         clear: { picked = nil }, onPlans: onPlans)
            ChartKey(on: "week on plan")
            VStack(spacing: 14) {
                ForEach(SleepMetric.allCases, id: \.self) { m in
                    block(m, year: year, weeks: weeks, slots: slots, week: week, lastNight: lastNight)
                }
            }
            .padding(.top, 12)
            .modifier(ScrubArea(slots: slots, count: weeks.count, picked: $picked))
            AxisLabels(labels: (1...12).map { mo -> (text: String, center: Double) in
                (monthLetters[mo - 1], (Double(first.days(to: Day(year: year, month: mo, day: 15))) / 7 + 0.5) / Double(slots))
            })
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// One plan's weekly bars, with the year's average and weeks on plan, or the picked week's.
    private func block(_ m: SleepMetric, year: Int, weeks: [Day], slots: Int, week: Day?, lastNight: Day) -> PlanBlock {
        let plan = plans[m]
        let bars: [SleepStretch] = weeks.map { all.stretch(plan, from: $0, through: $0.adding(days: 6)) }
        let whole = all.stretch(plan, from: Day(year: year, month: 1, day: 1), through: lastNight)
        let onPlan = all.weeks(plan, mondays: weeks)
        let shown = week.map { all.stretch(plan, from: $0, through: $0.adding(days: 6)) } ?? whole
        let lead: String
        let tail: String
        if shown.counted == 0 {
            lead = ""
            tail = "no nights"
        } else if week == nil {
            lead = "\(onPlan.met) of \(onPlan.counted)"
            tail = " weeks on plan"
        } else if shown.isOnPlan == true {
            lead = "On plan"
            tail = ""
        } else {
            lead = ""
            tail = "Not on plan"
        }
        let soFar = onPlan.counted == 0 ? "No weeks yet." : "On plan \(onPlan.met) of \(onPlan.counted) weeks."
        let label = "\(m.name), weekly averages in \(String(year)) against a plan of \(plan.text). \(soFar)"
        return PlanBlock(plan: plan, slots: slots, bars: bars, selected: week == nil ? nil : picked,
                         value: shown.average.map { m.format($0) } ?? "—", shareLead: lead, shareTail: tail,
                         onPlan: week != nil && shown.isOnPlan == true, label: label)
    }
}

// MARK: - All Time

/// Each finished month since the first night, one chart per plan, and how each year did.
private struct SleepMonthsPage: View {
    let all: SleepNights
    let plans: SleepPlans
    let today: Day
    let loaded: Bool
    let onPlans: () -> Void

    @State private var picked: Int?

    var body: some View {
        let months = SleepPeriods.finishedMonths(from: all.first ?? today, today: today)
        VStack(alignment: .leading, spacing: 0) {
            if months.isEmpty {
                if all.isEmpty {
                    if loaded { NoSleepYet() } else { Getting(text: "Getting your sleep…") }
                } else {
                    muted("All time fills in once your first full month of sleep is over.", size: 15).padding(.top, 12)
                }
            } else {
                chart(months)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.top, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private func chart(_ months: [Day]) -> some View {
        let slots = months.count
        let lastNight = SleepPeriods.monthEnd(months[months.count - 1])
        let years = Array(Set(months.map(\.year))).sorted()
        let separators = months.indices.filter { $0 > 0 && months[$0].month == 1 }
        let month: Day? = picked.flatMap { $0 < months.count ? months[$0] : nil }

        PeriodHeader(title: month.map { "\(fullMonthNames[$0.month - 1]) \(String($0.year))" } ?? "Monthly averages",
                     picked: month != nil, clear: { picked = nil }, onPlans: onPlans)
        ChartKey(on: "month avg on plan")
        VStack(spacing: 14) {
            ForEach(SleepMetric.allCases, id: \.self) { m in
                metricBlock(m, months: months, years: years, separators: separators, lastNight: lastNight, month: month)
            }
        }
        .padding(.top, 12)
        .modifier(ScrubArea(slots: slots, count: months.count, picked: $picked))
        AxisLabels(labels: years.map { y -> (text: String, center: Double) in
            let firstIndex = months.firstIndex { $0.year == y } ?? 0
            let count = months.filter { $0.year == y }.count
            return (count >= 3 ? String(y) : "", (Double(firstIndex) + Double(count) / 2) / Double(slots))
        })
        .padding(.top, 4)
    }

    /// One plan's monthly bars with its change over the years (or the picked month), and each year's share.
    private func metricBlock(_ m: SleepMetric, months: [Day], years: [Int], separators: [Int], lastNight: Day,
                             month: Day?) -> some View {
        let plan = plans[m]
        let bars: [SleepStretch] = months.map { all.stretch(plan, from: $0, through: SleepPeriods.monthEnd($0)) }
        let byYear: [(year: Int, stretch: SleepStretch, weeks: SleepWeeks)] = years.map { y in
            let end = min(lastNight, Day(year: y, month: 12, day: 31))
            return (year: y, stretch: all.stretch(plan, from: Day(year: y, month: 1, day: 1), through: end),
                    weeks: all.weeks(plan, mondays: SleepPeriods.finishedWeeks(in: y, today: today)))
        }
        let shown = month.map { (first: Day) -> (stretch: SleepStretch, weeks: SleepWeeks) in
            let end = SleepPeriods.monthEnd(first)
            return (stretch: all.stretch(plan, from: first, through: end),
                    weeks: all.weeks(plan, mondays: SleepPeriods.finishedWeeks(startingFrom: first, through: end, today: today)))
        }
        let sum = Self.summary(m, picked: shown, byYear: byYear)
        return VStack(alignment: .leading, spacing: 4) {
            block(plan, slots: months.count, bars: bars, separators: separators, value: sum.value,
                  lead: sum.lead, tail: sum.tail, onPlan: sum.onPlan, byYear: byYear)
            YearShares(byYear: byYear)
        }
    }

    /// The picked month's average and weeks on plan, or with none picked the change in yearly
    /// average from the first year to the last: "57 bpm → 54 bpm" over "2023 → 2026".
    private static func summary(_ m: SleepMetric, picked: (stretch: SleepStretch, weeks: SleepWeeks)?,
                                byYear: [(year: Int, stretch: SleepStretch, weeks: SleepWeeks)]) -> (value: String, lead: String, tail: String, onPlan: Bool) {
        if let p = picked {
            let value = p.stretch.average.map { m.format($0) } ?? "—"
            if p.stretch.counted == 0 { return (value, "", "no nights", false) }
            if p.weeks.counted == 0 { return (value, p.stretch.isOnPlan == true ? "On plan" : "", p.stretch.isOnPlan == true ? "" : "Not on plan", p.stretch.isOnPlan == true) }
            return (value, "\(p.weeks.met) of \(p.weeks.counted)", " weeks on plan", p.stretch.isOnPlan == true)
        }
        let known = byYear.filter { $0.stretch.average != nil }
        guard let a = known.first, let b = known.last, let from = a.stretch.average, let to = b.stretch.average else {
            return ("—", "", "no nights", false)
        }
        if a.year == b.year { return (m.format(from), "", String(a.year), false) }
        return ("\(m.format(from)) → \(m.format(to))", "", "\(String(a.year)) → \(String(b.year))", false)
    }

    private func block(_ plan: SleepPlan, slots: Int, bars: [SleepStretch], separators: [Int], value: String,
                       lead: String, tail: String, onPlan: Bool,
                       byYear: [(year: Int, stretch: SleepStretch, weeks: SleepWeeks)]) -> some View {
        let shares = byYear.map { "\(String($0.year)) \($0.weeks.percent.map { "\($0)%" } ?? "no weeks")" }
        return PlanBlock(plan: plan, slots: slots, bars: bars, selected: picked, value: value, shareLead: lead,
                         shareTail: tail, onPlan: onPlan, separators: separators,
                         label: "\(plan.metric.name), monthly averages against a plan of \(plan.text). Weeks on plan by year: \(shares.joined(separator: ", ")).")
    }
}

/// "Weeks on plan  ’23 52%  ’24 61% …": the share of each year's weeks that averaged on plan. The
/// last four years.
private struct YearShares: View {
    let byYear: [(year: Int, stretch: SleepStretch, weeks: SleepWeeks)]

    var body: some View {
        HStack(spacing: 10) {
            Text("Weeks on plan")
            ForEach(byYear.suffix(4), id: \.year) { item in
                HStack(spacing: 3) {
                    Text("’\(String(format: "%02d", item.year % 100))")
                    Text(item.weeks.percent.map { "\($0)%" } ?? "—").foregroundStyle(Theme.ink)
                }
            }
        }
        .font(.system(size: 12, weight: .light))
        .foregroundStyle(Theme.muted)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityHidden(true)
    }
}

// MARK: - Plans

/// Each plan's number for the weekly average, with how the last 12 weeks did and a suggestion.
struct SleepPlansView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuth
    @ObservedObject private var health = SleepHealth.shared
    @ObservedObject private var oura = OuraLink.shared
    @State private var plans: SleepPlans
    let today: Day
    let onSave: (SleepPlans) -> Void

    init(start: SleepPlans, today: Day, onSave: @escaping (SleepPlans) -> Void) {
        _plans = State(initialValue: start)
        self.today = today
        self.onSave = onSave
    }

    var body: some View {
        let all = SleepNights(health: health.nights, oura: oura.nights)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    Text("Sleep plans").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.ink)
                    HStack {
                        Button("Cancel") { dismiss() }
                            .font(.system(size: 17, weight: .light))
                            .foregroundStyle(Theme.muted)
                            .frame(minHeight: 44)
                        Spacer()
                        Button("Save") { onSave(plans); dismiss() }
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Theme.sleep)
                            .frame(minHeight: 44)
                    }
                }

                muted("A number for each week’s average to reach, Monday night to Sunday night.", size: 13).padding(.top, 10)

                ForEach(SleepMetric.allCases, id: \.self) { m in
                    row(m, all: all)
                    Hairline()
                }

                muted("Suggestions are the weekly average you reached in 9 of your last 12 weeks, so a plan starts where you are. Numbers come from your Oura account when it’s connected, and Apple Health otherwise; they stay on this iPhone.", size: 12)
                    .padding(.top, 12)

                if oura.isAvailable && !oura.isConnected {
                    HStack(spacing: 12) {
                        muted("Sleep score isn’t in Apple Health. Connect your Oura account to add it.", size: 13)
                        Spacer(minLength: 0)
                        Button { Task { await oura.connect(using: webAuth) } } label: {
                            Text(oura.busy ? "Connecting…" : "Connect Oura")
                                .font(.system(size: 14))
                                .padding(.horizontal, 14)
                                .frame(minHeight: 36)
                                .foregroundStyle(Theme.paper)
                                .background(Capsule().fill(Theme.ink))
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .disabled(oura.busy)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line, lineWidth: 1))
                    .padding(.top, 16)
                }
                if let problem = oura.problem {
                    Text(problem)
                        .font(.system(size: 12, weight: .light))
                        .foregroundStyle(Theme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }
                if Testing.isTestingBuild, let problem = health.heartRateProblem {
                    Text(problem)
                        .font(.system(size: 11, weight: .light))
                        .foregroundStyle(Theme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 12)
        }
        .background(Theme.paper.ignoresSafeArea())
        .presentationDetents([.large])
    }

    @ViewBuilder private func row(_ m: SleepMetric, all: SleepNights) -> some View {
        let plan = plans[m]
        let back = SleepPlans.lastWeeks(plan, nights: all, today: today)
        let suggestion = SleepPlans.suggestedTarget(m, nights: all, today: today)

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel(m.name)
                Spacer()
                Text(m.needsOura || all.hasOura ? "Oura" : "Apple Health")
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(Theme.muted)
            }
            HStack {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(number(m, plan.target)).font(.system(size: 30, weight: .ultraLight)).foregroundStyle(Theme.ink)
                    Text(direction(m)).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 4)
                stepButton("−", "\(m.name): lower the number") { plans[m].stepTarget(up: false) }
                stepButton("+", "\(m.name): raise the number") { plans[m].stepTarget(up: true) }
            }
            .padding(.top, 2)
            HStack(spacing: 4) {
                if back.counted > 0 {
                    HStack(spacing: 0) {
                        Text("Last 12 weeks: ")
                        Text("\(back.met) of \(back.counted)").fontWeight(.medium).foregroundStyle(Theme.ink)
                        Text(" on plan")
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    Text(m.needsOura && !all.hasOura ? "Comes from your Oura account" : "No nights in the last 12 weeks")
                }
                Spacer(minLength: 4)
                if let suggestion {
                    if suggestion == plan.target {
                        Text("Matches your history")
                    } else {
                        Button { plans[m].target = suggestion } label: {
                            HStack(spacing: 0) {
                                Text("Suggest \(m.format(suggestion)) · ").foregroundStyle(Theme.muted)
                                Text("Use").fontWeight(.medium).foregroundStyle(Theme.sleep)
                            }
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(m.name): use the suggestion, \(m.format(suggestion))")
                    }
                }
            }
            .font(.system(size: 12, weight: .light))
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(minHeight: 36)
        }
        .padding(.top, 12)
        .padding(.bottom, 4)
        .sensoryFeedback(.selection, trigger: plan)
    }

    /// "75", "54", "2h 45m", "88%": the number, with the unit in `direction` for heart rate.
    private func number(_ m: SleepMetric, _ v: Double) -> String {
        m == .lowestHeartRate ? Format.whole(v) : m.format(v)
    }

    private func direction(_ m: SleepMetric) -> String {
        switch m {
        case .lowestHeartRate: return "bpm weekly avg or lower"
        case .deepRem: return "weekly avg or more"
        default: return "weekly avg or higher"
        }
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
