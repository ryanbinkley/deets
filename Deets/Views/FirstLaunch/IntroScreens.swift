import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import DeetsCore

/// A scrolling screen body with the buttons pinned to the bottom.
struct FlowScreen<Content: View, Buttons: View>: View {
    @ViewBuilder let content: () -> Content
    @ViewBuilder let buttons: () -> Buttons

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content()
                    .padding(.horizontal, 24)
                    .padding(.top, 20)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            buttons()
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 12)
        }
    }
}

// MARK: - A standard drink

struct StandardDrinkScreen: View {
    let model: FirstLaunchModel
    @State private var shown = false

    private struct Glass {
        let name: String
        let fill: String
        let stroke: String
        let drinks: Double
    }

    private let small = [
        Glass(name: "A small glass\nof wine", fill: "M16.6 24h26.8c-1.4 10-6.4 16-13.4 16s-12-6-13.4-16z",
              stroke: "M14 10h32c0 20-6 30-16 30S14 30 14 10zM30 40v24M21 66h18", drinks: 1),
        Glass(name: "A small beer", fill: "M22.3 34h15.4l-1.6 32H23.9z", stroke: "M21 22h18l-2 44H23zM21 28h18", drinks: 1),
        Glass(name: "A single shot", fill: "M23.6 52h12.8l-1 14H24.6z", stroke: "M22 44h16l-1.6 22H23.6z", drinks: 1),
    ]
    private let big = [
        Glass(name: "A generous pour", fill: "M11.4 18h37.2c-1.6 14-8.2 22-18.6 22S13 32 11.4 18z",
              stroke: "M10 6h40c0 24-7.5 34-20 34S10 30 10 6zM30 40v24M20 66h20", drinks: 2.5),
        Glass(name: "A pint of IPA", fill: "M17.2 18h25.6l-2.6 48H19.8z", stroke: "M16 8h28l-3.4 58H19.4zM16.5 14h27", drinks: 2.5),
        Glass(name: "A martini", fill: "M17.5 18h25L30 33z", stroke: "M10 10h40L30 34zM30 34v30M21 66h18", drinks: 2),
    ]

    var body: some View {
        FlowScreen {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle(label: "Before we start", title: "One standard drink")
                Text("Drinks come in every size and strength. To compare them fairly, Deets counts in standard drinks, the measure used by the World Health Organization (WHO), the United Nations’ health agency.")
                    .font(.system(size: 15, weight: .light))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
                glasses(small, delay: 0.2)
                    .padding(.top, 26)
                Text("Each holds the same amount of pure alcohol: 10 grams.")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .padding(.top, 14)
                Hairline().padding(.top, 26)
                SectionLabel("Bigger than they look").padding(.top, 18)
                glasses(big, delay: 0.8)
                    .padding(.top, 14)
            }
        } buttons: {
            PrimaryButton(title: "Next") {
                model.go(Testing.isTestingBuild && !Testing.hasChosen ? .testing : .ask(0))
            }
        }
        .onAppear { shown = true }
    }

    private func glasses(_ list: [Glass], delay: Double) -> some View {
        HStack(alignment: .top, spacing: 8) {
            ForEach(Array(list.enumerated()), id: \.offset) { i, g in
                VStack(spacing: 10) {
                    GlassDrawing(fill: g.fill, stroke: g.stroke)
                    DrinkDots(amount: g.drinks, shown: shown, delay: delay + Double(i) * 0.15)
                    Text(g.name)
                        .font(.system(size: 13, weight: .light))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(g.name.replacingOccurrences(of: "\n", with: " ")): \(Format.plain(g.drinks)) standard \(g.drinks == 1 ? "drink" : "drinks")")
            }
        }
    }
}

/// One orange dot per standard drink; a part drink is a smaller dot. They pop in one by one.
struct DrinkDots: View {
    let amount: Double
    let shown: Bool
    let delay: Double

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<Int(amount.rounded(.up)), id: \.self) { k in
                let whole = Double(k + 1) <= amount
                Circle().fill(Theme.accent)
                    .frame(width: whole ? 10 : 6, height: whole ? 10 : 6)
                    .scaleEffect(shown ? 1 : 0.2)
                    .opacity(shown ? 1 : 0)
                    .animation(.spring(response: 0.45, dampingFraction: 0.7).delay(delay + Double(k) * 0.1), value: shown)
            }
        }
        .frame(height: 12)
    }
}

