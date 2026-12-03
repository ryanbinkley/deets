import Foundation

/// What someone told us at first launch, in their own words.
public struct Answers: Codable, Equatable, Sendable {
    public var relationship = ""
    public var frequency = ""
    public var favorite = ""
    public var average = ""
    public var bigger = ""
    public var more = ""
    public var effects = ""
    public var why = ""
    public init() {}
}

/// A standard serving of each kind, for turning "two glasses of wine" into standard drinks.
public enum Serving: String, Codable, CaseIterable, Sendable {
    case wine, beer, spirit, cocktail

    public var standardDrinks: Double {
        switch self {
        case .wine: return StandardDrink.count(volumeML: 150, abv: 13)   // a glass, 1.5
        case .beer: return StandardDrink.count(volumeML: 355, abv: 5)    // a 12 oz beer, 1.4
        case .spirit: return StandardDrink.count(volumeML: 44, abv: 40)  // a shot, 1.4
        case .cocktail: return StandardDrink.count(volumeML: 44, abv: 40)
        }
    }

    public func noun(_ n: Int) -> String {
        switch self {
        case .wine: return n == 1 ? "glass of wine" : "glasses of wine"
        case .beer: return n == 1 ? "beer" : "beers"
        case .spirit: return n == 1 ? "shot" : "shots"
        case .cocktail: return n == 1 ? "cocktail" : "cocktails"
        }
    }
}

/// Drinks on one day of a typical week, by kind.
public struct DayDrinks: Codable, Equatable, Sendable {
    public var counts: [Serving: Int]
    public init(_ counts: [Serving: Int] = [:]) { self.counts = counts.filter { $0.value > 0 } }
    public var total: Int { counts.values.reduce(0, +) }
    public var standardDrinks: Double { counts.reduce(0) { $0 + Double($1.value) * $1.key.standardDrinks } }
}

/// How someone drinks today, read from their answers (by Apple Intelligence where available, or by
/// `AnswerReader` otherwise), and adjustable with − and + before it becomes a plan.
public struct DrinkingProfile: Codable, Equatable, Sendable {
    /// Monday first.
    public var days: [DayDrinks]
    /// Bigger nights a month, and how many standard drinks more than a usual night each one is.
    public var biggerNightsPerMonth: Double
    public var biggerNightExtra: Double
    public var occasions: [Occasion]
    /// "It sounds like you drink most days…"
    public var summary: String
    /// "You want to sleep better…"
    public var want: String

    public init(days: [DayDrinks], biggerNightsPerMonth: Double = 0, biggerNightExtra: Double = 0,
                occasions: [Occasion] = [], summary: String = "", want: String = "") {
        var d = Array(days.prefix(7))
        while d.count < 7 { d.append(DayDrinks()) }
        self.days = d
        self.biggerNightsPerMonth = max(0, biggerNightsPerMonth)
        self.biggerNightExtra = max(0, biggerNightExtra)
        self.occasions = occasions
        self.summary = summary
        self.want = want
    }

    /// Standard drinks a week from bigger nights, averaged over a month.
    public var biggerNightsWeekly: Double { biggerNightsPerMonth * biggerNightExtra * 12 / 52 }

    /// The typical week in standard drinks; bigger nights are averaged onto Saturday (or Friday, or
    /// whichever day they drink most) so the week adds up to what they really drink.
    public var week: TypicalWeek {
        var sd = days.map(\.standardDrinks)
        if biggerNightsWeekly > 0 {
            let i = [5, 4].first { sd[$0] > 0 } ?? sd.indices.max { sd[$0] < sd[$1] } ?? 5
            sd[i] += biggerNightsWeekly
        }
        return TypicalWeek(sd)
    }

    /// The kind they drink most of.
    public var mainKind: Serving {
        var totals: [Serving: Int] = [:]
        for d in days { for (k, n) in d.counts { totals[k, default: 0] += n } }
        return totals.max { $0.value < $1.value || ($0.value == $1.value && $0.key.rawValue > $1.key.rawValue) }?.key ?? .wine
    }

    /// "6 glasses of wine + 2 beers + a bigger night now and then"
    public var math: String {
        var totals: [Serving: Int] = [:]
        for d in days { for (k, n) in d.counts { totals[k, default: 0] += n } }
        let parts = Serving.allCases.compactMap { k -> String? in
            guard let n = totals[k], n > 0 else { return nil }
            return "\(n) \(k.noun(n))"
        }
        var s = parts.isEmpty ? "No drinks in a usual week" : parts.joined(separator: " + ")
        if biggerNightsWeekly > 0.05 { s += " + a bigger night now and then" }
        return s
    }

