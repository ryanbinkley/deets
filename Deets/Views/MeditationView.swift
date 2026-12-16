import SwiftUI
import DeetsCore

/// The pages inside Meditate.
enum MeditationPage: String, CaseIterable {
    case sessions = "Sessions", trend = "Trend"
}

/// Sessions: a year of meditation from Apple Health: one row per month, one dot per day. A small violet dot
/// is one session, a bigger one two (or more); a missed day is left blank. Tap or drag across the
/// year to see a day's sessions. Above the year, the plan (sessions or minutes a month or a year).
///
/// Like History, the page doesn't scroll: the month rows give a little on shorter phones and the
/// day's sessions take the room that's left. Trend: the year's running total against the plan.
struct MeditationView: View {
    @ObservedObject private var health = MindfulHealth.shared
    @Environment(\.scenePhase) private var scenePhase
    // Saved under its first name, from when plans here were called goals.
    @AppStorage("meditationGoal") private var planJSON = ""

    @State private var page: MeditationPage = .sessions
    @State private var year = AppClock.today.year
    @State private var selected: Day?
    @State private var editingPlan = false

    private var plan: MeditationPlan? {
        guard let data = planJSON.data(using: .utf8), !planJSON.isEmpty else { return nil }
        return try? JSONDecoder().decode(MeditationPlan.self, from: data)
    }

    var body: some View {
        let today = AppClock.today
        let days = MeditationDays(sessions: health.sessions)
        let firstYear = min(days.firstDay?.year ?? today.year, today.year)

        VStack(alignment: .leading, spacing: 0) {
            header(firstYear: firstYear, today: today)
                .foregroundStyle(Theme.ink)
                .frame(height: 44)
                .padding(.horizontal, 24)

            switch health.access {
            case .unavailable:
                note("Apple Health isn’t available on this device.").padding(.horizontal, 24).padding(.top, 20)
                Spacer()
            case .notAsked:
                if health.checked {
                    ConnectHealth { Task { await health.connect() } }.padding(.horizontal, 24)
                }
                Spacer()
            case .asked:
                TabView(selection: $page) {
                    yearView(days, today: today)
                        .padding(.horizontal, 24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .tag(MeditationPage.sessions)
                    MeditationTrendPage(days: days, plan: plan, today: today, onPlan: { editingPlan = true })
                        .tag(MeditationPage.trend)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
        }
        .onChange(of: year) { _, _ in selected = nil }
        .task { await health.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await health.refresh() } }
        }
        .sheet(isPresented: $editingPlan) {
            MeditationPlanView(start: plan ?? MeditationPlan.suggested(measure: .sessions, period: .month, days: days, today: today),
                               isNew: plan == nil, days: days, today: today,
                               onSave: save, onRemove: { planJSON = "" })
        }
    }

    /// Sessions · Trend, like the other sections, then the year: a picker on Sessions, this year on Trend.
    @ViewBuilder private func header(firstYear: Int, today: Day) -> some View {
        HStack(spacing: 0) {
            if health.access == .asked {
                HStack(spacing: 14) {
                    ForEach(MeditationPage.allCases, id: \.self) { item in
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
                Spacer(minLength: 6)
                if page == .sessions {
                    YearPicker(year: $year, first: firstYear, last: today.year)
                } else {
                    Text(String(today.year)).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.muted)
                }
            } else {
                Text("Meditation").font(.system(size: 17, weight: .semibold))
                Spacer()
            }
        }
    }

    @ViewBuilder private func yearView(_ days: MeditationDays, today: Day) -> some View {
        let y = MeditationYear(days: days, year: year, today: today)
        let day = selected ?? (year == today.year ? today : Day(year: year, month: 12, day: 31))
        let thisYear = year == today.year

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(Format.whole(Double(y.sessions)))
                    .font(.system(size: 56, weight: .ultraLight))
                    .tracking(-2)
                Text(y.sessions == 1 ? "session" : "sessions").font(.system(size: 17, weight: .light)).foregroundStyle(Theme.muted)
            }
            .foregroundStyle(Theme.ink)
            .padding(.top, 12)
            .accessibilityElement(children: .combine)

            if y.sessions > 0 {
                // The summary doubles as the key: a big dot for twice, a small one for once.
                SummaryKey(year: y).padding(.top, 8)
                note(hoursLine(y, thisYear: thisYear)).padding(.top, 3)
            }

            if thisYear {
                if let plan {
                    PlanBlock(plan: plan, progress: plan.progress(days, today: today)) { editingPlan = true }
                        .padding(.top, 16)
                } else if !days.isEmpty {
                    NewPlanRow { editingPlan = true }.padding(.top, 6)
                }
            }

            VStack(spacing: 0) {
                ForEach(1...12, id: \.self) { month in
                    MeditationMonthRow(year: year, month: month, days: days, today: today, selected: day,
                                       total: y.monthSessions[month - 1])
                }
            }
            .overlay {
                GeometryReader { geo in
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                            pick(at: drag.location, size: geo.size, today: today)
                        })
                }
            }
            .sensoryFeedback(.selection, trigger: day)
            .padding(.top, 20)
            // The year gets its full height first; the day's sessions make do with the rest.
            .layoutPriority(1)

