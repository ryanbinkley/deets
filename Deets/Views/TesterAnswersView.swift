import SwiftUI
import DeetsCore

/// For the developer, in testing builds (press and hold "Settings"): every first launch testers chose
/// to share, newest first. Each shows what they said beside how Deets read it, what they corrected,
/// and the plan suggested and chosen. Export saves them all as JSON for tuning the reading.
struct TesterAnswersView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var logs: [OnboardingLog] = []
    @State private var loading = true
    @State private var problem: String?
    @State private var userID: String?
    @State private var exportURL: URL?

    var body: some View {
        NavigationStack {
            List {
                if loading {
                    ProgressView()
                } else if let problem {
                    Section("Couldn’t load tester answers") {
                        Text(problem).font(.system(size: 14, weight: .light))
                        Text("Only the developer’s iCloud account can read these. If this is you, finish the iCloud setup in docs/TESTER_ANSWERS.md, giving this account the DeetsDeveloper role.")
                            .font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                        if let userID {
                            Text("This iCloud account: \(userID)").font(.system(size: 13, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                } else if logs.isEmpty {
                    Text("No shared first launches yet.").foregroundStyle(Theme.muted)
                }
                if TesterUploads.pendingCount > 0 {
                    Text("\(TesterUploads.pendingCount) from this phone still waiting to be sent.")
                        .font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
                ForEach(logs, id: \.id) { log in
                    NavigationLink { TesterLogDetail(log: log) } label: { TesterLogRow(log: log) }
                }
                if problem == nil, let userID {
                    Section {
                        Text("This iCloud account: \(userID)").font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                            .foregroundStyle(Theme.muted)
                    } footer: {
                        Text("Only accounts with the DeetsDeveloper role see everyone’s answers; others see only their own.")
                    }
                }
            }
            .navigationTitle("Tester answers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                if let exportURL {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: exportURL) { Label("Export", systemImage: "square.and.arrow.up") }
                    }
                }
            }
            .task { await load() }
            .refreshable { await load() }
        }
    }

    private func load() async {
        await TesterUploads.shared.flush()
        userID = await TesterLogs.userRecordName()
        do {
            logs = try await TesterLogs.fetchAll()
            problem = nil
            exportURL = writeExport(logs)
        } catch {
            problem = error.localizedDescription
        }
        loading = false
    }

    private func writeExport(_ logs: [OnboardingLog]) -> URL? {
        guard !logs.isEmpty, let data = try? OnboardingLog.encoder.encode(logs) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("deets-tester-answers.json")
        return (try? data.write(to: url)) == nil ? nil : url
    }
}

private struct TesterLogRow: View {
    let log: OnboardingLog

    var body: some View {
        let first = log.readings.first
        let week = (log.heard ?? first?.profile)?.week.total ?? 0
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(log.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 15))
                Spacer()
                Text(log.build).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
            }
            Text(log.answers.frequency.isEmpty ? log.answers.relationship : log.answers.frequency)
                .font(.system(size: 13, weight: .light)).lineLimit(2)
            Text(details(week: week, first: first))
                .font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
        }
        .padding(.vertical, 4)
    }

    /// "14.2 a week · Apple Intelligence · 1 correction · steps"
    private func details(week: Double, first: OnboardingLog.Reading?) -> String {
        var parts = ["\(Format.amount(week)) a week"]
        parts.append(first?.usedAppleIntelligence == true ? "Apple Intelligence" : "built-in reader")
        let corrections = log.readings.count - 1
        if corrections > 0 { parts.append("\(corrections) correction\(corrections == 1 ? "" : "s")") }
        parts.append(log.approach)
        if let f = log.planFeedback, !f.isEmpty { parts.append("feedback") }
        return parts.joined(separator: " · ")
    }
}

/// One shared first launch: their words on the left of each pair, our reading under it.
struct TesterLogDetail: View {
    let log: OnboardingLog

