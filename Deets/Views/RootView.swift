import SwiftUI
import SwiftData
import DeetsCore

/// The pages inside Drinks: swipe between them, or tap their names at the top.
enum AppTab: String, CaseIterable {
    case today = "Today", history = "History", trends = "Trends"
}

/// The sections along the bottom, each with its own color.
enum AppSection: String, CaseIterable {
    case drinks = "Drinks", meditate = "Meditate", sleep = "Sleep", activity = "Activity", weight = "Weight"

    var color: Color {
        switch self {
        case .drinks: return Theme.accent
        case .meditate: return Theme.meditate
        case .sleep: return Theme.sleep
        case .activity: return Theme.move
        case .weight: return Theme.weight
        }
    }
}

/// Opens Log a drink set to a particular day.
struct LogRequest: Identifiable {
    let id = UUID()
    let day: Day
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var entries: [Entry]
    @Query private var overrides: [UsualOverride]
    @Query private var records: [PlanRecord]
    @ObservedObject private var actions = ActionCenter.shared
    @ObservedObject private var following = Following.shared
    @AppStorage("units") private var unitsRaw = VolumeUnit.oz.rawValue
    @AppStorage("checkInFrequency") private var frequencyRaw = CheckInFrequency.none.rawValue
    @AppStorage("bedtimeMinutes") private var bedtimeMinutes = Bedtime.defaultMinutes
    @AppStorage("onboarded") private var onboarded = false
    @AppStorage("showMeditation") private var showMeditation = true
    @AppStorage("showSleep") private var showSleep = true
    @AppStorage("showActivity") private var showActivity = true
    @AppStorage("showWeight") private var showWeight = true

    @State private var section: AppSection = .drinks
    /// Drinks opens on History (the calendar); after making or changing a plan, on Today.
    @State private var tab: AppTab = .history
    @State private var historyYear = AppClock.today.year
    @State private var logRequest: LogRequest?
    @State private var showSettings = false
    @State private var showOnboarding = false
    @State private var showPlanMaker = false
    @State private var planMakerAfterSettings = false
    /// The plan being adjusted (from Today or Settings).
    @State private var adjusting: PlanRecord?
    @State private var adjustAfterSettings = false
    @State private var checkIn: CheckInRequest?
    @State private var toast: String?
    @State private var lastEntry: Entry?
    /// Someone's shared Deets to open once Settings has closed.
    @State private var sharedAfterSettings: FollowedShare?

    /// Following someone is all this iPhone does so far: their Deets is the app.
    private var followOnly: Bool { !onboarded && following.isFollowing && !AppClock.isDemo }

    private var sections: [AppSection] {
        AppSection.allCases.filter {
            ($0 != .meditate || showMeditation) && ($0 != .sleep || showSleep) && ($0 != .activity || showActivity)
                && ($0 != .weight || showWeight)
        }
    }

