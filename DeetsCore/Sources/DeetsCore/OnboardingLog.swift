import Foundation

/// One tester's first launch, from a testing (TestFlight) build, when they chose to share it:
/// what they said, every reading of it, what they corrected, and the plan we suggested next to the
/// one they started. Used to tune how Deets reads answers. Not linked to a name: `tester` is a
/// random ID made on their phone.
public struct OnboardingLog: Codable, Equatable, Sendable {
    public struct Reading: Codable, Equatable, Sendable {
        /// Empty for the first reading; otherwise what they said was wrong ("Not quite").
        public var correction: String
        public var usedAppleIntelligence: Bool
        public var profile: DrinkingProfile
        /// How long the reading took.
        public var seconds: Double

        public init(correction: String, usedAppleIntelligence: Bool, profile: DrinkingProfile, seconds: Double) {
            self.correction = correction
            self.usedAppleIntelligence = usedAppleIntelligence
            self.profile = profile
            self.seconds = seconds
        }
    }

    public struct CustomRule: Codable, Equatable, Sendable {
        public var text: String
        /// What the rule reader made of it: "Added to your plan: …" or "Also in effect (check-in)".
        public var outcome: String

        public init(text: String, outcome: String) {
            self.text = text
            self.outcome = outcome
        }
    }

    public var id: String
    public var createdAt: Date
    /// "1.0 (152)".
    public var build: String
    public var tester: String
    public var answers: Answers
    public var readings: [Reading]
    /// Net taps on − (negative) and + (positive) on "What we heard".
    public var nudges: Int
    /// The week they said was about right.
    public var heard: DrinkingProfile?
    /// Their real week from logged history, when we used it instead.
    public var history: TypicalWeek?
    public var safetyYes: Bool
    /// "steps", "rules" or "maintain".
    public var approach: String
    public var suggested: DrinkingPlan?
    public var chosen: DrinkingPlan?
    public var customRules: [CustomRule]
    /// What they wrote, in their own words, about the plan when they first saw it (testing builds ask).
    /// Optional, so launches shared before this was asked still read.
    public var planFeedback: String?

    public init(id: String = UUID().uuidString, createdAt: Date = Date(), build: String, tester: String, answers: Answers,
                readings: [Reading], nudges: Int, heard: DrinkingProfile?, history: TypicalWeek?, safetyYes: Bool,
                approach: String, suggested: DrinkingPlan?, chosen: DrinkingPlan?, customRules: [CustomRule],
                planFeedback: String? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.build = build
        self.tester = tester
        self.answers = answers
        self.readings = readings
        self.nudges = nudges
        self.heard = heard
        self.history = history
        self.safetyYes = safetyYes
        self.approach = approach
        self.suggested = suggested
        self.chosen = chosen
        self.customRules = customRules
        self.planFeedback = planFeedback
    }

    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public func json() -> String {
        (try? OnboardingLog.encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    public static func from(json: String) -> OnboardingLog? {
        try? decoder.decode(OnboardingLog.self, from: Data(json.utf8))
    }
}
