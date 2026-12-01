import Foundation
import SwiftData
import DeetsCore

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
    static var isDemo: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }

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
