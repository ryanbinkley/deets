import SwiftUI
import AuthenticationServices
import DeetsCore

/// The pages inside Sleep.
enum SleepPage: String, CaseIterable {
    case night = "Last night", year = "Year"
}

/// Sleep, from Apple Health (any ring or watch) and, when connected, the Oura account: last night's
/// stages and plans, and a year of nights for one measure at a time.
struct SleepView: View {
    @ObservedObject private var health = SleepHealth.shared
    @ObservedObject private var oura = OuraLink.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("sleepPlans") private var plansJSON = ""

    @State private var page: SleepPage = .night
    /// The night on Last night; nil follows the latest.
    @State private var night: Day?
    @State private var year = AppClock.today.year
    @State private var metric: SleepMetric?
    @State private var picked: Day?
    @State private var editingPlans = false

    private var plans: SleepPlans? {
        guard !plansJSON.isEmpty, let data = plansJSON.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(SleepPlans.self, from: data)
    }

    var body: some View {
        let today = AppClock.today
        let all = SleepNights(health: health.nights, oura: oura.nights)
        let shown = night.flatMap { all[$0] == nil ? nil : $0 } ?? all.latest(today: today)

        VStack(spacing: 0) {
            header(all, today: today, shown: shown)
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
                    SleepNightPage(all: all, night: shown, plans: plans, today: today, loaded: health.loaded,
                                   onPlans: { editingPlans = true })
                        .tag(SleepPage.night)
                    SleepYearPage(all: all, year: year, today: today, plans: plans, metric: $metric, picked: $picked)
                        .tag(SleepPage.year)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
        }
        .onChange(of: year) { _, _ in picked = nil }
        .task {
            await health.refresh()
            await oura.load()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await health.refresh(); await oura.load() } }
        }
        .sheet(isPresented: $editingPlans) {
            SleepPlansView(start: plans ?? SleepPlans.suggested(nights: all, today: today), isNew: plans == nil,
                           today: today, onSave: save, onRemove: { plansJSON = "" })
        }
    }

    @ViewBuilder
    private func header(_ all: SleepNights, today: Day, shown: Day?) -> some View {
        HStack(spacing: 0) {
            if health.access == .asked {
                HStack(spacing: 16) {
                    ForEach(SleepPage.allCases, id: \.self) { item in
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
                Spacer(minLength: 8)
                switch page {
                case .night:
                    let before = shown.flatMap { all.previous($0) }
                    let after = shown.flatMap { all.next($0, today: today) }
                    Button { night = before } label: { arrow("chevron.left", enabled: before != nil) }
                        .disabled(before == nil)
                        .accessibilityLabel("Night before")
                    Button { night = after } label: { arrow("chevron.right", enabled: after != nil) }
                        .disabled(after == nil)
                        .accessibilityLabel("Next night")
                case .year:
                    YearPicker(year: $year, first: min(all.first?.year ?? today.year, today.year), last: today.year)
                }
            } else {
                Text("Sleep").font(.system(size: 17, weight: .semibold))
                Spacer()
            }
        }
    }

    private func arrow(_ name: String, enabled: Bool) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .light))
            .foregroundStyle(enabled ? Theme.muted : Theme.line)
            .frame(width: 40, height: 44)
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
            Text("Oura, Apple Watch and most sleep apps save each night to Apple Health: when you slept, the stages and your heart rate. Deets reads them to show last night, your year, and how your sleep plans are going.")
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

// MARK: - Last night

private struct LowReading: Equatable {
    let at: Date
    let bpm: Double
}

private struct SleepNightPage: View {
    let all: SleepNights
    let night: Day?
    let plans: SleepPlans?
    let today: Day
    let loaded: Bool
    let onPlans: () -> Void