            if days.isEmpty && health.loaded {
                note("No sessions in Apple Health yet. In TM, turn on Settings › Tracking and calendar › Apple Health › Mindful Minutes. If they’re in Health but not here, check Settings › Privacy & Security › Health › Deets.")
                    .padding(.top, 14)
            }

            MeditationDayDetail(day: day, sessions: days.sessions(on: day), isToday: day == today)
                .padding(.top, 16)
                .frame(minHeight: MeditationDayDetail.minHeight + 16, maxHeight: .infinity, alignment: .top)
        }
    }

    private func hoursLine(_ y: MeditationYear, thisYear: Bool) -> String {
        let hours = y.minutes / 60
        let amount = hours >= 10 ? Format.whole(hours) : String(format: "%.1f", hours)
        var line = "\(amount) hour\(amount == "1.0" ? "" : "s") \(thisYear ? "this year" : "in \(y.year)")"
        if thisYear && y.streak > 1 {
            line += " · \(y.streak)-day streak"
            if y.twiceStreak >= 3 { line += ", twice a day for \(y.twiceStreak)" }
        }
        return line
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .light))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The day under a finger on the year grid; future days aren't picked.
    private func pick(at point: CGPoint, size: CGSize, today: Day) {
        let month = min(12, max(1, Int(point.y / (size.height / 12)) + 1))
        let pitch = (size.width - MeditationMonthRow.labelWidth - MeditationMonthRow.totalWidth) / 31
        let first = Day(year: year, month: month, day: 1)
        let next = month == 12 ? Day(year: year + 1, month: 1, day: 1) : Day(year: year, month: month + 1, day: 1)
        let d = min(first.days(to: next), max(1, Int((point.x - MeditationMonthRow.labelWidth) / pitch) + 1))
        let day = Day(year: year, month: month, day: d)
        guard day <= today, day != selected else { return }
        selected = day
    }

    private func save(_ plan: MeditationPlan) {
        if let data = try? JSONEncoder().encode(plan), let text = String(data: data, encoding: .utf8) {
            planJSON = text
        }
    }
}

/// Before Deets has asked for Health: what it reads, and the button that asks.
private struct ConnectHealth: View {
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Your meditation, from Apple Health")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 20)
            Text("TM and most meditation apps save each session to Apple Health as Mindful Minutes. Deets reads them to show your year: a small dot for one session, a bigger one for two, and a blank for a day you missed.")
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            Text("Deets only reads them. They stay in Apple Health on your iPhone and aren’t copied to iCloud.")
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

/// The plan for this month or year on one line, "48 of 60 sessions this month … 3 sessions ahead",
/// over a bar with a tick where an even pace would be. Tap to change it.
private struct PlanBlock: View {
    let plan: MeditationPlan
    let progress: MeditationPlan.Progress
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(shown(progress.done)).font(.system(size: 15)).foregroundStyle(Theme.ink)
                    Text("of \(MeditationPlan.amountText(plan.amount, plan.measure)) this \(plan.period.rawValue)")
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(plan.paceText(progress))
                        .font(.system(size: 13, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .light))
                        .foregroundStyle(Theme.muted)
                }
                GeometryReader { geo in
                    let w = geo.size.width
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.line).frame(height: 4)
                        Capsule().fill(Theme.meditate).frame(width: max(4, w * progress.fraction), height: 4)
                        Rectangle().fill(Theme.ink)
                            .frame(width: 1.5, height: 12)
                            .offset(x: min(w - 1.5, max(0, w * progress.expectedFraction - 0.75)))
                    }
                    .frame(height: 12)
                }
                .frame(height: 12)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Plan this \(plan.period.rawValue): \(shown(progress.done)) of \(MeditationPlan.amountText(plan.amount, plan.measure)). \(plan.paceText(progress)), \(progress.daysLeft) day\(progress.daysLeft == 1 ? "" : "s") left.")
        .accessibilityHint("Adjust the plan")
        .accessibilityAddTraits(.isButton)
    }

    /// "48" sessions, or minutes as "1,240" (whole hours from 600 up, to match the plan).
    private func shown(_ value: Double) -> String {
        if plan.measure == .minutes && plan.amount >= 600 { return Format.whole(value / 60) }
        return Format.whole(value)
    }
}