    var body: some View {
        List {
            if let feedback = log.planFeedback, !feedback.isEmpty {
                Section("What they said about the plan") {
                    Text(feedback).font(.system(size: 16, weight: .light)).textSelection(.enabled)
                }
            }
            Section("Their answers") {
                ForEach(Question.all.indices, id: \.self) { i in
                    pair(Question.all[i].text, log.answers[keyPath: Question.all[i].keyPath])
                }
                if !log.answers.average.isEmpty { pair("Describe an average day or week. (older builds)", log.answers.average) }
            }
            ForEach(Array(log.readings.enumerated()), id: \.offset) { i, r in
                Section(i == 0 ? "First reading" : "Reading after “Not quite”") {
                    if !r.correction.isEmpty { pair("They said we got wrong", r.correction) }
                    pair("Read by", (r.usedAppleIntelligence ? "Apple Intelligence" : "Built-in reader") + " in \(String(format: "%.1f", r.seconds)) s")
                    reading(r.profile)
                }
            }
            Section("What they confirmed") {
                if let heard = log.heard {
                    pair("Week", "\(Format.amount(heard.week.total)) standard drinks · " + heard.math)
                }
                pair("− / + taps", log.nudges == 0 ? "none" : (log.nudges > 0 ? "+\(log.nudges)" : "\(log.nudges)"))
                if let h = log.history {
                    pair("Logged history used instead", week(h.days))
                }
                pair("Morning drinking or shakiness", log.safetyYes ? "Yes, sometimes" : "No")
            }
            Section("Plan") {
                pair("Approach", log.approach)
                pair("We suggested", describe(log.suggested))
                pair("They started", describe(log.chosen))
                ForEach(Array(log.customRules.enumerated()), id: \.offset) { _, rule in
                    pair("Custom rule: “\(rule.text)”", rule.outcome)
                }
            }
            Section {
                Button("Copy this as JSON") { UIPasteboard.general.string = log.json() }
            }
        }
        .navigationTitle(log.createdAt.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func pair(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted)
            Text(value.isEmpty ? "—" : value).font(.system(size: 15, weight: .light)).textSelection(.enabled)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private func reading(_ p: DrinkingProfile) -> some View {
        pair("Summary", p.summary)
        pair("Usual week (drinks as they'd count them)", drinks(p.days))
        pair("In standard drinks", "\(Format.amount(p.week.total)) a week · " + week(p.week.days))
        pair("Bigger nights", p.biggerNightsPerMonth > 0
             ? "\(Format.plain(p.biggerNightsPerMonth)) a month, \(Format.amount(p.biggerNightExtra)) extra standard drinks each" : "none")
        pair("Times they drink more", p.occasions.isEmpty ? "none"
             : p.occasions.map { "\($0.name): \($0.from.shortTitle)–\($0.to.shortTitle), ×\(Format.plain($0.multiplier))" }.joined(separator: "\n"))
        pair("Want", p.want)
    }

    private static let dayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    private func drinks(_ days: [DayDrinks]) -> String {
        days.enumerated().map { i, d in
            let parts = Serving.allCases.compactMap { k -> String? in
                guard let n = d.counts[k], n > 0 else { return nil }
                return "\(n) \(k.noun(n))"
            }
            return "\(Self.dayNames[i]): " + (parts.isEmpty ? "none" : parts.joined(separator: ", "))
        }.joined(separator: "\n")
    }

    private func week(_ days: [Double]) -> String {
        days.enumerated().map { i, v in "\(Self.dayNames[i]) \(Format.amount(v))" }.joined(separator: " · ")
    }

    private func describe(_ plan: DrinkingPlan?) -> String {
        guard let plan else { return "—" }
        switch plan {
        case .steps(let p):
            return PlanSuggestion.text(for: p).suggest + " Over \(p.totalWeeks) weeks." + (p.gentleOnly ? " Gentle." : "")
                + (p.occasionKeep < 1 ? " Occasions at \(Int((p.occasionKeep * 100).rounded()))%." : "")
        case .rules(let r):
            var s = PlanSuggestion.text(for: r).suggest
            if let limit = r.dailyLimit { s += " No more than \(Format.plain(limit)) on any day." }
            if !r.stretches.isEmpty { s += " Dry: " + r.stretches.map(\.name).joined(separator: ", ") + "." }
            if !r.habits.isEmpty { s += " Also: " + r.habits.map(\.text).joined(separator: "; ") + "." }
            return s
        case .steady(let s):
            return "Maintain \(Format.amount(s.weekly)) a week with \(s.dryDays) dry days (guess was \(Format.amount(s.guess.total)))."
        }
    }
}