    @ObservedObject private var health = SleepHealth.shared
    @State private var low: LowReading?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let night, let n = all[night] {
                    nightSummary(n)
                } else if loaded {
                    Text("No sleep in Apple Health yet")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(Theme.ink)
                        .padding(.top, 12)
                    muted("With an Oura ring, turn on Apple Health in the Oura app (Settings › Apple Health). Apple Watch and most sleep apps save there too. If your sleep is in Health but not here, check Settings › Privacy & Security › Health › Deets.", size: 15)
                        .padding(.top, 10)
                }
                if let night {
                    SleepPlansBlock(all: all, plans: plans, through: night, onTap: onPlans)
                        .padding(.top, 22)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .task(id: night) {
            low = nil
            guard let night, let n = all[night], n.lowestHeartRate != nil else { return }
            if let r = await SleepHealth.shared.lowestReading(from: n.bedtime, to: n.wake) {
                low = LowReading(at: r.at, bpm: r.bpm)
            }
        }
    }

    @ViewBuilder private func nightSummary(_ n: SleepNight) -> some View {
        muted("\(SleepFormat.nightName(n.night)) · \(clock(n.bedtime)) – \(clock(n.wake))", size: 15)
            .padding(.top, 2)
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(SleepFormat.duration(n.asleep))
                .font(.system(size: 56, weight: .ultraLight))
                .tracking(-2)
                .foregroundStyle(Theme.ink)
            Text("asleep").font(.system(size: 17, weight: .light)).foregroundStyle(Theme.muted)
        }
        .padding(.top, 12)
        .accessibilityElement(children: .combine)
        muted(inBedLine(n), size: 13).padding(.top, 6)
        if n.score != nil || n.restfulness != nil {
            muted(ouraLine(n), size: 13).padding(.top, 3)
        }
        Hypnogram(night: n, low: low?.at)
            .frame(height: Hypnogram.height(n))
            .padding(.top, 18)
        muted(stageLine(n), size: 12).padding(.top, 6)
        if Testing.isTestingBuild, let problem = health.heartRateProblem {
            Text(problem)
                .font(.system(size: 11, weight: .light))
                .foregroundStyle(Theme.accent)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
    }

    private func inBedLine(_ n: SleepNight) -> String {
        var line = "\(SleepFormat.duration(n.inBed)) in bed · \(Int((n.efficiency * 100).rounded()))% asleep"
        if let latency = n.latency, latency >= 1 { line += " · fell asleep in \(Int(latency.rounded())) min" }
        return line
    }

    private func ouraLine(_ n: SleepNight) -> String {
        var parts: [String] = []
        if let score = n.score { parts.append("Sleep score \(score)") }
        if let rest = n.restfulness { parts.append("restfulness \(rest)") }
        return parts.joined(separator: " · ") + " · from Oura"
    }

    private func stageLine(_ n: SleepNight) -> String {
        var parts: [String] = []
        if n.hasStages {
            parts.append("Deep \(SleepFormat.duration(n.deep ?? 0))")
            parts.append("REM \(SleepFormat.duration(n.rem ?? 0))")
            parts.append("light \(SleepFormat.duration(n.light ?? 0))")
        }
        parts.append("awake \(SleepFormat.duration(n.awake))")
        if let hr = n.lowestHeartRate {
            var text = "lowest heart rate \(Format.whole(hr))"
            if let low, low.at >= n.bedtime, low.at <= n.wake { text += " at \(clock(low.at)) (dashed)" }
            parts.append(text)
        }
        if let hrv = n.hrv { parts.append("HRV \(Format.whole(hrv)) ms") }
        return parts.joined(separator: " · ")
    }
}

private func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

private func muted(_ text: String, size: CGFloat) -> some View {
    Text(text)
        .font(.system(size: size, weight: .light))
        .foregroundStyle(Theme.muted)
        .fixedSize(horizontal: false, vertical: true)
}

/// The night's stages, one lane each, from bedtime to getting up. A dashed line marks the lowest
/// heart rate.
private struct Hypnogram: View {
    let night: SleepNight
    let low: Date?

    static let labelWidth: CGFloat = 52
    static let laneHeight: CGFloat = 20
    static let gap: CGFloat = 6

    static func lanes(_ n: SleepNight) -> [SleepStage] { n.hasStages ? [.awake, .rem, .light, .deep] : [.awake, .asleep] }
    static func height(_ n: SleepNight) -> CGFloat { CGFloat(lanes(n).count) * (laneHeight + gap) + 18 }

