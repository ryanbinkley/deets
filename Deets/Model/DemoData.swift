import Foundation
import SwiftData
import DeetsCore

/// Made-up history for screenshots (`-demo`): about two years of a light, weekend-leaning drinker.
enum DemoData {
    @MainActor
    static func seed(_ context: ModelContext) {
        let today = AppClock.today
        var rng = SplitMix64(seed: 7)
        let wine = TheUsual.defaults[0], pint = TheUsual.defaults[1], longneck = TheUsual.defaults[2]
        for back in 1...700 {
            let day = today.adding(days: -back)
            // Fri/Sat more likely; nothing in the last week so the dry streak shows.
            let weekdayChance: [Int: Double] = [6: 0.45, 7: 0.5, 1: 0.2]   // Fri, Sat, Sun
            let chance = back < 7 ? 0 : (weekdayChance[day.weekday] ?? 0.1)
            guard rng.next() < chance else { continue }
            let roll = rng.next()
            let recipe = roll < 0.55 ? wine : roll < 0.8 ? pint : longneck
            let count = 1 + Int(rng.next() * 3)
            context.insert(Entry(day: day, recipe: recipe, count: count, loggedAt: day.date))
        }
        context.insert(YearPlan(year: today.year, amount: 250))
        try? context.save()
    }
}

/// Small deterministic random generator so demo data is the same every run.
struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        return Double(z >> 11) / Double(1 << 53)
    }
}