// MARK: - Testing builds: share answers or not

/// Only in TestFlight builds, once: a clear choice before any questions, since the answers are
/// about their health.
struct TestingConsentScreen: View {
    let model: FirstLaunchModel

    var body: some View {
        FlowScreen {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle(label: "Help test Deets", title: "Share your answers while Deets is in testing?")
                VStack(alignment: .leading, spacing: 12) {
                    Text("You’re using a test version. If you share, your answers to the next few questions, how Deets read them, and the plan you choose go to its developer, to make Deets better at reading people.")
                    Text("They aren’t linked to your name, and nothing else in the app is shared. You can change your mind any time in Settings.")
                    Text("When Deets is released, this goes away and your answers stay on your iPhone.")
                }
                .font(.system(size: 16, weight: .light))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
            }
        } buttons: {
            VStack(spacing: 12) {
                SecondaryButton(title: "Keep them on my phone") {
                    Testing.choose(share: false)
                    model.go(.ask(0))
                }
                PrimaryButton(title: "Share my answers") {
                    Testing.choose(share: true)
                    model.go(.ask(0))
                }
            }
        }
    }
}

// MARK: - The questions

struct QuestionScreen: View {
    let model: FirstLaunchModel
    let index: Int
    @FocusState private var focused: Bool

    private var question: Question { Question.all[index] }
    private var countInSection: (Int, Int) {
        let same = Question.all.indices.filter { Question.all[$0].section == question.section }
        return ((same.firstIndex(of: index) ?? 0) + 1, same.count)
    }
    private var answer: Binding<String> {
        Binding(get: { model.answers[keyPath: question.keyPath] },
                set: { model.answers[keyPath: question.keyPath] = $0 })
    }
    private var hasAnswer: Bool { !answer.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        FlowScreen {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle(label: question.section, title: question.text, detail: question.hint,
                            note: "\(countInSection.0) of \(countInSection.1)")
                TextField(question.example, text: answer, axis: .vertical)
                    .font(.system(size: 17, weight: .light))
                    .lineLimit(4...10)
                    .focused($focused)
                    .tint(Theme.accent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(focused ? Theme.ink : Theme.line, lineWidth: 1))
                    .padding(.top, 22)
                    .accessibilityLabel(question.text)
                Label("In your own words. Talking works too: tap the mic on the keyboard.", systemImage: "mic")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 10)
            }
        } buttons: {
            PrimaryButton(title: hasAnswer ? "Next" : "Skip", action: next)
        }
        .onAppear { focused = true }
    }

    private func next() {
        focused = false
        // Your drinking (0–4), then what we heard; your life (5–6), then the safety question.
        switch index {
        case ..<4: model.go(.ask(index + 1))
        case 4:
            model.readAnswers()
            model.go(.heard)
        case 5: model.go(.ask(6))
        default: model.go(.safety)
        }
    }
}

// MARK: - Past data

struct PastDataScreen: View {
    let model: FirstLaunchModel
    @Environment(\.modelContext) private var context
    @Query private var entries: [Entry]
    @State private var importing = false
    @State private var addedKeys: [String] = []
    @State private var error: String?

    private static let deetsHistory = "Your Deets history"
    private var fileName: String { model.historyName }
    private var added: Bool { !fileName.isEmpty }
    private var removeLabel: String { fileName == PastDataScreen.deetsHistory ? "Go by my answers instead" : "Remove" }

