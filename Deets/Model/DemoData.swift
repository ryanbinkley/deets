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

extension DemoData {
    /// Made-up TM sessions, as Apple Health would have them: usually twice a day (morning and late
    /// afternoon, about 20 minutes), sometimes once, now and then missed. Today has the morning one.
    static func meditation(today: Day) -> [MeditationSession] {
        var rng = SplitMix64(seed: 11)
        var out: [MeditationSession] = []
        func at(_ day: Day, _ minuteOfDay: Int, _ length: Int) -> MeditationSession {
            let start = Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day,
                                                                   hour: minuteOfDay / 60, minute: minuteOfDay % 60)) ?? day.date
            return MeditationSession(start: start, end: start.addingTimeInterval(Double(length) * 60), source: "TM")
        }
        for back in 0...520 {
            let day = today.adding(days: -back)
            let morning = at(day, 375 + Int(rng.next() * 75), 19 + Int(rng.next() * 4))
            let evening = at(day, 1005 + Int(rng.next() * 100), 19 + Int(rng.next() * 5))
            let roll = rng.next()
            if back == 0 {
                out.append(morning)
            } else if roll < 0.04 {
                continue
            } else if roll < 0.13 {
                out.append(rng.next() < 0.6 ? morning : evening)
            } else {
                out += [morning, evening]
            }
        }
        return out.sorted { $0.start < $1.start }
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