    var body: some View {
        let lanes = Self.lanes(night)
        Canvas { ctx, size in
            let lh = Self.laneHeight, gap = Self.gap, x0 = Self.labelWidth
            let w = size.width - x0
            let chartBottom = CGFloat(lanes.count) * (lh + gap)
            let span = max(60, night.wake.timeIntervalSince(night.bedtime))
            func x(_ d: Date) -> CGFloat { x0 + CGFloat(d.timeIntervalSince(night.bedtime) / span) * w }
            func lane(_ stage: SleepStage) -> Int? {
                let shown: SleepStage = stage == .asleep && night.hasStages ? .light : stage
                return lanes.firstIndex(of: shown)
            }

            for (i, stage) in lanes.enumerated() {
                let cy = CGFloat(i) * (lh + gap) + 3 + lh / 2
                var line = Path()
                line.move(to: CGPoint(x: x0, y: cy))
                line.addLine(to: CGPoint(x: size.width, y: cy))
                ctx.stroke(line, with: .color(Theme.line), lineWidth: 1)
                ctx.draw(Text(Self.name(stage)).font(.system(size: 11)).foregroundStyle(Theme.muted),
                         at: CGPoint(x: 0, y: cy), anchor: .leading)
            }
            for seg in night.segments where seg.stage != .inBed {
                guard let i = lane(seg.stage) else { continue }
                let a = x(seg.start), b = x(seg.end)
                let rect = CGRect(x: a, y: CGFloat(i) * (lh + gap) + 3, width: max(1, b - a - 0.5), height: lh)
                ctx.fill(Path(rect), with: .color(Self.color(seg.stage)))
            }
            if let low, low >= night.bedtime, low <= night.wake {
                var dash = Path()
                dash.move(to: CGPoint(x: x(low), y: 0))
                dash.addLine(to: CGPoint(x: x(low), y: chartBottom))
                ctx.stroke(dash, with: .color(Theme.ink), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            }
            // Hour labels: every hour on a short night, every other one otherwise, away from the ends.
            let every = span > 4 * 3600 ? 2 : 1
            var hour = Calendar.current.nextDate(after: night.bedtime, matching: DateComponents(minute: 0),
                                                 matchingPolicy: .nextTime) ?? night.wake
            while hour < night.wake {
                let h = Calendar.current.component(.hour, from: hour)
                let px = x(hour)
                if h % every == 0, px > x0 + 14, px < size.width - 14 {
                    ctx.draw(Text(hour.formatted(.dateTime.hour())).font(.system(size: 11)).foregroundStyle(Theme.muted),
                             at: CGPoint(x: px, y: chartBottom + 4), anchor: .top)
                }
                hour = hour.addingTimeInterval(3600)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
    }

    private var label: String {
        var parts = ["Sleep stages from \(clock(night.bedtime)) to \(clock(night.wake))"]
        if night.hasStages {
            parts.append("deep \(SleepFormat.duration(night.deep ?? 0)), REM \(SleepFormat.duration(night.rem ?? 0)), light \(SleepFormat.duration(night.light ?? 0))")
        }
        parts.append("awake \(SleepFormat.duration(night.awake))")
        return parts.joined(separator: ": ")
    }

    static func name(_ stage: SleepStage) -> String {
        switch stage {
        case .awake: return "Awake"
        case .rem: return "REM"
        case .light: return "Light"
        case .deep: return "Deep"
        case .asleep: return "Asleep"
        case .inBed: return "In bed"
        }
    }

    static func color(_ stage: SleepStage) -> Color {
        switch stage {
        case .awake: return Theme.ink
        case .deep: return Theme.sleep
        case .rem, .asleep: return Theme.sleep.opacity(0.6)
        case .light: return Theme.sleep.opacity(0.28)
        case .inBed: return Theme.line
        }
    }
}

/// "Plans · last 7 nights": each plan with a dot per night (blue when met) and the latest number.
/// Tap to change the plans.
private struct SleepPlansBlock: View {
    let all: SleepNights
    let plans: SleepPlans?
    let through: Day
    let onTap: () -> Void

    var body: some View {
        if let plans, !plans.isEmpty {
            let statuses = plans.active.map { plans.status($0, nights: all, through: through) }
            let judged = statuses.filter { $0.kept != nil }
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        SectionLabel("Plans · last 7 nights")
                        Spacer()
                        Text(judged.isEmpty ? plans.rule.name : "\(judged.filter { $0.kept == true }.count) of \(judged.count) kept")
                            .font(.system(size: 13, weight: .light))
                            .foregroundStyle(Theme.muted)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .light))
                            .foregroundStyle(Theme.muted)
                    }
                    Hairline().padding(.top, 8)
                    ForEach(statuses, id: \.plan.metric) { status in
                        SleepPlanRow(status: status)
                        Hairline()
                    }
                    if plans.active.contains(where: { $0.metric.needsOura }) {
                        Text(all.hasOura
                             ? "Score and restfulness come from your Oura account. Everything else is from Apple Health, so any ring or watch works."
                             : "Score and restfulness need your Oura account: connect it in Settings or in your plans.")
                            .font(.system(size: 11, weight: .light))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Change your sleep plans")
        } else {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    PlusMark(size: 24, color: Theme.sleep)
                    Text("Make sleep plans").font(.system(size: 15, weight: .light)).foregroundStyle(Theme.ink)
                    Spacer()
                    Text("deep sleep, time awake…").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Make sleep plans")
        }
    }
}

private struct SleepPlanRow: View {
    let status: SleepPlanStatus

