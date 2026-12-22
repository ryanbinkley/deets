import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import AuthenticationServices
import DeetsCore

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var plans: [YearPlan]
    @Query(sort: \Entry.loggedAt, order: .reverse) private var entries: [Entry]
    @Query private var overrides: [UsualOverride]
    @Query private var records: [PlanRecord]
    @AppStorage("units") private var unitsRaw = VolumeUnit.oz.rawValue
    @AppStorage("showWHO") private var showWHO = true
    @AppStorage("showMeditation") private var showMeditation = true
    @AppStorage("showSleep") private var showSleep = true
    @AppStorage("showActivity") private var showActivity = true
    @AppStorage("showWeight") private var showWeight = true
    @Environment(\.webAuthenticationSession) private var webAuth
    @ObservedObject private var oura = OuraLink.shared
    @AppStorage("checkInFrequency") private var frequencyRaw = CheckInFrequency.none.rawValue
    @AppStorage("bedtimeMinutes") private var bedtimeMinutes = Bedtime.defaultMinutes

    @State private var planText = ""
    @State private var importing = false
    @State private var exporting = false
    @State private var message: String?
    @State private var editingUsual: UsualEdit?
    @FocusState private var planFocused: Bool
    @State private var confirmStop = false
    @State private var showTesterAnswers = false
    /// "Next check-in: tonight at 9:30 PM", or why there isn't one.
    @State private var nextCheckIn = ""
    var onMakePlan: () -> Void = {}
    var onAdjustPlan: () -> Void = {}
    var onOpenShared: (FollowedShare) -> Void = { (_: FollowedShare) in }
    @ObservedObject private var sharing = Sharing.shared
    @ObservedObject private var following = Following.shared
    @State private var showSharing = false

    private var year: Int { AppClock.today.year }
    private var units: VolumeUnit { VolumeUnit(rawValue: unitsRaw) ?? .oz }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Settings").font(.system(size: 17, weight: .semibold))
                        // The developer's way in to what testers shared (testing builds only).
                        .onLongPressGesture(minimumDuration: 1.5) {
                            if Testing.isTestingBuild { showTesterAnswers = true }
                        }
                    Spacer()
                    Button("Done") {
                        savePlan()
                        dismiss()
                    }
                    .font(.system(size: 17))
                    .frame(minHeight: 44)
                }
                .foregroundStyle(Theme.ink)

                group("Plan") {
                    if let current = PlanRecordStore.current(records) {
                        row(current.plan.kindTitle) {
                            Text("since \(current.plan.start.shortTitle)").foregroundStyle(Theme.muted)
                        }
                        Button(action: onAdjustPlan) {
                            row("Adjust this plan") { chevron }
                        }
                        .buttonStyle(.plain)
                        Button(action: onMakePlan) {
                            row("Make a new plan") { chevron }
                        }
                        .buttonStyle(.plain)
                        Button { confirmStop = true } label: {
                            row("Stop following this plan") { EmptyView() }
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button(action: onMakePlan) {
                            row("Make a plan") { chevron }
                        }
                        .buttonStyle(.plain)
                    }
                    row("\(String(year)) plan") {
                        TextField("250", text: $planText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(Theme.muted)
                            .frame(width: 100)
                            .focused($planFocused)
                            .onSubmit(savePlan)
                    }
                    row("Spread") { Text("Evenly").foregroundStyle(Theme.muted) }
                    row("Show WHO low-risk line") {
                        Toggle("Show WHO low-risk line", isOn: $showWHO).labelsHidden().tint(Theme.ink)
                    }
                }

                group("The Usual") {
                    ForEach(UsualStore.current(entries: entries, overrides: overrides), id: \.self) { recipe in
                        Button { editingUsual = UsualEdit(recipe: recipe) } label: {
                            row(recipe.name) {
                                HStack(spacing: 10) {
                                    Text("\(Volume.label(ml: recipe.volumeML, unit: units)) · \(Format.abv(recipe.abv))")
                                        .foregroundStyle(Theme.muted)
                                    chevron
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                group("Data") {
                    row("iCloud sync") { Text("On").foregroundStyle(Theme.muted) }
                    Button { importing = true } label: { row("Import from DrinkControl") { chevron } }
                        .buttonStyle(.plain)
                    Button { exporting = true } label: { row("Export CSV") { chevron } }
                        .buttonStyle(.plain)
                }

                group("Check-in") {
                    row("Check-in") {
                        Picker("Check-in", selection: Binding(get: { frequency }, set: setFrequency)) {
                            ForEach(CheckInFrequency.allCases, id: \.self) { option in
                                Text(option.title).tag(option)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.muted)
                    }
                    if frequency != .none {
                        row("Bedtime") {
                            DatePicker("Bedtime", selection: Binding(
                                get: { Bedtime.date(bedtimeMinutes) },
                                set: { bedtimeMinutes = Bedtime.minutes($0); reschedule() }),
                                       displayedComponents: .hourAndMinute)
                                .labelsHidden()
                        }
                    }
                }
                Text(frequency == .none
                     ? "Turn on a bedtime prompt that asks whether you drank and lets you log it."
                     : "\(frequency.detail): asks whether you drank and lets you log it.")
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 8)
                if !nextCheckIn.isEmpty {
                    Text(nextCheckIn)
                        .font(.system(size: 12))
                        .foregroundStyle(nextCheckIn.hasPrefix("Next") ? Theme.ink : Theme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }

                if Testing.isTestingBuild {
                    group("Testing") {
                        Text("While JoshDeets is in testing, your answers to the first-launch questions, how JoshDeets read them and the plan you chose are shared with its developer, not linked to your name. Nothing else is shared.")
                            .font(.system(size: 12, weight: .light))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 8)
                    }
                }

                group("Sections") {
                    row("Meditation") {
                        Toggle("Meditation", isOn: $showMeditation).labelsHidden().tint(Theme.ink)
                    }
                    row("Sleep") {
                        Toggle("Sleep", isOn: $showSleep).labelsHidden().tint(Theme.ink)
                    }
                    row("Activity") {
                        Toggle("Activity", isOn: $showActivity).labelsHidden().tint(Theme.ink)
                    }
                    row("Weight") {
                        Toggle("Weight", isOn: $showWeight).labelsHidden().tint(Theme.ink)
                    }
                }
                Text("Meditation, Sleep, Activity and Weight read from Apple Health. What they read stays on your iPhone and isn’t copied to iCloud. If you share them with someone, their copy is sealed so only their iPhone can open it.")
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)

                if oura.isAvailable {
                    group("Oura") {
                        row(oura.isConnected ? "Connected" : "Oura account") {
                            if oura.isConnected {
                                Button("Disconnect") { oura.disconnect() }
                                    .foregroundStyle(Theme.muted)
                            } else {
                                Button(oura.busy ? "Connecting…" : "Connect Oura") {
                                    Task { await oura.connect(using: webAuth) }
                                }
                                .disabled(oura.busy)
                                .foregroundStyle(Theme.ink)
                            }
                        }
                    }
                    Text(oura.problem ?? "Adds sleep score, restfulness and HRV to Sleep. Signing in goes through JoshDeets’ small helper; your sleep comes straight from Oura to this iPhone and isn’t kept anywhere else.")
                        .font(.system(size: 12, weight: .light))
                        .foregroundStyle(oura.problem == nil ? Theme.muted : Theme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }

                if sharing.isAvailable {
                    group("Sharing") {
                        Button { showSharing = true } label: {
                            row("Share your Deets") {
                                HStack(spacing: 10) {
                                    let count = sharing.partners.filter { (p: SharePartner) -> Bool in !p.ended }.count
                                    if count > 0 { Text(count == 1 ? "1 person" : "\(count) people").foregroundStyle(Theme.muted) }
                                    chevron
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("ShareYourDeets")
                        ForEach(following.shares) { (f: FollowedShare) in
                            Button { onOpenShared(f) } label: {
                                row(f.name) {
                                    HStack(spacing: 10) {
                                        Text(f.ended ? "Stopped sharing" : "Shared with you").foregroundStyle(Theme.muted)
                                        chevron
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("Let someone you trust see your stats, read-only, to keep you on track.")
                        .font(.system(size: 12, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }

                group("General") {
                    row("Units") {
                        Picker("Units", selection: $unitsRaw) {
                            Text("oz").tag(VolumeUnit.oz.rawValue)
                            Text("ml").tag(VolumeUnit.ml.rawValue)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 110)
                    }
                }

                // The policy, terms and help pages live on JoshDeets' server (the sharing host).
                if let host = ShareAPI.host {
                    group("About") {
                        webRow("Privacy policy", "https://\(host)/privacy")
                        webRow("Terms of use", "https://\(host)/terms")
                        webRow("Support", "https://\(host)/support")
                    }
                }

                Text("1 standard drink = 10 g of pure alcohol (WHO). Days with nothing logged count as dry. \(entries.count) entries. \(Self.version)")
                    .font(.system(size: 12, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 18)
                    .padding(.bottom, 40)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.paper.ignoresSafeArea())
        .onAppear { planText = Format.plain(PlanStore.amount(for: year, in: plans)) }
        .onChange(of: planFocused) { _, focused in if !focused { savePlan() } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText, .text, .data]) { result in
            handleImport(result)
        }
        .fileExporter(isPresented: $exporting, document: CSVDocument(text: Exporter.csv(entries)),
                      contentType: .commaSeparatedText, defaultFilename: "deets-export") { _ in }
        .sheet(item: $editingUsual) { edit in DrinkEditor(mode: .usual(edit.recipe)) }
        .sheet(isPresented: $showTesterAnswers) { TesterAnswersView() }
        .sheet(isPresented: $showSharing) { SharingView() }
        .task { await loadNextCheckIn() }
        .onChange(of: frequencyRaw) { _, _ in Task { await loadNextCheckIn() } }
        .confirmationDialog("Stop following this plan?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop following it", role: .destructive) {
                for r in records { context.delete(r) }
                try? context.save()
            }
        } message: {
            Text("Today goes back to your \(String(year)) plan. Everything you’ve logged stays.")
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    /// "JoshDeets 1.0 (275)".
    private static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? ""
        let build = info["CFBundleVersion"] as? String ?? ""
        return "JoshDeets \(short) (\(build))."
    }

    /// A row that opens a page in Safari.
    @ViewBuilder
    private func webRow(_ label: String, _ address: String) -> some View {
        if let url = URL(string: address) {
            Link(destination: url) {
                row(label) {
                    Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .light))
            .foregroundStyle(Theme.muted)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(title).padding(.bottom, 6)
            Hairline()
            content()
        }
        .padding(.top, 22)
    }

    private func row<Trailing: View>(_ label: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(label).font(.system(size: 16, weight: .light)).foregroundStyle(Theme.ink)
                Spacer()
                trailing().font(.system(size: 15, weight: .light))
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
            Hairline()
        }
    }

    private var frequency: CheckInFrequency { CheckInFrequency(rawValue: frequencyRaw) ?? .none }

    private func setFrequency(_ new: CheckInFrequency) {
        guard new != .none else {
            frequencyRaw = new.rawValue
            CheckIns.cancel()
            return
        }
        Task { @MainActor in
            if await CheckIns.requestPermission() {
                frequencyRaw = new.rawValue
                reschedule()
            } else {
                frequencyRaw = CheckInFrequency.none.rawValue
                message = "To get check-ins, allow notifications for JoshDeets in the Settings app."
            }
        }
    }

    private func reschedule() {
        guard frequency != .none else { return }
        CheckIns.schedule(frequency, bedtimeMinutes: bedtimeMinutes, totals: entries.totals)
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            await loadNextCheckIn()
        }
    }

    private func loadNextCheckIn() async {
        guard frequency != .none else { nextCheckIn = ""; return }
        guard await CheckIns.allowed() else {
            nextCheckIn = "Notifications are off for JoshDeets. Turn them on in the Settings app → Notifications → JoshDeets."
            return
        }
        guard let next = await CheckIns.next() else {
            nextCheckIn = "No check-in is scheduled yet. It will be set up the next time you open JoshDeets."
            return
        }
        let time = next.formatted(date: .omitted, time: .shortened)
        let day: String
        if Calendar.current.isDateInToday(next) { day = "tonight" }
        else if Calendar.current.isDateInTomorrow(next) { day = "tomorrow" }
        else { day = next.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) }
        nextCheckIn = "Next check-in: \(day) at \(time)."
    }

    private func savePlan() {
        guard let value = Double(planText.replacingOccurrences(of: ",", with: "")), value > 0 else { return }
        PlanStore.set(value, for: year, in: plans, context: context)
    }

    private func handleImport(_ result: Result<URL, Error>) {
        do {
            let outcome = try HistoryImport.run(try result.get(), existing: entries, context: context)
            if outcome.added == outcome.found {
                message = "Imported \(outcome.added) entries (\(Format.amount(outcome.standardDrinks)) standard drinks)."
            } else {
                message = "Imported \(outcome.added) new entries. \(outcome.found - outcome.added) were already in JoshDeets."
            }
        } catch {
            message = error.localizedDescription
        }
    }
}

enum Exporter {
    static func csv(_ entries: [Entry]) -> String {
        var lines = ["date,kind,name,volume_ml,abv_percent,count,standard_drinks,note"]
        for e in entries.sorted(by: { $0.dayKey < $1.dayKey }) {
            let note = "\"" + e.note.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            lines.append([e.dayKey, e.kindRaw, e.name, String(format: "%.0f", e.volumeML), String(format: "%.1f", e.abv),
                          String(e.count), String(format: "%.2f", e.standardDrinks), note].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
