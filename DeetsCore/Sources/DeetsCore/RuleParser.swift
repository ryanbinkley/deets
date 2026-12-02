import Foundation

/// Reads a custom rule written in their own words and folds it into a rules plan.
///
/// On iPhones with Apple Intelligence the app asks the on-device model first; this recogniser is
/// the fallback, and handles the common shapes: weekdays, weekends, months, Lent, "three dry days a
/// week", "a dry week every month", "no more than 3", and times of day. A rule that changes which
/// days are dry, or the daily limit, goes into the plan; anything else becomes a habit rule tracked
/// from log times or in the bedtime check-in.
public enum RuleParser {
    public enum Outcome: Equatable, Sendable {
        /// The plan with the rule built in, and what changed, in words.
        case changed(RulesPlan, said: [String])
        /// A rule the calendar can't show.
        case habit(HabitRule)
    }

    static let weekdays = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    static let dayNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    static let months = ["january", "february", "march", "april", "may", "june", "july",
                         "august", "september", "october", "november", "december"]
    static let numbers = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7]

    static func number(_ word: String) -> Int? { numbers[word] ?? Int(word) }

    /// The first match's capture groups (index 0 is the whole match), or nil.
    static func match(_ pattern: String, _ s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: s).map { String(s[$0]) } ?? ""
        }
    }

    static func has(_ pattern: String, _ s: String) -> Bool { match(pattern, s) != nil }

    public static func apply(_ text: String, to plan: RulesPlan) -> Outcome {
        let s = " " + text.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "‘", with: "'") + " "
        var p = plan
        var said: [String] = []

        if has("\\blent\\b", s) {
            let lent = Holidays.lent(after: plan.start)
            p.stretches.removeAll { $0.name == "Lent" }
            p.stretches.append(lent)
            said.append("dry for Lent, \(short(lent.from)) to \(short(lent.to))")
        }

        var daysChanged = false
        if has("only (on )?(the )?weekends?", s) || has("\\b(no|never|not|dry|sober)\\b.*\\bweek(day|night)s\\b", s) {
            p.dryWeekdays.formUnion(0...4)
            daysChanged = true
            said.append("Monday to Friday are dry days")
        } else if has("\\b(no|never|not|dry|sober)\\b.*\\bweekends?\\b", s) {
            p.dryWeekdays.formUnion([5, 6])
            daysChanged = true
            said.append("Saturday and Sunday are dry days")
        }

        let dayHits = weekdays.indices.filter { has("\\b\(weekdays[$0])s?\\b", s) }
        if !dayHits.isEmpty && !daysChanged {
            p.dryWeekdays.formUnion(dayHits)
            daysChanged = true
            said.append(dayHits.map { dayNames[$0] + "s" }.joined(separator: " and ") + " are dry days")
        }

        let monthHits = months.indices.filter { i in
            months[i] == "may" ? has("\\b(in|dry|sober|during|for|all of) may\\b", s) : has("\\b\(months[i])\\b", s)
        }
        if !monthHits.isEmpty {
            p.dryMonths.formUnion(monthHits.map { $0 + 1 })
            let names = monthHits.map { months[$0].prefix(1).uppercased() + months[$0].dropFirst() }
            said.append(names.joined(separator: " and ") + (monthHits.count > 1 ? " are dry months" : " is a dry month"))
        }

        if !daysChanged, let m = match("\\b(\\w+) (dry|sober|alcohol-free) days?\\b", s), let n = number(m[1]) {
            let count = min(7, n)
            var keep = Array(p.dryWeekdays.sorted().prefix(count))
            for i in TypicalWeek.midweekFirst where keep.count < count && !keep.contains(i) { keep.append(i) }
            p.dryWeekdays = Set(keep)
            said.append(count == 1 ? "1 dry day every week" : "\(count) dry days every week")
        }

        if let m = match("\\b(\\w+) (dry|sober|alcohol-free) weeks?\\b", s), let n = number(m[1]) {
            p.dryWeeksPerMonth = min(2, n)
            said.append(p.dryWeeksPerMonth == 1 ? "1 dry week every month" : "\(p.dryWeeksPerMonth) dry weeks every month")
        }

        if let m = match("(no more than|at most|maximum of|max of|max|limit of|limit|cap at|up to) (\\w+)", s), let n = number(m[2]) {
            p.dailyLimit = Double(n)
            said.append("no more than \(n) on any day")
        }

        if !said.isEmpty { return .changed(p, said: said) }
        let timed = has("\\b(before|after|until) \\d", s) || has("\\b(noon|pm|am|o'clock|evening|morning)\\b", s)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return .habit(HabitRule(text: trimmed, tracking: timed ? .logTimes : .checkIn))
    }

    static func short(_ d: Day) -> String {
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(names[d.month - 1]) \(d.day)"
    }
}

public enum Holidays {
    /// Western Easter Sunday (the anonymous Gregorian algorithm).
    public static func easter(_ year: Int) -> Day {
        let a = year % 19, b = year / 100, c = year % 100
        let d = b / 4, e = b % 4, f = (b + 8) / 25, g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4, k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = (h + l - 7 * m + 114) % 31 + 1
        return Day(year: year, month: month, day: day)
    }

    /// The next Lent that hasn't ended by `day`: Ash Wednesday through Holy Saturday.
    public static func lent(after day: Day) -> DryStretch {
        var year = day.year
        while easter(year).adding(days: -1) < day { year += 1 }
        let e = easter(year)
        return DryStretch(name: "Lent", from: e.adding(days: -46), to: e.adding(days: -1))
    }
}