    /// The body comes in parts, so each is small enough for the compiler to check in time.
    var body: some View {
        covers
            .task {
                // First launch asks for the plan and check-ins. Demo runs skip it unless asked to show it.
                // Someone who came to follow a partner isn't asked to make a plan of their own.
                if (!onboarded && !AppClock.isDemo && !following.isFollowing) || AppClock.has("-onboarding") { showOnboarding = true }
                handlePending()
                refreshSystemHooks()
                // Start reading sleep, activity and weight now, so they're there when their sections are opened.
                if showSleep { Task { await SleepData.refresh() } }
                if showActivity { Task { await ActivityHealth.shared.refresh() } }
                if showWeight { Task { await WeightHealth.shared.refresh() } }
                // Shared first launches that couldn't be sent yet (testing builds only).
                Task { await TesterUploads.shared.flush() }
                // Partners get the latest; the people this iPhone follows are checked for theirs.
                Task { await Sharing.shared.sendIfDue() }
                Task { await following.refreshAll() }
            }
            .task(id: toast) {
                guard toast != nil else { return }
                try? await Task.sleep(for: .seconds(4))
                toast = nil
            }
            .onChange(of: actions.pending) { _, _ in handlePending() }
            .onChange(of: entries.count) { _, _ in
                refreshSystemHooks()
                Task { await Sharing.shared.sendIfDue(force: true) }
            }
            // Opening an invite on a fresh install goes straight to their Deets, not first launch.
            .onChange(of: following.shares.count) { _, _ in
                if !onboarded && following.isFollowing { showOnboarding = false }
            }
            .onChange(of: overrides.count) { _, _ in refreshSystemHooks() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    refreshSystemHooks()
                    if showSleep { Task { await SleepData.refresh() } }
                    if showActivity { Task { await ActivityHealth.shared.refresh() } }
                    if showWeight { Task { await WeightHealth.shared.refresh() } }
                    Task { await Sharing.shared.sendIfDue() }
                    Task { await following.refreshAll() }
                }
            }
    }

    /// The sections (or the Deets being followed) with the bar along the bottom.
    private var screen: some View {
        VStack(spacing: 0) {
            if followOnly, let shown = following.showing ?? following.shares.first {
                FollowedView(share: shown, onTrackYourself: { showOnboarding = true })
            } else {
                Group {
                    switch section {
                    case .drinks: drinks
                    case .meditate: MeditationView()
                    case .sleep: SleepView()
                    case .activity: ActivityView()
                    case .weight: WeightView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // With only Drinks turned on there's nothing to switch to, so no bar.
                if sections.count > 1 {
                    SectionBar(section: $section, sections: sections)
                }
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .onChange(of: showMeditation) { _, on in
            if !on && section == .meditate { section = .drinks }
        }
        .onChange(of: showSleep) { _, on in
            if !on && section == .sleep { section = .drinks }
        }
        .onChange(of: showActivity) { _, on in
            if !on && section == .activity { section = .drinks }
        }
        .onChange(of: showWeight) { _, on in
            if !on && section == .weight { section = .drinks }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                ToastView(text: toast, onUndo: undo)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 170)
            }
        }
        .animation(.easeOut(duration: 0.2), value: toast)
    }

    /// Log a drink, Settings, and someone's shared Deets.
    private var presented: some View {
        screen
            .sheet(item: $logRequest) { request in LogView(initialDay: request.day) }
            .sheet(isPresented: $showSettings, onDismiss: {
                // Make a plan from Settings opens once Settings has closed.
                if planMakerAfterSettings { planMakerAfterSettings = false; showPlanMaker = true }
                if adjustAfterSettings { adjustAfterSettings = false; adjusting = PlanRecordStore.current(records)?.record }
                if let shared = sharedAfterSettings { sharedAfterSettings = nil; following.showing = shared }
            }) {
                SettingsView(onMakePlan: { planMakerAfterSettings = true; showSettings = false },
                             onAdjustPlan: { adjustAfterSettings = true; showSettings = false },
                             onOpenShared: { (f: FollowedShare) in sharedAfterSettings = f; showSettings = false })
            }
            .fullScreenCover(item: sharedCover) { (f: FollowedShare) in
                FollowedView(share: f, onDone: { following.showing = nil })
            }
            .alert(following.problem ?? "", isPresented: problemShown) {
                Button("OK", role: .cancel) {}
            }
    }

    /// Someone's shared Deets over this iPhone's own (unless following is all it does).
    private var sharedCover: Binding<FollowedShare?> {
        Binding<FollowedShare?>(
            get: { followOnly ? nil : following.showing },
            set: { following.showing = $0 })
    }

    private var problemShown: Binding<Bool> {
        Binding<Bool>(
            get: { following.problem != nil },
            set: { if !$0 { following.problem = nil } })
    }

    /// Check-ins, first launch and the plan maker.
    private var covers: some View {
        presented
            .sheet(item: $checkIn) { request in CheckInView(from: request.from, through: request.through) }
            .fullScreenCover(isPresented: $showOnboarding, onDismiss: { refreshSystemHooks(); tab = .today }) {
                FirstLaunchView(includeCheckIns: true)
            }
            .fullScreenCover(isPresented: $showPlanMaker, onDismiss: { tab = .today }) { FirstLaunchView(includeCheckIns: false) }
            .fullScreenCover(item: $adjusting, onDismiss: { tab = .today }) { record in
                if let plan = record.plan {
                    FirstLaunchView(editing: plan, answers: record.answers)
                }
            }
    }

    /// Today, History and Trends: their names along the top (with Settings or the year beside
    /// them), and a sideways swipe between them.
    private var drinks: some View {
        let today = AppClock.today
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                DrinksTabs(tab: $tab)
                Spacer(minLength: 8)
                switch tab {
                case .today:
                    Button { showSettings = true } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 18, weight: .light))
                            .frame(width: 44, height: 44, alignment: .trailing)
                    }
                    .accessibilityLabel("Settings")
                case .history:
                    YearPicker(year: $historyYear, first: min(entries.totals.firstDay?.year ?? today.year, today.year),
                               last: today.year)
                case .trends:
                    Text(String(today.year)).font(.system(size: 15, weight: .light)).foregroundStyle(Theme.muted)
                }
            }
            .foregroundStyle(Theme.ink)
            .frame(height: 44)
            .padding(.horizontal, 24)

            TabView(selection: $tab) {
                TodayView(onLog: { logRequest = LogRequest(day: AppClock.today) },
                          onMakePlan: { showPlanMaker = true },
                          onAdjustPlan: { adjusting = PlanRecordStore.current(records)?.record })
                    .tag(AppTab.today)
                HistoryView(year: $historyYear, onLog: { logRequest = LogRequest(day: $0) })
                    .tag(AppTab.history)
                TrendsView()
                    .tag(AppTab.trends)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
    }

    /// A quick action logs straight away (with Undo); a check-in opens Log a drink (one day)
    /// or the day-by-day list (a week or month).
    private func handlePending() {
        guard let action = actions.pending else { return }
        actions.pending = nil
        switch action {
        case .log(let recipe):
            section = .drinks
            tab = .today
            logRequest = nil
            let entry = Entry(day: AppClock.today, recipe: recipe)
            context.insert(entry)
            try? context.save()
            lastEntry = entry
            toast = "\(recipe.name) · \(Format.amount(entry.standardDrinks)) added to today"
        case .checkIn(let from, let through):
            section = .drinks
            logRequest = nil
            showSettings = false
            // One night opens Log a drink, unless the plan has rules to ask about too.
            if from == through && PlanRecordStore.checkInRules(PlanRecordStore.current(records)?.plan).isEmpty {
                logRequest = LogRequest(day: from)
            } else {
                checkIn = CheckInRequest(from: from, through: through)
            }
        }
    }

    private func undo() {
        if let lastEntry {
            context.delete(lastEntry)
            try? context.save()
        }
        lastEntry = nil
        toast = nil
    }

    /// Keep the Home Screen quick actions and the reminder schedule in step with the data.
    private func refreshSystemHooks() {
        guard !AppClock.isDemo else { return }
        let units = VolumeUnit(rawValue: unitsRaw) ?? .oz
        QuickActions.update(UsualStore.current(entries: entries, overrides: overrides), units: units)
        let frequency = CheckInFrequency(rawValue: frequencyRaw) ?? .none
        if frequency == .none {
            CheckIns.cancel()
        } else {
            CheckIns.schedule(frequency, bedtimeMinutes: bedtimeMinutes, totals: entries.totals)
        }
    }
}