private struct NewPlanRow: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                PlusMark(size: 24, color: Theme.meditate)
                Text("Make a plan").font(.system(size: 15, weight: .light)).foregroundStyle(Theme.ink)
                Spacer()
                Text("sessions or minutes").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Make a plan")
    }
}

/// "● Twice on 279 days · • once on 38 · missed 17": the summary, with the dots as the key.
private struct SummaryKey: View {
    let year: MeditationYear

    var body: some View {
        HStack(spacing: 5) {
            dot(MeditationMonthRow.radius(2))
            Text("Twice on \(year.twiceDays) day\(year.twiceDays == 1 ? "" : "s") ·")
            dot(MeditationMonthRow.radius(1))
            Text("once on \(year.onceDays) · missed \(year.missedDays)")
        }
        .font(.system(size: 13, weight: .light))
        .foregroundStyle(Theme.muted)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Twice on \(year.twiceDays) days, once on \(year.onceDays), missed \(year.missedDays)")
    }

    private func dot(_ r: CGFloat) -> some View {
        Circle().fill(Theme.meditate).frame(width: r * 2, height: r * 2).frame(width: 9, height: 9)
    }
}

private struct MeditationMonthRow: View {
    let year: Int
    let month: Int
    let days: MeditationDays
    let today: Day
    let selected: Day
    let total: Int

    /// 26 points a month, down to 20 on shorter phones.
    static let height: CGFloat = 26
    static let minHeight: CGFloat = 20
    static let labelWidth: CGFloat = 28
    static let totalWidth: CGFloat = 34
    private static let bleed: CGFloat = 10
    private static let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// One session, two, three or more.
    static func radius(_ count: Int) -> CGFloat {
        switch count {
        case 0: return 0
        case 1: return 2.4
        case 2: return 4.4
        default: return 5.6
        }
    }

    var body: some View {
        let first = Day(year: year, month: month, day: 1)
        let next = month == 12 ? Day(year: year + 1, month: 1, day: 1) : Day(year: year, month: month + 1, day: 1)
        let length = first.days(to: next)

        HStack(spacing: 0) {
            Text(Self.names[month - 1])
                .font(.system(size: 11))
                .foregroundStyle(Theme.muted)
                .frame(width: Self.labelWidth, alignment: .leading)
            GeometryReader { geo in
                let pitch = geo.size.width / 31
                let bleed = Self.bleed
                Canvas { ctx, size in
                    let cy = size.height / 2
                    func circle(_ d: Int, _ r: CGFloat) -> Path {
                        let cx = bleed + pitch * (CGFloat(d) - 0.5)
                        return Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
                    }
                    var dots = Path()
                    for d in 1...length {
                        let day = Day(year: year, month: month, day: d)
                        if day > today { break }
                        let n = days.count(on: day)
                        if n > 0 { dots.addPath(circle(d, Self.radius(n))) }
                        if day == today {
                            ctx.stroke(circle(d, n >= 2 ? Self.radius(n) + 2 : 4.5), with: .color(Theme.ink), lineWidth: 1.25)
                        }
                    }
                    ctx.fill(dots, with: .color(Theme.meditate))
                    if selected.year == year && selected.month == month && selected != today {
                        let n = days.count(on: selected)
                        ctx.stroke(circle(selected.day, n > 0 ? Self.radius(n) + 1.6 : 3.5), with: .color(Theme.ink), lineWidth: 1.5)
                    }
                }
                .frame(width: geo.size.width + 2 * bleed, height: geo.size.height)
                .offset(x: -bleed)
            }
            .frame(minHeight: Self.minHeight, maxHeight: Self.height)
            Text(total > 0 ? Format.whole(Double(total)) : "—")
                .font(.system(size: 11, weight: .light))
                .foregroundStyle(total > 0 ? Theme.ink : Theme.muted)
                .frame(width: Self.totalWidth, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Self.names[month - 1]): \(total) session\(total == 1 ? "" : "s")")
    }
}

private struct MeditationDayDetail: View {
    let day: Day
    let sessions: [MeditationSession]
    let isToday: Bool