    /// − and +: one drink of the main kind less or more a week. A drink is added to the drinking
    /// day with the fewest (or any day if none), or taken from the day with the most.
    public mutating func nudge(_ delta: Int) {
        let kind = mainKind
        for _ in 0..<abs(delta) {
            if delta > 0 {
                let drinking = days.indices.filter { days[$0].total > 0 }
                let pool = drinking.isEmpty ? Array(days.indices) : drinking
                guard let i = pool.min(by: { days[$0].total < days[$1].total }) else { return }
                days[i].counts[kind, default: 0] += 1
            } else {
                let withKind = days.indices.filter { (days[$0].counts[kind] ?? 0) > 0 }
                guard let i = withKind.max(by: { days[$0].total < days[$1].total }) else { return }
                days[i].counts[kind]! -= 1
                if days[i].counts[kind] == 0 { days[i].counts[kind] = nil }
            }
        }
    }
}

/// Reads answers without Apple Intelligence: rough, but enough to start, and the person checks it
/// on the next screen ("Not quite", or − and +).
public enum AnswerReader {
    static func lower(_ s: String) -> String { " " + s.lowercased().replacingOccurrences(of: "’", with: "'") + " " }

    static func has(_ pattern: String, _ s: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }

    /// The kinds mentioned, in the order they first appear.
    static func kinds(in text: String) -> [Serving] {
        let s = lower(text)
        let patterns: [(Serving, String)] = [
            (.wine, "\\b(wine|red|white|ros[eé]|prosecco|champagne|cava|sangria)\\b"),
            (.beer, "\\b(beers?|ipas?|lagers?|ales?|stouts?|pints?|pilsners?|seltzers?|ciders?)\\b"),
            (.cocktail, "\\b(cocktails?|margaritas?|martinis?|negronis?|mojitos?|old fashioneds?|spritz)\\b"),
            (.spirit, "\\b(whiske?y|bourbon|vodka|gin|tequila|rum|scotch|shots?|mezcal|spirits?)\\b"),
        ]
        return patterns.compactMap { kind, p -> (Serving, String.Index)? in
            guard let r = s.range(of: p, options: .regularExpression) else { return nil }
            return (kind, r.lowerBound)
        }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    static let words = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6,
                        "seven": 7, "eight": 8, "nine": 9, "ten": 10, "couple": 2, "few": 3]

    /// The numbers mentioned ("two or three", "4", "a couple"), in order.
    static func numbers(in text: String) -> [Int] {
        let s = lower(text)
        var out: [Int] = []
        let re = try? NSRegularExpression(pattern: "\\b(\\d+|a|an|one|two|three|four|five|six|seven|eight|nine|ten|couple|few)\\b")
        re?.enumerateMatches(in: s, range: NSRange(s.startIndex..., in: s)) { m, _, _ in
            guard let m, let r = Range(m.range(at: 1), in: s) else { return }
            let w = String(s[r])
            if let n = Int(w) ?? words[w], n <= 20 { out.append(n) }
        }
        return out
    }

    /// Which days they drink, Monday first, from "most days", "weekends", "never on Sundays"…
    static func drinkingDays(_ frequency: String) -> [Bool] {
        let s = lower(frequency)
        var days: [Bool]
        if has("\\b(every ?day|daily|every night|each day|7 days)\\b", s) {
            days = Array(repeating: true, count: 7)
        } else if has("\\b(most|nearly every|almost every)\\b", s) {
            days = [true, true, true, true, true, true, false]
        } else if has("\\bweekends?\\b", s) && !has("\\b(week ?days|week ?nights)\\b", s) {
            days = [false, false, false, false, true, true, false]
        } else if has("\\b(once a week|one night|1 night)\\b", s) {
            days = [false, false, false, false, false, true, false]
        } else if has("\\b(couple|two|2|few|three|3) (times|nights|days)\\b", s) {
            days = [false, false, true, false, true, true, false]
        } else if has("\\b(rarely|once a month|special occasions)\\b", s) {
            days = [false, false, false, false, false, true, false]
        } else {
            days = [true, false, true, false, true, true, false]
        }
        for (i, name) in ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"].enumerated()
        where has("\\b(never|not|no|except)\\b[^.]*\\b\(name)s?\\b", s) {
            days[i] = false
        }
        return days
    }

