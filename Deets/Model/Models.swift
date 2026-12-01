import Foundation
import SwiftData
import DeetsCore

// Changing a model? Update CloudKit/schema.ckdb to match (see CloudKit/README.md).

/// One logged entry: a drink, how many of it, and the day it counts for.
///
/// Every property has a default so the store can sync through CloudKit.
@Model
final class Entry {
    var uuid: UUID = UUID()
    /// "2026-11-24": the day the drink counts for.
    var dayKey: String = ""
    var loggedAt: Date = Date()
    var kindRaw: String = DrinkKind.wine.rawValue
    var name: String = ""
    var volumeML: Double = 0
    /// Percent ABV (13 means 13%).
    var abv: Double = 0
    var count: Int = 1
    var note: String = ""
    /// Set for imported rows so a second import of the same file adds nothing.
    var importKey: String = ""

    init(day: Day, recipe: DrinkRecipe, count: Int = 1, note: String = "", importKey: String = "", loggedAt: Date = .now) {
        self.dayKey = day.key
        self.kindRaw = recipe.kind.rawValue
        self.name = recipe.name
        self.volumeML = recipe.volumeML
        self.abv = recipe.abv
        self.count = count
        self.note = note
        self.importKey = importKey
        self.loggedAt = loggedAt
    }

    var day: Day { Day(key: dayKey) ?? Day(loggedAt) }
    var kind: DrinkKind { DrinkKind(rawValue: kindRaw) ?? .wine }
    var recipe: DrinkRecipe { DrinkRecipe(kind: kind, name: name, volumeML: volumeML, abv: abv) }
    var standardDrinks: Double { StandardDrink.count(volumeML: volumeML, abv: abv, count: count) }
    var logged: LoggedDrink { LoggedDrink(day: day, recipe: recipe, count: count) }
}

/// The plan for one calendar year, in standard drinks.
@Model
final class YearPlan {
    var year: Int = 2026
    var amount: Double = 250

    init(year: Int, amount: Double) {
        self.year = year
        self.amount = amount
    }
}

/// "From now on, use this instead": an edit to one of The Usual (e.g. Wine 10% → 13%).
/// Synced through iCloud like everything else.
@Model
final class UsualOverride {
    /// `DrinkRecipe.key` of the recipe being replaced.
    var fromKey: String = ""
    var kindRaw: String = DrinkKind.wine.rawValue
    var name: String = ""
    var volumeML: Double = 0
    var abv: Double = 0
    var updatedAt: Date = Date()

    init(from old: DrinkRecipe, to new: DrinkRecipe) {
        self.fromKey = old.key
        set(new)
    }

    var recipe: DrinkRecipe {
        DrinkRecipe(kind: DrinkKind(rawValue: kindRaw) ?? .wine, name: name, volumeML: volumeML, abv: abv)
    }

    func set(_ r: DrinkRecipe) {
        kindRaw = r.kind.rawValue
        name = r.name
        volumeML = r.volumeML
        abv = r.abv
        updatedAt = .now
    }
}

extension Array where Element == UsualOverride {
    var replacements: [String: DrinkRecipe] {
        var out: [String: DrinkRecipe] = [:]
        for o in sorted(by: { $0.updatedAt < $1.updatedAt }) { out[o.fromKey] = o.recipe }
        return out
    }
}

enum UsualStore {
    /// The three drinks offered for one-tap logging, with any edits applied.
    static func current(entries: [Entry], overrides: [UsualOverride], today: Day = AppClock.today) -> [DrinkRecipe] {
        TheUsual.pick(from: entries.map(\.logged), today: today, replacing: overrides.replacements)
    }

    /// Replace `old` with `new` from now on. Anything that already pointed at `old` follows along.
    @MainActor
    static func replace(_ old: DrinkRecipe, with new: DrinkRecipe, overrides: [UsualOverride], context: ModelContext) {
        guard old != new else { return }
        for o in overrides where o.recipe == old { o.set(new) }
        if let existing = overrides.first(where: { $0.fromKey == old.key }) {
            existing.set(new)
        } else {
            context.insert(UsualOverride(from: old, to: new))
        }
        try? context.save()
    }
}

enum PlanStore {
    /// The year's plan; until one is set, the WHO low-risk level.
    static func amount(for year: Int, in plans: [YearPlan]) -> Double {
        plans.first { $0.year == year }?.amount ?? WHO.annualLowRisk(year)
    }

    @MainActor
    static func set(_ amount: Double, for year: Int, in plans: [YearPlan], context: ModelContext) {
        if let plan = plans.first(where: { $0.year == year }) {
            plan.amount = amount
        } else {
            context.insert(YearPlan(year: year, amount: amount))
        }
        try? context.save()
    }
}

extension Array where Element == Entry {
    var totals: DayTotals { DayTotals(map { ($0.day, $0.standardDrinks) }) }
}

enum AppClock {
    static var isDemo: Bool { has("-demo") }
    static func has(_ argument: String) -> Bool { ProcessInfo.processInfo.arguments.contains(argument) }

    /// Today, or the day passed as `-today 2026-12-01` (for repeatable screenshots).
    static var today: Day {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-today"), i + 1 < args.count, let day = Day(key: args[i + 1]) {
            return day
        }
        return Day(Date())
    }
}

extension Day {
    /// Noon on this day in the device's time zone.
    var date: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = format
        return f
    }
    private static let long = formatter("EEEE, MMMM d")
    private static let short = formatter("MMM d")
    private static let weekdayShort = formatter("EEE")

    var longTitle: String { Day.long.string(from: date) }          // Tuesday, December 1
    var shortTitle: String { Day.short.string(from: date) }        // Dec 1
    var weekdayName: String { Day.weekdayShort.string(from: date) } // Tue
    var initial: String { String(weekdayName.prefix(1)) }          // T
}
