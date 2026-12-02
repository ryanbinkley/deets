import Foundation

/// The starting plan we suggest from someone's answers, and how we say it in plain English.
///
/// - Weekly amount: down to the WHO low-risk level (10 a week) for people above it, or to 60% of
///   today if that's still above 10 (a gentler first three months); a fifth less for people already
///   under it (to a half drink for very small amounts).
/// - Dry days: one more than today, at least two, at most four; never fewer than they keep today.
/// - Biggest day: about 70% of today's biggest, never more than 5 (the WHO counts 6 or more on one
///   occasion as heavy); after a yes to the safety question, 60% of today but at least 5. No limit
///   is suggested when their biggest day is three or fewer already.
/// - Each change takes a month, so the starting plan is a three-month change.
/// - Rules: today's dry days plus a midweek one (at least two, and a new one only while that leaves
///   two drinking days), a dry week every month and a dry January.
/// - A suggestion never loosens what they do today.
public enum PlanSuggestion {
    public static func weeklyGoal(for now: TypicalWeek) -> Double {
        let t = now.total
        if t > WHO.weeklyLowRisk { return max(WHO.weeklyLowRisk, (t * 0.6).rounded()) }
        // A fifth less, to a whole drink, or to a half when a whole one would round back up.
        let whole = (t * 0.8).rounded()
        return whole < t ? max(0, whole) : max(0, (t * 0.8 * 2).rounded(.down) / 2)
    }

    public static func steps(profile: DrinkingProfile, start: Day, gentle: Bool) -> StagedPlan {
        steps(now: profile.week, occasions: profile.occasions, start: start, gentle: gentle)
    }

    public static func rules(profile: DrinkingProfile, start: Day) -> RulesPlan {
        rules(now: profile.week, occasions: profile.occasions, start: start)
    }

    public static func steps(now: TypicalWeek, occasions: [Occasion], start: Day, gentle: Bool) -> StagedPlan {
        let dry = max(now.dryDays, min(4, max(2, now.dryDays + 1)))
        let big = gentle ? max(5, (now.biggest * 0.6).rounded(.down)) : min(5, max(3, (now.biggest * 0.7).rounded(.down)))
        // Three or fewer on their biggest day already: no limit to suggest.
        let biggest = now.biggest <= 3 ? now.biggest : min(big, max(1, now.biggest.rounded(.down)))
        return StagedPlan(start: start, now: now, occasions: occasions, dryGoal: dry,
                          biggestGoal: biggest, weeklyGoal: weeklyGoal(for: now), gentleOnly: gentle)
    }

    public static func rules(now: TypicalWeek, occasions: [Occasion], start: Day) -> RulesPlan {
        let today = Set((0..<7).filter { now.days[$0] == 0 })
        var dry = today
        for i in TypicalWeek.midweekFirst where dry.count < 2 { dry.insert(i) }
        if dry == today && dry.count <= 4, let i = TypicalWeek.midweekFirst.first(where: { !dry.contains($0) }) { dry.insert(i) }
        return RulesPlan(start: start, now: now, occasions: occasions, dryWeekdays: dry, dryWeeksPerMonth: 1,
                         dryMonths: [1], occasionsBend: true)
    }

    static let words = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
    /// "one drink", "three drinks", "2.5 drinks"
    public static func drinks(_ n: Double) -> String { word(n) + (n == 1 ? " drink" : " drinks") }

    static func word(_ n: Double) -> String {
        let i = Int(n.rounded())
        return n == n.rounded() && i >= 0 && i < words.count ? words[i] : Format.plain(n)
    }

    public struct Text: Equatable, Sendable {
        public let heading: String
        public let suggest: String
        public let extra: String
        public let numbers: [(value: String, label: String)]
        public static func == (a: Text, b: Text) -> Bool {
            a.heading == b.heading && a.suggest == b.suggest && a.extra == b.extra
                && a.numbers.map(\.value) == b.numbers.map(\.value) && a.numbers.map(\.label) == b.numbers.map(\.label)
        }
    }

    public static func text(for plan: StagedPlan) -> Text {
        let weekly = plan.goalTotal >= 3 ? plan.goalTotal.rounded() : (plan.goalTotal * 2).rounded() / 2
        let who = abs(weekly - WHO.weeklyLowRisk) < 0.5 ? ", the WHO’s low-risk level" : ""
        let dry = plan.dryGoal == 1 ? "one dry day" : "\(word(Double(plan.dryGoal))) dry days"
        let dryPart = plan.dryGoal > plan.now.dryDays ? "working up to \(dry) a week" : "holding on to your \(dry) a week"
        let suggest = plan.biggestGoal < plan.now.biggest - 0.05
            ? "We suggest \(dryPart), keeping any one day to \(drinks(plan.biggestGoal)) or fewer, and staying under \(drinks(weekly)) a week\(who)."
            : "We suggest \(dryPart) and staying under \(drinks(weekly)) a week\(who)."
        let extra: String
        if plan.gentleOnly {
            extra = "We’ll go gently because you sometimes feel shaky without a drink, and set the next stage together once you’re there."
        } else if !plan.occasions.isEmpty {
            extra = "One change at a time, with room left for " + list(plan.occasions.map { lowerFirst($0.name) }) + "."
        } else {
            extra = "One change at a time, each with a month to settle in."
        }
        return Text(heading: plan.totalWeeks == 12 ? "Over the next three months" : "Over the next \(plan.totalWeeks) weeks",
                    suggest: suggest, extra: extra,
                    numbers: [(String(plan.dryGoal), "dry days a week"),
                              (Format.plain(plan.biggestGoal), "drinks at most on any day"),
                              (Format.plain(weekly), "drinks a week at most")])
    }

    public static func text(for plan: RulesPlan) -> Text {
        var parts: [String] = []
        let n = plan.dryWeekdays.count
        if n > 0 { parts.append(n == 1 ? "one dry day every week" : "\(word(Double(n))) dry days every week") }
        if plan.dryWeeksPerMonth > 0 { parts.append(plan.dryWeeksPerMonth == 1 ? "one dry week every month" : "two dry weeks every month") }
        let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        if !plan.dryMonths.isEmpty { parts.append("a dry " + list(plan.dryMonths.sorted().map { monthNames[$0 - 1] })) }
        let sentence = parts.isEmpty ? "No dry days yet: add some below." : list(parts).prefix(1).uppercased() + list(parts).dropFirst() + "."
        let extra = plan.occasions.isEmpty
            ? "You’ll see the whole year on the next screen."
            : "Special occasions like " + lowerFirst(plan.occasions[0].name) + " can bend the rules. You’ll see the whole year on the next screen."
        return Text(heading: parts.count == 3 ? "Three rules to start with" : "Rules to start with",
                    suggest: sentence, extra: extra,
                    numbers: [(String(n), "dry days every week"), (String(plan.dryWeeksPerMonth), "dry week every month"),
                              (String(plan.dryMonths.count), "dry month a year")])
    }

    static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        case 2: return items[0] + " and " + items[1]
        default: return items.dropLast().joined(separator: ", ") + ", and " + items.last!
        }
    }

    static func lowerFirst(_ s: String) -> String {
        // Keep proper names (Christmas, Thanksgiving) capitalised; lower "The lake" → "the lake".
        let keep = ["Christmas", "Thanksgiving", "Easter", "New"]
        if keep.contains(where: { s.hasPrefix($0) }) { return s }
        return s.prefix(1).lowercased() + s.dropFirst()
    }
}
