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

extension DemoData {
    /// Made-up nights as an Oura ring writes them to Apple Health: in bed around 11, five sleep
    /// cycles (deep early, REM late), a few short wake-ups, and a rough night now and then. Four
    /// years of them, slowly getting better, with the ring off now and then.
    static func sleepNights(today: Day) -> [SleepNight] {
        var rng = SplitMix64(seed: 23)
        var samples: [SleepSample] = []
        var lows: [Day: Double] = [:]
        for back in 1...1440 {
            let night = today.adding(days: -back)
            let progress = 1 - Double(back) / 1440
            if rng.next() < 0.04 { continue }
            let rough = rng.next() < 0.16 - 0.06 * progress
            guard let bed = Calendar.current.date(from: DateComponents(
                year: night.year, month: night.month, day: night.day, hour: 22, minute: 40 + Int(rng.next() * 70))) else { continue }
            var t = bed
            func add(_ stage: SleepStage, _ minutes: Double) {
                guard minutes >= 1 else { return }
                let end = t.addingTimeInterval(minutes.rounded() * 60)
                samples.append(SleepSample(start: t, end: end, stage: stage, source: "Oura"))
                t = end
            }
            add(.awake, 4 + rng.next() * 14 + (rough ? 10 : 0))
            for cycle in 0..<5 {
                let deepBase: [Double] = [44, 30, 14, 5, 0]
                add(.light, 15 + rng.next() * 20)
                add(.deep, max(0, deepBase[cycle] * (0.8 + 0.35 * progress) + rng.next() * 12 - (rough ? 14 : 0)))
                add(.light, 10 + rng.next() * 12)
                add(.rem, Double(cycle == 0 ? 8 : 14 + cycle * 6) + rng.next() * 8 + progress * 6)
                if rng.next() < (rough ? 0.7 : 0.3) { add(.awake, 2 + rng.next() * (rough ? 18 : 8)) }
            }
            add(.awake, 3 + rng.next() * 6)
            samples.append(SleepSample(start: bed, end: t, stage: .inBed, source: "Oura"))
            lows[night] = (57 - 5 * progress + rng.next() * 4 + (rough ? 3 : 0)).rounded()
        }
        return SleepNight.nights(from: samples).map { n in
            var n = n
            n.lowestHeartRate = lows[n.night]
            return n
        }
    }

    /// What the Oura account adds to those nights: score, restfulness and HRV.
    static func ouraNights(today: Day) -> [OuraNight] {
        var rng = SplitMix64(seed: 29)
        return sleepNights(today: today).map { n in
            let deep = n.deep ?? 60
            let score = 72 + (deep - 110) * 0.18 + (n.asleep - 440) * 0.06 - (n.awake - 30) * 0.25 + (rng.next() - 0.5) * 6
            let rest = 92 - Double(n.wakeups ?? 0) * 3.5 - (n.awake - 20) * 0.45 + (rng.next() - 0.5) * 6
            return OuraNight(night: n.night, hrv: (38 + rng.next() * 22).rounded(),
                             score: Int(min(97, max(45, score)).rounded()),
                             restfulness: Int(min(98, max(35, rest)).rounded()))
        }
    }
}

extension DemoData {
    /// Made-up Withings weigh-ins, as Apple Health would have them: almost three years of most
    /// weekday mornings and fewer weekends, drifting down with a bump each holiday season and
    /// faster for the last ten weeks; body fat follows. Today has one.
    static func weighIns(today: Day) -> [WeighIn] {
        var rng = SplitMix64(seed: 913)
        func gauss() -> Double {
            var s = 0.0
            for _ in 0..<6 { s += rng.next() }
            return s - 3
        }
        let count = 1015, lb = WeightUnit.kgPerPound
        var out: [WeighIn] = []
        for back in stride(from: count, through: 0, by: -1) {
            let day = today.adding(days: -back)
            let weekend = day.weekday == 1 || day.weekday == 7
            let weighed = back == 0 || rng.next() < (weekend ? 0.45 : 0.82)
            let g1 = gauss(), g2 = gauss()
            guard weighed else { continue }
            let fromNewYear = Double(min(abs(day.dayOfYear - 4), Day.daysInYear(day.year) - day.dayOfYear + 4))
            let bump = 1.8 * exp(-(fromNewYear * fromNewYear) / (2 * 16 * 16))
            let weeksOnPlan = max(0, Double(73 - back) / 7)
            let t = 1 - Double(back) / Double(count)
            let pounds = 193.2 - 6.2 * t - 0.36 * weeksOnPlan + bump + g1
            let fat = 26.6 - 3.9 * t - 0.07 * weeksOnPlan + bump * 0.25 + g2 * 0.5
            out.append(WeighIn(day: day, kg: (pounds * 10).rounded() / 10 * lb, bodyFat: (fat * 10).rounded() / 10))
        }
        return out
    }
}

extension DemoData {
    /// When the made-up you started going for max heart rate: nine weeks before this one.
    static func activityStart(today: Day) -> Day { today.weekStart.adding(days: -63) }

