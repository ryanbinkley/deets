import Foundation
import DeetsCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Reads first-launch answers into a typical week, the times they drink more, a short summary and
/// what they want. On iPhones with Apple Intelligence this runs on the device's own model, so the
/// answers never leave the phone. Elsewhere (older phones, the simulator, or if the model declines)
/// it falls back to `AnswerReader`, and the person checks the result either way.
enum Reader {
    static var usesAppleIntelligence: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), !AppClock.isDemo { return AIReader.isAvailable }
        #endif
        return false
    }

    static func read(_ answers: Answers, correction: String = "", previous: DrinkingProfile? = nil, today: Day) async -> DrinkingProfile {
        await reading(answers, correction: correction, previous: previous, today: today).profile
    }

    /// The reading, and whether Apple Intelligence made it (false when it wasn't there or gave up).
    static func reading(_ answers: Answers, correction: String = "", previous: DrinkingProfile? = nil,
                        today: Day) async -> (profile: DrinkingProfile, usedAppleIntelligence: Bool) {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), usesAppleIntelligence {
            if let p = try? await AIReader.read(answers, correction: correction, previous: previous, today: today), p.week.total > 0 {
                return (p, true)
            }
        }
        #endif
        var a = answers
        if !correction.isEmpty {
            // Without the model, a correction is read as a better description of their usual week.
            a.average = correction
            if correction.lowercased().contains("every") || correction.lowercased().contains("most") { a.frequency = correction }
        }
        return (AnswerReader.read(a, today: today), false)
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct AIDay {
    @Guide(description: "Glasses of wine on a usual one of these days")
    var wine: Int
    @Guide(description: "Beers, ciders or hard seltzers")
    var beer: Int
    @Guide(description: "Shots or straight spirits")
    var shots: Int
    @Guide(description: "Cocktails or mixed drinks")
    var cocktails: Int
}

@available(iOS 26.0, *)
@Generable
struct AIOccasion {
    @Guide(description: "A short name in their own words, like 'Christmas week with family'")
    var name: String
    @Guide(description: "The month it starts, 1 to 12")
    var month: Int
    @Guide(description: "The day of the month it starts, 1 to 31")
    var day: Int
    @Guide(description: "How many days it lasts")
    var lengthDays: Int
    @Guide(description: "How much more they drink then than usual, like 1.6 for 60% more")
    var multiplier: Double
}

@available(iOS 26.0, *)
@Generable
struct AIReading {
    @Guide(description: "Their usual Monday")
    var monday: AIDay
    @Guide(description: "Their usual Tuesday")
    var tuesday: AIDay
    @Guide(description: "Their usual Wednesday")
    var wednesday: AIDay
    @Guide(description: "Their usual Thursday")
    var thursday: AIDay
    @Guide(description: "Their usual Friday")
    var friday: AIDay
    @Guide(description: "Their usual Saturday")
    var saturday: AIDay
    @Guide(description: "Their usual Sunday")
    var sunday: AIDay
    @Guide(description: "How many bigger nights a month, like 1.5; 0 if none")
    var biggerNightsPerMonth: Double
    @Guide(description: "How many more drinks than a usual night a bigger night is")
    var biggerNightExtraDrinks: Double
    @Guide(description: "The times of year they said they drink more")
    var occasions: [AIOccasion]
    @Guide(description: "One or two warm, plain sentences that begin 'It sounds like you drink', saying how often, what, and when more. No judgement, no advice.")
    var summary: String
    @Guide(description: "What they want from tracking, as one sentence that begins 'You want'")
    var want: String
}

@available(iOS 26.0, *)
enum AIReader {
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    static let instructions = """
        You help someone set up Deets, a private app for keeping track of how much they drink. \
        Read their answers and describe their usual week as numbers of drinks for each day. \
        If they give a range, use the middle. If they drink most days, give unmentioned days their usual amount; \
        if they say they never drink on a day, give it zero. Keep their own words where you can. \
        Be warm and plain. Never judge, never give advice.
        """

    static func read(_ a: Answers, correction: String, previous: DrinkingProfile?, today: Day) async throws -> DrinkingProfile {
        let session = LanguageModelSession(instructions: instructions)
        var prompt = """
            Their relationship with alcohol: \(a.relationship)
            How often they drink, and how much: \(a.frequency)
            Favorite drink: \(a.favorite)
            What a bigger night looks like, and how often: \(a.bigger)
            When they drink more: \(a.more)
            """
        if !a.average.isEmpty { prompt += "\nAn average day or week: \(a.average)" }
        if !a.why.isEmpty { prompt += "\nWhy they're tracking: \(a.why)" }
        if !correction.isEmpty {
            prompt += "\n\nThey said your first reading wasn't quite right. Their correction: \(correction)"
            if let previous { prompt += "\nYour first reading: \(previous.summary)" }
        }
        let r = try await session.respond(to: prompt, generating: AIReading.self).content
        return profile(from: r, today: today)
    }

    static func profile(from r: AIReading, today: Day) -> DrinkingProfile {
        let clamp = { (n: Int) in min(15, max(0, n)) }
        let days = [r.monday, r.tuesday, r.wednesday, r.thursday, r.friday, r.saturday, r.sunday].map { d in
            DayDrinks([.wine: clamp(d.wine), .beer: clamp(d.beer), .spirit: clamp(d.shots), .cocktail: clamp(d.cocktails)])
        }
        let occasions: [Occasion] = r.occasions.prefix(8).compactMap { o in
            guard (1...12).contains(o.month), !o.name.isEmpty else { return nil }
            let day = min(28, max(1, o.day))
            var from = Day(year: today.year, month: o.month, day: day)
            let length = min(120, max(1, o.lengthDays))
            if from.adding(days: length) < today { from = Day(year: today.year + 1, month: o.month, day: day) }
            return Occasion(name: o.name, from: from, to: from.adding(days: length - 1), multiplier: min(3, max(1.1, o.multiplier)))
        }
        var p = DrinkingProfile(days: days, biggerNightsPerMonth: min(30, max(0, r.biggerNightsPerMonth)), biggerNightExtra: 0,
                                occasions: occasions, summary: r.summary, want: r.want)
        p.biggerNightExtra = min(15, max(0, r.biggerNightExtraDrinks)) * p.mainKind.standardDrinks
        return p
    }
}
#endif