    public static func read(_ a: Answers, today: Day) -> DrinkingProfile {
        // "How often, and how much?" now carries the usual amounts; older answers had a separate average.
        let usual = a.frequency + " " + a.average
        let kinds = kinds(in: a.favorite + " " + usual)
        let main = kinds.first ?? .wine
        let second = kinds.dropFirst().first
        let drinkDays = drinkingDays(usual)
        let nums = numbers(in: usual).filter { $0 >= 1 && $0 <= 8 }
        let perDay = nums.isEmpty ? 2 : max(1, Int((Double(nums.prefix(2).reduce(0, +)) / Double(min(2, nums.count))).rounded()))

        var days = drinkDays.map { $0 ? DayDrinks([main: perDay]) : DayDrinks() }
        // A second kind they mention goes on Friday, the usual night out.
        if let second, drinkDays[4] { days[4].counts[second, default: 0] += 2 }

        let bigNums = numbers(in: a.bigger).filter { $0 >= 2 && $0 <= 15 }
        let bigCount = bigNums.isEmpty ? 0 : Double(bigNums.max()!)
        let b = lower(a.bigger)
        let perMonth: Double = has("\\b(every weekend|weekly|every week)\\b", b) ? 4
            : has("\\b(once or twice|couple of times|twice) a month\\b", b) ? 1.5
            : has("\\bonce a month\\b", b) ? 1
            : has("\\b(few times|couple of times|once or twice) a year\\b", b) ? 0.25
            : bigCount > 0 ? 1 : 0
        let extra = max(0, bigCount - Double(perDay)) * main.standardDrinks

        let profile = DrinkingProfile(days: days, biggerNightsPerMonth: perMonth, biggerNightExtra: extra,
                                      occasions: occasions(from: a.more, today: today))
        var out = profile
        out.summary = summary(profile, main: main)
        out.want = want(from: a.why)
        return out
    }

    /// The times they drink more, as dated occasions in the coming year.
    public static func occasions(from text: String, today: Day) -> [Occasion] {
        let s = lower(text)
        var out: [Occasion] = []
        func next(_ month: Int, _ day: Int) -> Day {
            let d = Day(year: today.year, month: month, day: day)
            return d < today ? Day(year: today.year + 1, month: month, day: day) : d
        }
        if has("\\b(christmas|holidays|holiday season|new year)\\b", s) {
            let from = next(12, 20)
            out.append(Occasion(name: "Christmas week", from: from, to: Day(year: from.year + 1, month: 1, day: 1), multiplier: 1.7))
        }
        if has("\\bthanksgiving\\b", s) {
            let from = next(11, 24)
            out.append(Occasion(name: "Thanksgiving", from: from, to: from.adding(days: 4), multiplier: 1.6))
        }
        let monthNames = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
        if has("\\b(vacation|holiday|lake|beach|summer|trip|cabin|camping)\\b", s) {
            let month = monthNames.indices.first { has("\\b\(monthNames[$0])\\b", s) }.map { $0 + 1 } ?? 7
            let from = next(month, 10)
            let name = has("\\blake\\b", s) ? "The lake" : has("\\bbeach\\b", s) ? "The beach" : "Summer vacation"
            out.append(Occasion(name: name, from: from, to: from.adding(days: 14), multiplier: 1.6))
        }
        if has("\\b(football|nfl|game day|super bowl)\\b", s) {
            let from = next(9, 7)
            out.append(Occasion(name: "Football season", from: from, to: Day(year: from.year, month: 12, day: 31), multiplier: 1.2))
        }
        if has("\\b(work trip|conference|convention)\\b", s) {
            let from = next(10, 5)
            out.append(Occasion(name: "Work trip", from: from, to: from.adding(days: 4), multiplier: 1.6))
        }
        return out
    }

    static func summary(_ p: DrinkingProfile, main: Serving) -> String {
        let n = p.days.filter { $0.total > 0 }.count
        let how = n == 7 ? "every day" : n >= 5 ? "most days" : n >= 3 ? "a few days a week" : n >= 1 ? "on weekends" : "rarely"
        let kindName: String
        switch main {
        case .wine: kindName = "wine"
        case .beer: kindName = "beer"
        case .spirit: kindName = "spirits"
        case .cocktail: kindName = "cocktails"
        }
        var s = "It sounds like you drink \(how), mostly \(kindName)"
        if p.biggerNightsPerMonth > 0 { s += ", with a bigger night now and then" }
        if !p.occasions.isEmpty {
            s += ", and more around " + PlanSuggestion.list(p.occasions.map { PlanSuggestion.lowerFirst($0.name) })
        }
        return s + "."
    }

    /// "I want to sleep better" → "You want to sleep better."
    public static func want(from why: String) -> String {
        var t = why.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        let swaps = [("i want to ", "You want to "), ("i'd like to ", "You’d like to "), ("i need to ", "You want to "),
                     ("to ", "You want to ")]
        for (from, to) in swaps where t.lowercased().hasPrefix(from) {
            t = to + t.dropFirst(from.count)
            break
        }
        if !t.hasPrefix("You") { t = "You told us: “\(t)”" }
        t = t.replacingOccurrences(of: " my ", with: " your ").replacingOccurrences(of: " I'm ", with: " you’re ")
            .replacingOccurrences(of: " myself", with: " yourself").replacingOccurrences(of: " me ", with: " you ")
        if !(t.hasSuffix(".") || t.hasSuffix("”")) { t += "." }
        return t
    }
}