/// "Today  History  Trends" at the top of Drinks: the page you're on is dark, the others grey.
struct DrinksTabs: View {
    @Binding var tab: AppTab
    var tabs: [AppTab] = AppTab.allCases

    var body: some View {
        HStack(spacing: 16) {
            ForEach(tabs, id: \.self) { item in
                Button { withAnimation(.easeOut(duration: 0.3)) { tab = item } } label: {
                    Text(item.rawValue)
                        .font(.system(size: 17, weight: tab == item ? .semibold : .regular))
                        .foregroundStyle(tab == item ? Theme.ink : Theme.muted)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.rawValue)
                .accessibilityAddTraits(tab == item ? .isSelected : [])
            }
        }
    }
}

/// The sections along the bottom; the one you're in has a dot in its color.
struct SectionBar: View {
    @Binding var section: AppSection
    let sections: [AppSection]

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack {
                ForEach(sections, id: \.self) { item in
                    Button { section = item } label: {
                        VStack(spacing: 5) {
                            Text(item.rawValue)
                                .font(.system(size: 13, weight: section == item ? .medium : .regular))
                                .foregroundStyle(section == item ? Theme.ink : Theme.muted)
                            Circle()
                                .fill(section == item ? item.color : Color.clear)
                                .frame(width: 4, height: 4)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.rawValue)
                    .accessibilityAddTraits(section == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
        }
        .background(Theme.paper)
    }
}