    var body: some View {
        FlowScreen {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle(label: "Your drinking", title: "Have you tracked your drinking before?",
                            detail: "If another app has your history, export it as a file and add it here. Deets uses it to draw your current pace more accurately.")
                if added {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "doc").font(.system(size: 20, weight: .light)).padding(.top, 2)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(fileName).font(.system(size: 16))
                                Text(model.importDetail).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Image(systemName: "checkmark").foregroundStyle(Theme.accent).padding(.top, 2)
                        }
                        Text(model.importNote)
                            .font(.system(size: 15, weight: .light))
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 14)
                        Button(removeLabel, action: remove)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.ink)
                            .underline()
                            .frame(minHeight: 44)
                            .padding(.top, 4)
                    }
                    .padding(16)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line, lineWidth: 1))
                    .padding(.top, 26)
                } else {
                    Button { importing = true } label: {
                        HStack(spacing: 12) {
                            PlusMark(size: 30)
                            Text("Add a file").font(.system(size: 17, weight: .light))
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 64)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 26)
                    Text("DrinkControl exports work today. Your file stays on your phone and in your iCloud.")
                        .font(.system(size: 13, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .padding(.top, 10)
                }
                if let error {
                    Text(error).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.accent).padding(.top, 10)
                }
            }
        } buttons: {
            PrimaryButton(title: added ? "Next" : "I haven’t") { model.go(.ask(5)) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            add(result)
        }
        .onAppear(perform: useLoggedHistory)
    }

    /// Someone making a new plan later already has their history in Deets.
    private func useLoggedHistory() {
        guard !added, !model.ignoreLoggedHistory, model.history == nil,
              let week = TypicalWeek.fromHistory(entries.totals, today: model.today) else { return }
        model.history = week
        model.historyName = PastDataScreen.deetsHistory
        let days = entries.map(\.day)
        model.importDetail = "\(Format.whole(Double(entries.count))) drinks logged" + (days.min().map { " since \($0.shortTitle), \(String($0.year))" } ?? "")
        model.importNote = "We’ll use your last three months to draw your current line: about \(Format.amount(week.total)) drinks a week. If you haven’t logged everything here, go by your answers instead."
    }

    private func add(_ result: Result<URL, Error>) {
        error = nil
        do {
            let url = try result.get()
            let outcome = try HistoryImport.run(url, existing: entries, context: context)
            addedKeys = outcome.addedKeys
            model.historyName = url.lastPathComponent
            model.importDetail = outcome.detail
            let all = (try? context.fetch(FetchDescriptor<Entry>())) ?? entries
            if let week = TypicalWeek.fromHistory(all.totals, today: model.today) {
                model.history = week
                model.importNote = "Thanks. We’ll use the last three months to draw your current line, about \(Format.amount(week.total)) drinks a week, and keep the rest in History."
            } else {
                model.history = nil
                model.importNote = "Thanks. It doesn’t cover enough of the last three months to draw your pace, so we’ll go by what you told us. It’s all in History."
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func remove() {
        if !addedKeys.isEmpty {
            let keys = Set(addedKeys)
            for e in entries where keys.contains(e.importKey) { context.delete(e) }
            try? context.save()
        }
        if fileName == PastDataScreen.deetsHistory { model.ignoreLoggedHistory = true }
        addedKeys = []
        model.historyName = ""
        model.history = nil
        model.importNote = ""
        model.importDetail = ""
    }
}

// MARK: - Safety

struct SafetyScreen: View {
    let model: FirstLaunchModel

    var body: some View {
        FlowScreen {
            ScreenTitle(label: "One more thing",
                        title: "Do you ever drink in the morning, or feel shaky, sweaty or anxious when you haven’t had a drink?",
                        detail: "We ask everyone. Your answer decides how quickly your plan steps down.")
        } buttons: {
            VStack(spacing: 12) {
                SecondaryButton(title: "Yes, sometimes") {
                    model.safetyYes = true
                    model.approach = .steps
                    model.go(.safetyInfo)
                }
                PrimaryButton(title: "No") {
                    model.safetyYes = false
                    model.go(.approach)
                }
            }
        }
    }
}

struct SafetyInfoScreen: View {
    let model: FirstLaunchModel

    var body: some View {
        FlowScreen {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle(label: "Thanks for telling us", title: "Let’s cut down safely")
                VStack(alignment: .leading, spacing: 12) {
                    Text("When your body is used to alcohol, stopping suddenly can be dangerous. Withdrawal can bring shaking, sweating, anxiety and trouble sleeping, and sometimes seizures.")
                    Text("A doctor can help you cut down safely, and can prescribe medicine that makes it easier. It’s worth a call before you start.")
                    Text("Your plan will step down gently, and never jump straight to none.")
                }
                .font(.system(size: 16, weight: .light))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel("Free, confidential, 24/7")
                    Text("SAMHSA National Helpline").font(.system(size: 19)).padding(.top, 6)
                    Text("US government service for treatment referrals and information")
                        .font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                    Link(destination: URL(string: "tel:18006624357")!) {
                        Label("Call 1-800-662-4357", systemImage: "phone")
                            .font(.system(size: 16))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 44)
                            .overlay(Capsule().stroke(Theme.ink, lineWidth: 1))
                    }
                    .padding(.top, 12)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line, lineWidth: 1))
                .padding(.top, 22)
            }
        } buttons: {
            PrimaryButton(title: "Continue") { model.go(.planType) }
        }
    }
}

