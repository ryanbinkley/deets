import Foundation

/// One exact drink: kind, name, size and strength. Two recipes match when they round to the same
/// millilitre and the same tenth of a percent.
public struct DrinkRecipe: Hashable, Sendable {
    public let kind: DrinkKind
    public let name: String
    public let volumeML: Double
    /// Percent ABV (13 means 13%).
    public let abv: Double

    public init(kind: DrinkKind, name: String, volumeML: Double, abv: Double) {
        self.kind = kind
        self.name = name
        self.volumeML = volumeML
        self.abv = abv
    }

    public var standardDrinks: Double { StandardDrink.count(volumeML: volumeML, abv: abv) }

    /// Stable text form of the recipe's identity, for storing edits to The Usual.
    public var key: String { identity.joined(separator: "|") }

    private var identity: [String] {
        [kind.rawValue, name.lowercased(), String(Int(volumeML.rounded())), String(Int((abv * 10).rounded()))]
    }

    public static func == (a: DrinkRecipe, b: DrinkRecipe) -> Bool { a.identity == b.identity }
    public func hash(into hasher: inout Hasher) { hasher.combine(identity) }
}

public struct LoggedDrink: Sendable {
    public let day: Day
    public let recipe: DrinkRecipe
    public let count: Int

    public init(day: Day, recipe: DrinkRecipe, count: Int) {
        self.day = day
        self.recipe = recipe
        self.count = count
    }
}

/// The three drinks offered for one-tap logging.
///
/// Ranked by how many of each exact drink were logged in the last 60 days; ties go to the one
/// logged most recently. Gaps are filled from all-time favourites, then from sensible defaults,
/// so a dry stretch never leaves the list empty.
public enum TheUsual {
    public static let defaults: [DrinkRecipe] = [
        DrinkRecipe(kind: .wine, name: "Wine", volumeML: 177, abv: 13),
        DrinkRecipe(kind: .beer, name: "Pint", volumeML: 473, abv: 5.8),
        DrinkRecipe(kind: .beer, name: "Longneck", volumeML: 355, abv: 4.5)
    ]

    /// `replacing` maps a recipe's `key` to the recipe that should stand in for it from now on
    /// (when you change a Usual's size or strength). Past entries keep what was logged; they
    /// just count toward the replacement when ranking.
    public static func pick(from log: [LoggedDrink], today: Day, limit: Int = 3,
                            windowDays: Int = 60, fallback: [DrinkRecipe] = defaults,
                            replacing: [String: DrinkRecipe] = [:]) -> [DrinkRecipe] {
        func swap(_ r: DrinkRecipe) -> DrinkRecipe { replacing[r.key] ?? r }
        let mapped = replacing.isEmpty ? log : log.map { LoggedDrink(day: $0.day, recipe: swap($0.recipe), count: $0.count) }
        let start = today.adding(days: -(windowDays - 1))
        let recent = mapped.filter { $0.day >= start && $0.day <= today }
        var picks: [DrinkRecipe] = []
        for recipe in ranked(recent) + ranked(mapped) + fallback.map(swap) where !picks.contains(recipe) {
            picks.append(recipe)
            if picks.count == limit { break }
        }
        return picks
    }

    static func ranked(_ items: [LoggedDrink]) -> [DrinkRecipe] {
        var drinks: [DrinkRecipe: Int] = [:]
        var latest: [DrinkRecipe: Day] = [:]
        for item in items {
            drinks[item.recipe, default: 0] += item.count
            if let seen = latest[item.recipe], seen >= item.day { continue }
            latest[item.recipe] = item.day
        }
        return drinks.keys.sorted { a, b in
            if drinks[a]! != drinks[b]! { return drinks[a]! > drinks[b]! }
            if latest[a]! != latest[b]! { return latest[a]! > latest[b]! }
            return (a.name, a.volumeML, a.abv) < (b.name, b.volumeML, b.abv)
        }
    }
}