    var body: some View {
        let minutes = Int(sessions.reduce(0) { $0 + $1.minutes }.rounded())
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(day.longTitle).font(.system(size: 17))
                Spacer()
                Text(summary(minutes)).font(.system(size: 17, weight: .light))
            }
            .foregroundStyle(Theme.ink)
            Hairline().padding(.top, 10)
            // Room for at least one session; a busy day's list scrolls here, not the page.
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if sessions.isEmpty {
                        Text(isToday ? "None yet today" : "No sessions in Apple Health")
                            .font(.system(size: 15, weight: .light))
                            .foregroundStyle(Theme.muted)
                            .frame(minHeight: 52)
                        Hairline()
                    }
                    ForEach(sessions, id: \.self) { session in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(session.start.formatted(date: .omitted, time: .shortened))
                                    .font(.system(size: 16, weight: .light))
                                    .foregroundStyle(Theme.ink)
                                Text(session.source.isEmpty ? "Apple Health" : session.source)
                                    .font(.system(size: 13, weight: .light))
                                    .foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Text("\(Int(session.minutes.rounded())) min")
                                .font(.system(size: 15, weight: .light))
                                .foregroundStyle(Theme.muted)
                        }
                        .frame(minHeight: 52)
                        .accessibilityElement(children: .combine)
                        Hairline()
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// The date line and one row.
    static let minHeight: CGFloat = 85

    private func summary(_ minutes: Int) -> String {
        switch sessions.count {
        case 0: return isToday ? "—" : "Missed"
        case 1: return "Once · \(minutes) min"
        case 2: return "Twice · \(minutes) min"
        default: return "\(sessions.count) times · \(minutes) min"
        }
    }
}

/// Set or change the meditation plan: sessions or minutes, a month or a year, and how many.
struct MeditationPlanView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var plan: MeditationPlan
    let isNew: Bool
    let days: MeditationDays
    let today: Day
    let onSave: (MeditationPlan) -> Void
    let onRemove: () -> Void

    init(start: MeditationPlan, isNew: Bool, days: MeditationDays, today: Day,
         onSave: @escaping (MeditationPlan) -> Void, onRemove: @escaping () -> Void) {
        _plan = State(initialValue: start)
        self.isNew = isNew
        self.days = days
        self.today = today
        self.onSave = onSave
        self.onRemove = onRemove
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button("Cancel") { dismiss() }
                    .font(.system(size: 17, weight: .light))
                    .frame(minHeight: 44)
                Spacer()
                Button("Save") { onSave(plan); dismiss() }
                    .font(.system(size: 17, weight: .medium))
                    .frame(minHeight: 44)
            }
            .foregroundStyle(Theme.ink)

            Text(isNew ? "Make a plan" : "Your plan")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.ink)
                .padding(.top, 16)
            Text("Start from what you already do. You can change it any time.")
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Theme.muted)
                .padding(.top, 8)

            SectionLabel("Count").padding(.top, 28)
            HStack(spacing: 8) {
                Chip(title: "Sessions", selected: plan.measure == .sessions) { pick(.sessions, plan.period) }
                Chip(title: "Minutes", selected: plan.measure == .minutes) { pick(.minutes, plan.period) }
            }
            .padding(.top, 10)

            SectionLabel("Each").padding(.top, 24)
            HStack(spacing: 8) {
                Chip(title: "Month", selected: plan.period == .month) { pick(plan.measure, .month) }
                Chip(title: "Year", selected: plan.period == .year) { pick(plan.measure, .year) }
            }
            .padding(.top, 10)

            AmountStepper(value: plan.title,
                          minus: { plan.stepAmount(up: false) },
                          plus: { plan.stepAmount(up: true) },
                          minusLabel: "Less", plusLabel: "More")
                .padding(.top, 36)
                .sensoryFeedback(.selection, trigger: plan.amount)

            let p = plan.progress(days, today: today)
            Text("This \(plan.period.rawValue) so far: \(MeditationPlan.amountText(p.done, plan.measure)) · \(plan.paceText(p).lowercased())")
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity)
                .padding(.top, 14)

            Spacer()
            if !isNew {
                Button("Stop following this plan", role: .destructive) { onRemove(); dismiss() }
                    .font(.system(size: 15, weight: .light))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .background(Theme.paper.ignoresSafeArea())
        .presentationDetents([.large])
    }

    /// Switching what's counted, or the period, starts from what they already do.
    private func pick(_ measure: MeditationPlan.Measure, _ period: MeditationPlan.Period) {
        guard measure != plan.measure || period != plan.period else { return }
        plan = MeditationPlan.suggested(measure: measure, period: period, days: days, today: today)
    }
}