    var body: some View {
        let m = status.plan.metric
        let met = status.week.last.flatMap { $0 } ?? false
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(m.name).font(.system(size: 16, weight: .light)).foregroundStyle(Theme.ink)
                    if m.needsOura {
                        Text("Oura").font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                }
                Text(m.targetText(status.plan.target))
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(Theme.muted)
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            NightDots(week: status.week).frame(width: 84, height: 10)
            Text(status.last.map { m.format($0) } ?? "—")
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(met ? Theme.ink : Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 64, alignment: .trailing)
        }
        .frame(minHeight: 52)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(m.name), plan \(m.targetText(status.plan.target)). Last night \(status.last.map { m.format($0) } ?? "no number"). Met on \(status.met) of the last 7 nights.")
    }
}

/// Seven nights, oldest first: a blue dot when the plan was met, a grey ring when not, a speck for
/// a night with no number.
private struct NightDots: View {
    let week: [Bool?]

    var body: some View {
        Canvas { ctx, size in
            let cy = size.height / 2
            for (i, v) in week.enumerated() {
                let cx = 6 + CGFloat(i) * 12
                switch v {
                case .some(true):
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - 4, y: cy - 4, width: 8, height: 8)), with: .color(Theme.sleep))
                case .some(false):
                    ctx.stroke(Path(ellipseIn: CGRect(x: cx - 3.4, y: cy - 3.4, width: 6.8, height: 6.8)),
                               with: .color(Theme.dot), lineWidth: 1.2)
                case .none:
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - 1.2, y: cy - 1.2, width: 2.4, height: 2.4)), with: .color(Theme.line))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Year

private struct SleepYearPage: View {
    let all: SleepNights
    let year: Int
    let today: Day
    let plans: SleepPlans?
    @Binding var metric: SleepMetric?
    @Binding var picked: Day?

    private var metrics: [SleepMetric] { SleepMetric.allCases.filter { !$0.needsOura || all.hasOura } }

    private var current: SleepMetric {
        if let metric, metrics.contains(metric) { return metric }
        return plans?.active.first { metrics.contains($0.metric) }?.metric ?? .deep
    }