// MARK: - Step by step, or clear rules

struct ApproachScreen: View {
    let model: FirstLaunchModel

    var body: some View {
        FlowScreen {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle(label: "Your plan", title: "What would you like to do?",
                            detail: "Pick the one that sounds most like you; you can switch any time.")
                VStack(spacing: 12) {
                    option(.steps, title: "Step by step", badge: "Suggested",
                           text: "Small changes over a few months. The plan eases you down to where you want to be.")
                    option(.rules, title: "Clear rules", badge: nil,
                           text: "A few lines you live by, like two dry days a week or a dry January. Easy to remember, nothing to work out.")
                    option(.steady, title: "Maintain", badge: nil,
                           text: "Stay about where you are, without drifting higher. One line: your usual week.")
                }
                .padding(.top, 24)
            }
        } buttons: {
            PrimaryButton(title: "Next") {
                switch model.approach {
                case .rules:
                    model.buildRules()
                    model.go(.rulesSummary)
                case .steady:
                    model.buildSteady()
                    model.go(.steadyAdjust)
                case .steps:
                    model.go(.planType)
                }
            }
        }
    }

    private func option(_ kind: PlanApproach, title: String, badge: String?, text: String) -> some View {
        let on = model.approach == kind
        return Button { model.approach = kind } label: {
            HStack(alignment: .top, spacing: 16) {
                ApproachPicture(kind: kind).frame(width: 64, height: 40)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(title).font(.system(size: 18))
                        if let badge {
                            Text(badge).font(.system(size: 12)).foregroundStyle(Theme.accent)
                        }
                    }
                    Text(text)
                        .font(.system(size: 14, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(18)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Theme.ink : Theme.line, lineWidth: on ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A staircase for step by step; a week of dots with two dry rings for rules.
struct ApproachPicture: View {
    let kind: PlanApproach

    var body: some View {
        Canvas { ctx, size in
            let s = size.width / 64
            switch kind {
            case .steps:
                var p = Path()
                p.move(to: CGPoint(x: 2 * s, y: 8 * s))
                for (x, y) in [(16, 8), (16, 16), (30, 16), (30, 24), (44, 24), (44, 32), (62, 32)] {
                    p.addLine(to: CGPoint(x: Double(x) * s, y: Double(y) * s))
                }
                ctx.stroke(p, with: .color(Theme.ink), style: Theme.planStroke)
            case .rules:
                for i in 0..<7 {
                    let r = CGRect(x: (5 + Double(i) * 9 - 3) * s, y: 19 * s, width: 6 * s, height: 6 * s)
                    if i == 2 || i == 6 {
                        ctx.stroke(Path(ellipseIn: r), with: .color(Theme.muted), lineWidth: 1)
                    } else {
                        ctx.fill(Path(ellipseIn: r), with: .color(Theme.accent))
                    }
                }
            case .steady:
                var p = Path()
                p.move(to: CGPoint(x: 2 * s, y: 20 * s))
                p.addLine(to: CGPoint(x: 62 * s, y: 20 * s))
                ctx.stroke(p, with: .color(Theme.ink), style: Theme.planStroke)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Which parts of a step-by-step plan

struct PlanTypeScreen: View {
    let model: FirstLaunchModel

    private var suggestion: StagedPlan {
        PlanSuggestion.steps(now: model.now, occasions: model.occasions, start: model.today, gentle: model.safetyYes)
    }

    var body: some View {
        let s = suggestion
        let anyOn = model.wantDry || model.wantBig || model.wantWeek
        FlowScreen {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle(label: "Your plan", title: "What kind of plan?", detail: lead)
                VStack(spacing: 0) {
                    Hairline()
                    part("More dry days", s.dryGoal > model.now.dryDays
                         ? "Work up to \(s.dryGoal) dry days a week. You have \(model.now.dryDays) now."
                         : "Keep your \(s.dryGoal) dry days a week.", on: Binding(get: { model.wantDry }, set: { model.wantDry = $0 }))
                    part("Lighter big nights", s.biggestGoal < model.now.biggest - 0.05
                         ? "No more than \(Format.plain(s.biggestGoal)) \(s.biggestGoal == 1 ? "drink" : "drinks") on any one day."
                         : "Your biggest day is about \(Format.amount(model.now.biggest)) now. Set a limit on the next screen if you like.",
                         on: Binding(get: { model.wantBig }, set: { model.wantBig = $0 }))
                    part("Fewer drinks a week", weekDetail(s),
                         on: Binding(get: { model.wantWeek }, set: { model.wantWeek = $0 }))
                    if let first = model.occasions.first {
                        part("Room for the times you drink more",
                             "\(first.name)\(model.occasions.count > 1 ? " and the rest" : ""): as usual, or a bit less. You choose on the next screens.",
                             on: Binding(get: { model.wantOccasions }, set: { model.wantOccasions = $0 }))
                    }
                }
                .padding(.top, 22)
            }
        } buttons: {
            PrimaryButton(title: "See my plan", enabled: anyOn) {
                model.buildSteps()
                model.go(.planSummary)
            }
        }
    }

    private var lead: String {
        let want = model.want.isEmpty ? "" : model.want + " "
        return want + (model.safetyYes
            ? "We suggest a gentle start, marked below. Change anything you like."
            : "We suggest the parts marked below. Change anything you like.")
    }

    private func weekDetail(_ s: StagedPlan) -> String {
        let goal = s.goalTotal.rounded()
        if abs(goal - WHO.weeklyLowRisk) < 0.5 { return "Ease down to the WHO’s low-risk level of 10 a week." }
        return "Ease down from about \(Format.whole(model.now.total)) to \(Format.plain(goal)) a week."
    }

    private func part(_ title: String, _ detail: String, on: Binding<Bool>) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: on.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(on.wrappedValue ? Theme.accent : Theme.dot)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 17))
                    Text(detail).font(.system(size: 14, weight: .light)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Hairline() }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on.wrappedValue ? .isSelected : [])
    }
}

// MARK: - Check-ins

struct CheckInSetupScreen: View {
    let onDone: () -> Void
    @AppStorage("checkInFrequency") private var frequencyRaw = CheckInFrequency.none.rawValue
    @AppStorage("bedtimeMinutes") private var bedtimeMinutes = Bedtime.defaultMinutes
    @State private var frequency: CheckInFrequency = .nightly
    @State private var bedtime = Bedtime.date(Bedtime.defaultMinutes)

    var body: some View {
        FlowScreen {
            VStack(alignment: .leading, spacing: 0) {
                ScreenTitle(label: "Last step", title: "Check-ins",
                            detail: "Want a nudge at bedtime to log what you drank? Days with nothing logged count as dry, so a quick check keeps your numbers honest.")
                VStack(spacing: 0) {
                    Hairline()
                    ForEach([CheckInFrequency.nightly, .weekly, .monthly, .none], id: \.self) { option in
                        Button { frequency = option } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.title).font(.system(size: 17, weight: .light)).foregroundStyle(Theme.ink)
                                    Text(option.detail).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                Circle()
                                    .strokeBorder(frequency == option ? Theme.ink : Theme.line, lineWidth: 1.5)
                                    .background(Circle().fill(frequency == option ? Theme.accent : Color.clear).padding(5))
                                    .frame(width: 22, height: 22)
                            }
                            .frame(minHeight: 58)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(option.title), \(option.detail)")
                        .accessibilityAddTraits(frequency == option ? .isSelected : [])
                        Hairline()
                    }
                }
                .padding(.top, 24)
                if frequency != .none {
                    HStack {
                        Text("Bedtime").font(.system(size: 17, weight: .light))
                        Spacer()
                        DatePicker("Bedtime", selection: $bedtime, displayedComponents: .hourAndMinute)
                            .labelsHidden()
                    }
                    .frame(minHeight: 58)
                    .overlay(alignment: .bottom) { Hairline() }
                }
            }
        } buttons: {
            PrimaryButton(title: "Start", action: start)
        }
        .onAppear { bedtime = Bedtime.date(bedtimeMinutes) }
    }

    private func start() {
        bedtimeMinutes = Bedtime.minutes(bedtime)
        let chosen = frequency
        Task { @MainActor in
            if chosen != .none, !AppClock.isDemo, await CheckIns.requestPermission() {
                frequencyRaw = chosen.rawValue
            } else {
                frequencyRaw = CheckInFrequency.none.rawValue
            }
            onDone()
        }
    }
}
