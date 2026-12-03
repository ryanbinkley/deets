import SwiftUI
import SwiftData
import DeetsCore

enum AppTab: String, CaseIterable {
    case today = "Today", history = "History", trends = "Trends"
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
    @AppStorage("units") private var unitsRaw = VolumeUnit.oz.rawValue
    @AppStorage("checkInFrequency") private var frequencyRaw = CheckInFrequency.none.rawValue
    @AppStorage("bedtimeMinutes") private var bedtimeMinutes = Bedtime.defaultMinutes
    @AppStorage("onboarded") private var onboarded = false

    @State private var tab: AppTab = .today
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

    var body: some View {
        VStack(spacing: 0) {
            // Swipe sideways between Today, History and Trends (or tap the tab bar).
            TabView(selection: $tab) {
                TodayView(onLog: { logRequest = LogRequest(day: AppClock.today) },
                          onSettings: { showSettings = true },
                          onMakePlan: { showPlanMaker = true },
                          onAdjustPlan: { adjusting = PlanRecordStore.current(records)?.record })
                    .tag(AppTab.today)
                HistoryView(onLog: { logRequest = LogRequest(day: $0) })
                    .tag(AppTab.history)
                TrendsView()
                    .tag(AppTab.trends)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            TabBar(tab: $tab)
        }
        .background(Theme.paper.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if let toast {
                ToastView(text: toast, onUndo: undo)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 170)
            }
        }
        .animation(.easeOut(duration: 0.2), value: toast)
        .sheet(item: $logRequest) { request in LogView(initialDay: request.day) }
        .sheet(isPresented: $showSettings, onDismiss: {
            // Make a plan from Settings opens once Settings has closed.
            if planMakerAfterSettings { planMakerAfterSettings = false; showPlanMaker = true }
            if adjustAfterSettings { adjustAfterSettings = false; adjusting = PlanRecordStore.current(records)?.record }
        }) {
            SettingsView(onMakePlan: { planMakerAfterSettings = true; showSettings = false },
                         onAdjustPlan: { adjustAfterSettings = true; showSettings = false })
        }
        .sheet(item: $checkIn) { request in CheckInView(from: request.from, through: request.through) }
        .fullScreenCover(isPresented: $showOnboarding, onDismiss: refreshSystemHooks) { FirstLaunchView(includeCheckIns: true) }
        .fullScreenCover(isPresented: $showPlanMaker) { FirstLaunchView(includeCheckIns: false) }
        .fullScreenCover(item: $adjusting) { record in
            if let plan = record.plan {
                FirstLaunchView(editing: plan, answers: record.answers)
            }
        }
        .task {
            // First launch asks for the plan and check-ins. Demo runs skip it unless asked to show it.
            if (!onboarded && !AppClock.isDemo) || AppClock.has("-onboarding") { showOnboarding = true }
            handlePending()
            refreshSystemHooks()
            // Shared first launches that couldn't be sent yet (testing builds only).
            Task { await TesterUploads.shared.flush() }
        }
        .task(id: toast) {
            guard toast != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            toast = nil
        }
        .onChange(of: actions.pending) { _, _ in handlePending() }
        .onChange(of: entries.count) { _, _ in refreshSystemHooks() }
        .onChange(of: overrides.count) { _, _ in refreshSystemHooks() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshSystemHooks() }
        }
    }

    /// A quick action logs straight away (with Undo); a check-in opens Log a drink (one day)
    /// or the day-by-day list (a week or month).
    private func handlePending() {
        guard let action = actions.pending else { return }
        actions.pending = nil
        switch action {
        case .log(let recipe):
            tab = .today
            logRequest = nil
            let entry = Entry(day: AppClock.today, recipe: recipe)
            context.insert(entry)
            try? context.save()
            lastEntry = entry
            toast = "\(recipe.name) · \(Format.amount(entry.standardDrinks)) added to today"
        case .checkIn(let from, let through):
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

struct TabBar: View {
    @Binding var tab: AppTab

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack {
                ForEach(AppTab.allCases, id: \.self) { item in
                    Button { withAnimation(.easeOut(duration: 0.3)) { tab = item } } label: {
                        VStack(spacing: 5) {
                            Text(item.rawValue)
                                .font(.system(size: 13, weight: tab == item ? .medium : .regular))
                                .foregroundStyle(tab == item ? Theme.ink : Theme.muted)
                            Circle()
                                .fill(tab == item ? Theme.accent : Color.clear)
                                .frame(width: 4, height: 4)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.rawValue)
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
        }
        .background(Theme.paper)
    }
}