    var body: some View {
        let m = current
        let plan = plans.map { $0[m] }.flatMap { $0.isOn ? $0 : nil }
        let jan1 = Day(year: year, month: 1, day: 1)
        let last = min(today.adding(days: -1), Day(year: year, month: 12, day: 31))
        let values = all.values(m, from: jan1, through: last)
        let met = plan.map { p in values.filter { m.meets($0, p.target) }.count }
        let day = picked ?? all.days.last { $0 >= jan1 && $0 <= last }

        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(metrics, id: \.self) { item in
                        SmallChip(title: item.shortName, selected: item == m) { metric = item }
                    }
                }
                .padding(.horizontal, 24)
            }
            .padding(.top, 6)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(values.isEmpty ? "—" : m.format(values.reduce(0, +) / Double(values.count)))
                        .font(.system(size: 56, weight: .ultraLight))
                        .tracking(-2)
                        .foregroundStyle(Theme.ink)
                    Text(m.averageLabel).font(.system(size: 17, weight: .light)).foregroundStyle(Theme.muted)
                }
                .padding(.top, 14)
                .accessibilityElement(children: .combine)

                HStack(spacing: 6) {
                    Circle().fill(Theme.sleep).frame(width: 8, height: 8)
                    Text(planLine(m, plan: plan, met: met, nights: values.count))
                        .font(.system(size: 13, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .padding(.top, 8)
                .accessibilityElement(children: .combine)

                let scale = SleepDotScale(values: values)
                VStack(spacing: 0) {
                    ForEach(1...12, id: \.self) { month in
                        SleepMonthRow(year: year, month: month, all: all, metric: m, plan: plan, last: last,
                                      selected: day, scale: scale)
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
                .sensoryFeedback(.selection, trigger: day)
                .padding(.top, 16)
                .layoutPriority(1)

                Text(plan == nil ? "Bigger dot, more of it." : "Bigger dot, more of it. Blue: plan met. Grey: not. Right: nights met each month.")
                    .font(.system(size: 11, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 6)

                if let day {
                    SleepNightDetail(night: all[day], day: day, metric: m, metrics: metrics, plans: plans)
                        .padding(.top, 14)
                        .frame(minHeight: 90, maxHeight: .infinity, alignment: .top)
                } else {
                    Spacer()
                }
            }
            .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func planLine(_ m: SleepMetric, plan: SleepPlan?, met: Int?, nights: Int) -> String {
        guard nights > 0 else { return "No nights with \(m.name.lowercased()) yet" }
        guard let plan, let met else { return "\(nights) night\(nights == 1 ? "" : "s") · no plan for \(m.name.lowercased())" }
        return "Plan met on \(met) of \(nights) nights · \(m.targetText(plan.target))"
    }

    private func pick(at point: CGPoint, size: CGSize, last: Day) {
        let month = min(12, max(1, Int(point.y / (size.height / 12)) + 1))
        let pitch = (size.width - SleepMonthRow.labelWidth - SleepMonthRow.totalWidth) / 31
        let first = Day(year: year, month: month, day: 1)
        let next = month == 12 ? Day(year: year + 1, month: 1, day: 1) : Day(year: year, month: month + 1, day: 1)
        let d = min(first.days(to: next), max(1, Int((point.x - SleepMonthRow.labelWidth) / pitch) + 1))
        let day = Day(year: year, month: month, day: d)
        guard day <= last, day != picked else { return }
        picked = day
    }
}

/// A smaller pill for the measures above the year.
private struct SmallChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .light))
                .padding(.horizontal, 14)
                .frame(height: 36)
                .foregroundStyle(selected ? Theme.paper : Theme.ink)
                .background(Capsule().fill(selected ? Theme.ink : Color.clear))
                .overlay(Capsule().stroke(selected ? Theme.ink : Theme.line, lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Dot sizes across a year: the 5th percentile gets the smallest dot, the 95th the biggest, and
/// area grows with the value.
private struct SleepDotScale {
    let low: Double
    let high: Double
    // Nearly every night has a dot, so the biggest has to fit in one day's width (about 9 points).
    static let minRadius: CGFloat = 1.6
    static let maxRadius: CGFloat = 4.3

    init(values: [Double]) {
        let v = values.sorted()
        low = v.isEmpty ? 0 : v[Int(0.05 * Double(v.count - 1))]
        high = v.isEmpty ? 1 : v[Int(0.95 * Double(v.count - 1))]
    }

    func radius(_ value: Double) -> CGFloat {
        let t = high > low ? min(1, max(0, (value - low) / (high - low))) : 0.5
        let a = Self.minRadius * Self.minRadius, b = Self.maxRadius * Self.maxRadius
        return (a + CGFloat(t) * (b - a)).squareRoot()
    }
}

private struct SleepMonthRow: View {
    let year: Int
    let month: Int
    let all: SleepNights
    let metric: SleepMetric
    let plan: SleepPlan?
    let last: Day
    let selected: Day?
    let scale: SleepDotScale

    static let height: CGFloat = 26
    static let minHeight: CGFloat = 20
    static let labelWidth: CGFloat = 28
    static let totalWidth: CGFloat = 34
    private static let bleed: CGFloat = 10
    private static let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    var body: some View {
        let first = Day(year: year, month: month, day: 1)
        let next = month == 12 ? Day(year: year + 1, month: 1, day: 1) : Day(year: year, month: month + 1, day: 1)
        let length = first.days(to: next)
        var values: [Int: Double] = [:]
        for d in 1...length {
            let day = Day(year: year, month: month, day: d)
            if day > last { break }
            if let v = all.value(metric, on: day) { values[d] = v }
        }
        let met = plan.map { p in values.values.filter { metric.meets($0, p.target) }.count }
        let total = met ?? values.count

        return HStack(spacing: 0) {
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
                    var kept = Path(), missed = Path()
                    for (d, v) in values {
                        let r = scale.radius(v)
                        if let plan, !metric.meets(v, plan.target) {
                            missed.addPath(circle(d, r))
                        } else {
                            kept.addPath(circle(d, r))
                        }
                    }
                    ctx.fill(missed, with: .color(Theme.dot))
                    ctx.fill(kept, with: .color(Theme.sleep))
                    if let selected, selected.year == year, selected.month == month {
                        let r = values[selected.day].map { scale.radius($0) + 1.6 } ?? 3.5
                        ctx.stroke(circle(selected.day, r), with: .color(Theme.ink), lineWidth: 1.5)
                    }
                }
                .frame(width: geo.size.width + 2 * bleed, height: geo.size.height)
                .offset(x: -bleed)
            }
            .frame(minHeight: Self.minHeight, maxHeight: Self.height)
            Text(values.isEmpty ? "—" : Format.whole(Double(total)))
                .font(.system(size: 11, weight: .light))
                .foregroundStyle(values.isEmpty ? Theme.muted : Theme.ink)
                .frame(width: Self.totalWidth, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(values.isEmpty ? "\(Self.names[month - 1]): no nights"
                            : plan == nil ? "\(Self.names[month - 1]): \(values.count) nights"
                            : "\(Self.names[month - 1]): plan met on \(total) of \(values.count) nights")
    }
}

/// The picked night under the year: its number for the measure shown, and the others beside it.
private struct SleepNightDetail: View {
    let night: SleepNight?
    let day: Day
    let metric: SleepMetric
    let metrics: [SleepMetric]
    let plans: SleepPlans?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(day.weekdayName), \(day.shortTitle) night").font(.system(size: 17))
                Spacer()
                Text(night.flatMap { metric.value($0) }.map { "\(metric.shortName) \(metric.format($0))" } ?? "No sleep recorded")
                    .font(.system(size: 17, weight: .light))
            }
            .foregroundStyle(Theme.ink)
            Hairline().padding(.top, 10)
            if let night {
                let others = metrics.filter { $0 != metric }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)], spacing: 0) {
                    ForEach(others, id: \.self) { m in
                        cell(m, night)
                    }
                    cell(nil, night)
                }
            }
        }
    }

    /// One measure, or (for nil) time asleep.
    @ViewBuilder private func cell(_ m: SleepMetric?, _ night: SleepNight) -> some View {
        let value: Double? = m == nil ? night.asleep : m!.value(night)
        let plan = m.flatMap { plans?[$0] }.flatMap { $0.isOn ? $0 : nil }
        let met = value.map { v in plan.map { m!.meets(v, $0.target) } ?? true } ?? true
        VStack(spacing: 0) {
            HStack {
                Text(m?.shortName ?? "Asleep").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                Spacer()
                Text(value.map { m?.format($0) ?? SleepFormat.duration($0) } ?? "—")
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(met ? Theme.ink : Theme.muted)
            }
            .frame(height: 40)
            Hairline()
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Plans

/// Turn sleep plans on and off, set each target, and choose what keeping one means.
struct SleepPlansView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuth
    @ObservedObject private var health = SleepHealth.shared
    @ObservedObject private var oura = OuraLink.shared
    @State private var plans: SleepPlans
    let isNew: Bool
    let today: Day
    let onSave: (SleepPlans) -> Void
    let onRemove: () -> Void

    init(start: SleepPlans, isNew: Bool, today: Day, onSave: @escaping (SleepPlans) -> Void, onRemove: @escaping () -> Void) {
        _plans = State(initialValue: start)
        self.isNew = isNew
        self.today = today
        self.onSave = onSave
        self.onRemove = onRemove
    }

    var body: some View {
        let all = SleepNights(health: health.nights, oura: oura.nights)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Button("Cancel") { dismiss() }
                        .font(.system(size: 17, weight: .light))
                        .frame(minHeight: 44)
                    Spacer()
                    Button("Save") { onSave(plans); dismiss() }
                        .font(.system(size: 17, weight: .medium))
                        .frame(minHeight: 44)
                }
                .foregroundStyle(Theme.ink)

                Text("Sleep plans")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Theme.ink)
                    .padding(.top, 16)
                Text("Turn on what you want to keep an eye on. Each one starts from your last 30 nights.")
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                Hairline().padding(.top, 18)
                ForEach(SleepMetric.allCases, id: \.self) { m in
                    row(m, all: all)
                    Hairline()
                }

                SectionLabel("A plan is kept").padding(.top, 22)
                HStack(spacing: 8) {
                    ForEach(SleepPlans.Rule.allCases, id: \.self) { rule in
                        SmallChip(title: rule.name, selected: plans.rule == rule) { plans.rule = rule }
                    }
                }
                .padding(.top, 8)
                Text(plans.rule.explanation)
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)

                if oura.isAvailable && !oura.isConnected {
                    HStack(spacing: 12) {
                        Text("Score and restfulness aren’t in Apple Health. Connect your Oura account to add them.")
                            .font(.system(size: 13, weight: .light))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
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
                    .padding(.top, 20)
                }
                if let problem = oura.problem {
                    Text(problem)
                        .font(.system(size: 12, weight: .light))
                        .foregroundStyle(Theme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }

                if !isNew {
                    Button("Stop following sleep plans", role: .destructive) { onRemove(); dismiss() }
                        .font(.system(size: 15, weight: .light))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.top, 24)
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
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Button { plans[m].isOn.toggle() } label: {
                    ZStack {
                        Circle().fill(plan.isOn ? Theme.sleep : Color.clear)
                        Circle().stroke(plan.isOn ? Theme.sleep : Theme.line, lineWidth: 1.25)
                        if plan.isOn {
                            Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.paper)
                        }
                    }
                    .frame(width: 24, height: 24)
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.name)
                .accessibilityValue(plan.isOn ? "On" : "Off")
                .accessibilityAddTraits(.isToggle)
                .padding(.trailing, -20)

                HStack(spacing: 6) {
                    Text(m.name).font(.system(size: 16, weight: .light))
                        .foregroundStyle(plan.isOn ? Theme.ink : Theme.muted)
                    if m.needsOura { Text("Oura").font(.system(size: 11)).foregroundStyle(Theme.muted) }
                }
                .lineLimit(1)
                Spacer(minLength: 4)
            }
            // The target gets its own line so the names fit.
            if plan.isOn {
                HStack(spacing: 8) {
                    stepButton("−", "Lower \(m.name.lowercased())") { plans[m].stepTarget(up: false) }
                    Text(m.targetText(plan.target))
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .frame(minWidth: 110)
                    stepButton("+", "Raise \(m.name.lowercased())") { plans[m].stepTarget(up: true) }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 34)
                .padding(.top, -6)
            }
            Text(note(plan, all: all))
                .font(.system(size: 12, weight: .light))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 36)
        }
        .padding(.vertical, 8)
        .sensoryFeedback(.selection, trigger: plan)
    }

    private func stepButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(.system(size: 18, weight: .ultraLight))
                .foregroundStyle(Theme.ink)
                .frame(width: 32, height: 32)
                .overlay(Circle().stroke(Theme.line, lineWidth: 1))
                .frame(width: 36, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func note(_ plan: SleepPlan, all: SleepNights) -> String {
        let back = SleepPlans.lookBack(plan, nights: all, today: today)
        guard let average = back.average else {
            return plan.metric.needsOura ? "Comes from your Oura account" : "No nights to go on yet"
        }
        return "Last 30 nights: \(plan.metric.format(average)) on average · would have met it on \(back.met) of \(back.counted)"
    }
}
