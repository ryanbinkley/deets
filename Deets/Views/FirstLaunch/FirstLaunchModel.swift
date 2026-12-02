import SwiftUI
import SwiftData
import DeetsCore

enum FirstLaunchStep: Hashable {
    case drink, ask(Int), heard, pastData, safety, safetyInfo, approach
    case planType, planSummary, planAdjust, rulesSummary, rulesAdjust, steadyAdjust, checkIns
}

enum PlanApproach { case steps, rules, steady }

/// Everything the first launch collects, and where it goes next. Screens read and write it.
@Observable @MainActor
final class FirstLaunchModel {
    var step: FirstLaunchStep = .drink
    private var trail: [FirstLaunchStep] = []

    var answers = Answers()
    var profile: DrinkingProfile?
    var reading = false
    var correction = ""
    var showCorrection = false
    /// Their real week from imported history, if they brought some.
    var history: TypicalWeek?
    /// The file the history came from, or "Your Deets history".
    var historyName = ""
    /// They chose to go by their answers rather than what's logged in Deets.
    var ignoreLoggedHistory = false
    var importNote = ""
    var importDetail = ""
    var safetyYes = false
    var approach: PlanApproach = .steps
    var wantDry = true
    var wantBig = true
    var wantWeek = true
    var wantOccasions = true
    var staged: StagedPlan?
    var rules: RulesPlan?
    var steady: SteadyPlan?
    var rulesChange = ""
    var customRule = ""
    var ruleNote = ""

    let today: Day
    let includeCheckIns: Bool

    init(today: Day, includeCheckIns: Bool) {
        self.today = today
        self.includeCheckIns = includeCheckIns
        if AppClock.has("-sampleAnswers") { answers = FirstLaunchModel.sampleAnswers }
    }

    var canGoBack: Bool { !trail.isEmpty }

    func go(_ next: FirstLaunchStep) {
        trail.append(step)
        step = next
    }

    func back() {
        if let last = trail.popLast() { step = last }
    }

    /// Roughly how far through the first launch this screen is, for the bar at the top.
    var progress: Double {
        let position: Double
        switch step {
        case .drink: position = 1
        case .ask(let i): position = i <= 5 ? Double(i + 2) : Double(i + 4)
        case .heard: position = 8
        case .pastData: position = 9
        case .safety, .safetyInfo: position = 12
        case .approach: position = 13
        case .planType, .rulesSummary: position = 14
        case .planSummary, .rulesAdjust, .steadyAdjust: position = 15
        case .planAdjust: position = 16
        case .checkIns: position = 17
        }
        return position / 17
    }

    /// Their current week: logged history when they brought some, otherwise what they told us.
    var now: TypicalWeek { history ?? profile?.week ?? TypicalWeek.spread(weekly: 14) }
    var occasions: [Occasion] { profile?.occasions ?? [] }
    /// "You want to sleep better…", from their own answer to "Why are you tracking?" (asked after the reading).
    var want: String { AnswerReader.want(from: answers.why) }

    func readAnswers() {
        reading = true
        Task {
            let p = await Reader.read(answers, today: today)
            profile = p
            reading = false
        }
    }

    func retryWithCorrection() {
        let fix = correction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fix.isEmpty else { return }
        reading = true
        showCorrection = false
        Task {
            var p = await Reader.read(answers, correction: fix, previous: profile, today: today)
            if p.want.isEmpty { p.want = profile?.want ?? "" }
            profile = p
            correction = ""
            reading = false
        }
    }

    func buildSteps() {
        var p = PlanSuggestion.steps(now: now, occasions: occasions, start: today, gentle: safetyYes)
        if !wantDry { p.dryGoal = now.dryDays }
        if !wantBig { p.biggestGoal = now.biggest }
        if !wantWeek { p.scale = p.scaleFor(weeklyTotal: now.total) }
        if !wantOccasions { p.occasionKeep = 0 }
        staged = p
    }

    func buildSteady() {
        steady = SteadyPlan(start: today, guess: now, occasions: occasions)
    }

    func buildRules() {
        rules = PlanSuggestion.rules(now: now, occasions: occasions, start: today)
    }

    /// Folds a custom rule into the rules plan; returns what changed, in words.
    func addRule(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let r = rules else { return }
        switch RuleParser.apply(t, to: r) {
        case .changed(let p, let said):
            rules = p
            ruleNote = "Added to your plan: " + said.joined(separator: "; ") + "."
        case .habit(let h):
            if !r.habits.contains(h) { rules?.habits.append(h) }
            ruleNote = "Added “\(t)”. It doesn’t change which days are dry, so it’s listed under Also in effect."
        }
    }

    static let sampleAnswers: Answers = {
        var a = Answers()
        a.relationship = "It’s how I unwind after work. I enjoy it, but lately it feels more like a habit than a choice."
        a.frequency = "Most days. Never on Sundays."
        a.favorite = "Red wine. Beer when I’m out with friends."
        a.average = "A glass of wine with dinner. Friday is beers with friends, usually a couple."
        a.bigger = "Dinner parties, once or twice a month. Four or five glasses."
        a.more = "The holidays with family, especially Christmas week. Two weeks at the lake every July."
        a.effects = "Mostly fine. But I sleep worse and I’m slow in the mornings."
        a.why = "I want to sleep better, and prove to myself it’s a choice."
        return a
    }()
}

/// The questions, one at a time. The grey example shows the kind of plain answer we're after.
struct Question {
    let section: String
    let text: String
    let hint: String
    let example: String
    let keyPath: WritableKeyPath<Answers, String>

    static let all: [Question] = [
        Question(section: "Your drinking", text: "Describe your relationship with alcohol.", hint: "There are no wrong answers.",
                 example: "I enjoy a drink to relax, but lately it feels more like a habit than a choice.", keyPath: \.relationship),
        Question(section: "Your drinking", text: "Do you drink every day, every week, or less often?", hint: "Roughly is fine.",
                 example: "Most weekdays, and both nights of the weekend.", keyPath: \.frequency),
        Question(section: "Your drinking", text: "What’s your favorite drink?", hint: "And anything else you often have.",
                 example: "IPA. A margarita when we go out.", keyPath: \.favorite),
        Question(section: "Your drinking", text: "Describe an average day or week.", hint: "What you have, and when.",
                 example: "Two beers after work most days. A bottle of wine with friends on Saturday.", keyPath: \.average),
        Question(section: "Your drinking", text: "What does a bigger night look like, and how often?", hint: "A party, a dinner out, a long game.",
                 example: "Weddings and birthdays, a few times a year. Six or seven drinks.", keyPath: \.bigger),
        Question(section: "Your drinking", text: "When do you tend to drink more?",
                 hint: "Friday nights, Sunday football, summer vacation, the holidays, a yearly work trip…",
                 example: "Summer weekends at the lake, and the week between Christmas and New Year.", keyPath: \.more),
        Question(section: "Your life", text: "How does drinking affect your life?", hint: "The good and the not so good.",
                 example: "It helps me relax, but I sleep badly and feel foggy the next morning.", keyPath: \.effects),
        Question(section: "Your life", text: "Why are you tracking?", hint: "We’ll remind you of this along the way.",
                 example: "I want more energy in the mornings, and to set a better example for my kids.", keyPath: \.why),
    ]
}