    /// Made-up Apple Watch days since two Januaries ago: strength mostly Monday, Wednesday and
    /// Friday (more regular over time, an effort rated for most from the second autumn on), steps
    /// drifting up with weekend walks, intervals over 150 on Tuesday, Thursday and Saturday since
    /// `activityStart`, and short rowing sprints on Mondays and Wednesdays in the last three weeks.
    static func activity(today: Day) -> [ActivityDay] {
        var rng = SplitMix64(seed: 2611)
        func gauss() -> Double {
            var s = 0.0
            for _ in 0..<6 { s += rng.next() }
            return (s - 3) / 0.7071
        }
        let first = Day(year: today.year - 2, month: 1, day: 1)
        let count = first.days(to: today)
        let rated = Day(year: today.year - 2, month: 9, day: 16)
        let hrStart = activityStart(today: today)
        var out: [ActivityDay] = []
        for i in 0...count {
            let day = first.adding(days: i)
            let wd = day.weekday   // 1 Sunday … 7 Saturday
            let t = Double(i) / Double(max(1, count))
            let r = (0..<9).map { _ in rng.next() }
            let g1 = gauss(), g2 = gauss(), g3 = gauss()
            let liftDay = wd == 2 || wd == 4 || wd == 6
            let lifted = r[0] < (liftDay ? 0.6 + 0.22 * t : 0.05)
            let effort: Double? = lifted && day >= rated && r[1] < 0.9 ? min(10, max(3, (6.2 + g1 * 1.5).rounded())) : nil
            var steps = 5_600 + 1_800 * t + g2 * 2_300 + (wd == 1 || wd == 7 ? 1_500 : 0)
            if r[3] < 0.12 { steps += 6_000 + r[4] * 8_000 }
            if r[5] < 0.04 { steps *= 0.45 }
            steps = max(1_200, (steps / 10).rounded() * 10)
            let intervalDay = wd == 3 || wd == 5 || wd == 7
            let intervals = day >= hrStart ? intervalDay && r[6] < 0.82 : r[6] < 0.025
            var top = (119 + g3 * 8 + (lifted ? 17 : 0)).rounded()
            var times = top > 150 ? 1 : 0
            if intervals {
                top = 155 + (r[7] * 17).rounded()
                times = 2 + Int(r[8] * 4)
            }
            let rows = day >= today.adding(days: -20) && (wd == 2 || wd == 4) ? 2 + Int(r[4] * 3) : 0
            var start = Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day,
                                                                   hour: 17, minute: 40)) ?? day.date
            if wd == 7 || wd == 1 { start = start.addingTimeInterval(-7 * 3600) }
            let session = StrengthSession(start: start, minutes: (38 + r[2] * 24).rounded(), effort: effort)
            out.append(ActivityDay(day: day, steps: steps, maxHeartRate: top, timesOver: times,
                                   sprints: rows, strength: lifted ? [session] : []))
        }
        return out
    }

    /// Made-up Oura activity scores for the demo days: higher with more steps and a workout, and
    /// carried a little from the days before, as Oura's score is.
    static func ouraActivity(today: Day) -> [Day: Int] {
        var rng = SplitMix64(seed: 4127)
        var out: [Day: Int] = [:]
        var carry = 0.0
        for d in activity(today: today) {
            let own = 58 + min(26, d.steps / 1_000 * 1.9) + (d.strength.isEmpty ? 0 : 7) + Double(min(d.timesOver, 4))
            carry = 0.6 * carry + 0.4 * own
            let score = 0.55 * own + 0.45 * carry + (rng.next() - 0.5) * 8
            out[d.day] = Int(min(99, max(35, score)).rounded())
        }
        return out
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

// MARK: - Sharing (screenshots)

extension DemoData {
    /// Two partners on the owner's side: one following, one invite not opened yet.
    static func sharePartners(today: Day) -> [SharePartner] {
        let now = Date()
        return [
            SharePartner(id: "demo-partner-sabrina-0001", name: "Sabrina", sections: ShareSection.allCases,
                         createdAt: now.addingTimeInterval(-20 * 86_400), joinedAt: now.addingTimeInterval(-19 * 86_400),
                         readAt: now.addingTimeInterval(-3 * 3600), sentAt: now.addingTimeInterval(-40 * 60)),
            SharePartner(id: "demo-partner-steve-00002", name: "Steve", sections: [.activity, .weight],
                         createdAt: now.addingTimeInterval(-2 * 3600)),
        ]
    }

    /// Someone else's Deets as a partner sees it: the same sample data, under another name.
    @MainActor
    static func shareSnapshot(today: Day) -> ShareSnapshot {
        let schema = Schema([Entry.self, YearPlan.self, UsualOverride.self, PlanRecord.self, RuleCheck.self])
        let config = ModelConfiguration("demo-share", schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        var drinks: ShareSnapshot.Drinks?
        if let container = try? ModelContainer(for: schema, configurations: [config]) {
            seed(container.mainContext)
            drinks = ShareSnapshotBuilder.drinks(container.mainContext)
        }
        let all = SleepNights(health: sleepNights(today: today), oura: ouraNights(today: today))
        let nights = all.days.compactMap { (day: Day) -> SleepNight? in
            guard var n = all.byNight[day] else { return nil }
            n.segments = []
            return n
        }
        return ShareSnapshot(
            name: "Alex", sentAt: Date().addingTimeInterval(-2 * 3600),
            drinks: drinks,
            meditation: .init(sessions: meditation(today: today), plan: ""),
            sleep: .init(nights: nights, plans: "", oura: true),
            activity: .init(days: activity(today: today), plans: ""),
            weight: .init(weighIns: weighIns(today: today), plan: "", dotLow: 0, dotHigh: 0, unit: "lb"))
    }
}
