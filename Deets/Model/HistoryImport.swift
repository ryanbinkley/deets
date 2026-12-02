import Foundation
import SwiftData
import DeetsCore

/// Brings in a DrinkControl export, from Settings or the first launch. Drinks already imported are skipped.
enum HistoryImport {
    struct Outcome {
        let found: Int
        let added: Int
        let standardDrinks: Double
        let first: Day?
        let last: Day?
        /// The drinks this import added, so it can be undone.
        let addedKeys: [String]

        /// "1,412 drinks · March 2024 to November 2026"
        var detail: String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US")
            f.dateFormat = "MMMM yyyy"
            var s = "\(Format.whole(Double(found))) \(found == 1 ? "drink" : "drinks")"
            if let first, let last {
                let a = f.string(from: first.date), b = f.string(from: last.date)
                s += " · " + (a == b ? a : "\(a) to \(b)")
            }
            return s
        }
    }

    enum Failure: LocalizedError {
        case notDrinkControl([String])
        case unreadable(String)

        var errorDescription: String? {
            switch self {
            case .notDrinkControl(let columns):
                return "That file doesn’t look like a DrinkControl export (it’s missing \(columns.joined(separator: ", ")))."
            case .unreadable(let why):
                return "Couldn’t read that file: \(why)"
            }
        }
    }

    @MainActor
    static func run(_ url: URL, existing entries: [Entry], context: ModelContext) throws -> Outcome {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let drinks: [ImportedDrink]
        do {
            let text = String(decoding: try Data(contentsOf: url), as: UTF8.self)
            drinks = try DrinkControlImport.parse(text)
        } catch DrinkControlImport.Failure.missingColumns(let columns) {
            throw Failure.notDrinkControl(columns)
        } catch {
            throw Failure.unreadable(error.localizedDescription)
        }
        let seen = Set(entries.map(\.importKey))
        var keys: [String] = []
        for drink in drinks where !seen.contains(drink.sourceKey) {
            context.insert(Entry(day: drink.day, recipe: drink.recipe, count: drink.count,
                                 importKey: drink.sourceKey, loggedAt: drink.day.date))
            keys.append(drink.sourceKey)
        }
        try? context.save()
        let days = drinks.map(\.day)
        return Outcome(found: drinks.count, added: keys.count, standardDrinks: drinks.reduce(0) { $0 + $1.standardDrinks },
                       first: days.min(), last: days.max(), addedKeys: keys)
    }
}
