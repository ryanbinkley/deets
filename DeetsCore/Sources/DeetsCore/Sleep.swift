import Foundation

// Sleep, from Apple Health (any ring, watch or app that writes sleep there) and, when connected, the
// Oura account, which adds what Oura keeps to itself: sleep score, restfulness and HRV.
//
// A night is named for the evening it started: a sleep from 11 pm Tuesday to 7 am Wednesday is
// "Tuesday night". Anything that starts between noon one day and noon the next belongs to the same
// night, so going to bed at 1 am still counts as the night before.

/// A sleep stage, as Apple Health and Oura record them. `asleep` is sleep without a stage (older
/// watches, apps that don't do stages); `light` is what Apple Health calls Core.
public enum SleepStage: String, Codable, CaseIterable, Sendable {
    case inBed, asleep, awake, light, deep, rem

    public var isAsleep: Bool { self == .asleep || self == .light || self == .deep || self == .rem }

    /// When samples overlap, the more specific one wins: a staged sample over plain "asleep",
    /// anything asleep over awake, and everything over "in bed".
    var priority: Int {
        switch self {
        case .inBed: return 0
        case .awake: return 1
        case .asleep: return 2
        case .light: return 3
        case .rem: return 4
        case .deep: return 5
        }
    }
}

/// One Apple Health sleep sample: a stage from `start` to `end`, written by `source` ("Oura").
public struct SleepSample: Hashable, Sendable {
    public let start: Date
    public let end: Date
    public let stage: SleepStage
    public let source: String

    public init(start: Date, end: Date, stage: SleepStage, source: String) {
        self.start = start
        self.end = max(start, end)
        self.stage = stage
        self.source = source
    }
}

/// A stretch of one stage, for drawing the night.
public struct SleepSegment: Hashable, Codable, Sendable {
    public let stage: SleepStage
    public let start: Date
    public let end: Date

    public init(stage: SleepStage, start: Date, end: Date) {
        self.stage = stage
        self.start = start
        self.end = max(start, end)
    }

    public var minutes: Double { end.timeIntervalSince(start) / 60 }
}

/// One night's sleep: the main sleep of the night (the longest, so a nap doesn't replace it), from
/// one source (the one with the most sleep, so a ring and a watch on the same night don't add up).
public struct SleepNight: Hashable, Sendable {
    /// The evening the night started.
    public var night: Day
    public var bedtime: Date
    public var wake: Date
    /// Minutes asleep, and awake between bedtime and getting up.
    public var asleep: Double
    public var awake: Double
    /// Minutes in each stage; nil when the source doesn't record stages.
    public var deep: Double?
    public var light: Double?
    public var rem: Double?
    /// Minutes from bedtime to falling asleep, when the source shows it.
    public var latency: Double?
    /// Times awake for a minute or more between falling asleep and the last waking.
    public var wakeups: Int?
    public var lowestHeartRate: Double?
    /// Average heart rate variability (ms), from Oura.
    public var hrv: Double?
    /// From the Oura account: the sleep score and its restfulness contributor, both 0–100.
    public var score: Int?
    public var restfulness: Int?
    public var segments: [SleepSegment]
    /// Who wrote it: "Oura" for the Oura account, else the Apple Health source.
    public var source: String
    /// True when the numbers come from the Oura account.
    public var fromOura: Bool

    public init(night: Day, bedtime: Date, wake: Date, asleep: Double, awake: Double, deep: Double? = nil,
                light: Double? = nil, rem: Double? = nil, latency: Double? = nil, wakeups: Int? = nil,
                lowestHeartRate: Double? = nil, hrv: Double? = nil, score: Int? = nil, restfulness: Int? = nil,
                segments: [SleepSegment] = [], source: String, fromOura: Bool = false) {
        self.night = night
        self.bedtime = bedtime
        self.wake = max(bedtime, wake)
        self.asleep = asleep
        self.awake = awake
        self.deep = deep
        self.light = light
        self.rem = rem
        self.latency = latency
        self.wakeups = wakeups
        self.lowestHeartRate = lowestHeartRate
        self.hrv = hrv
        self.score = score
        self.restfulness = restfulness
        self.segments = segments
        self.source = source
        self.fromOura = fromOura
    }

    /// Minutes from bedtime to getting up.
    public var inBed: Double { wake.timeIntervalSince(bedtime) / 60 }
    /// Share of the time in bed spent asleep, 0–1.
    public var efficiency: Double { inBed > 0 ? min(1, asleep / inBed) : 0 }
    public var hasStages: Bool { deep != nil || light != nil || rem != nil }

    /// The night a sleep starting at `start` belongs to: noon to noon.
    public static func night(startingAt start: Date, calendar: Calendar) -> Day {
        Day(start.addingTimeInterval(-12 * 3600), calendar: calendar)
    }

    /// Nights from Apple Health samples. Each source's samples are grouped into sleeps (a gap of
    /// more than an hour starts a new one); each night keeps the sleep with the most time asleep.
    public static func nights(from samples: [SleepSample], calendar: Calendar = .current) -> [SleepNight] {
        var best: [Day: SleepNight] = [:]
        for (source, own) in Dictionary(grouping: samples, by: \.source) {
            for cluster in clusters(own.sorted { $0.start < $1.start }) {
                guard let n = night(from: cluster, source: source, calendar: calendar) else { continue }
                if let current = best[n.night], current.asleep >= n.asleep { continue }
                best[n.night] = n
            }
        }
        return best.values.sorted { $0.night < $1.night }
    }

    static func clusters(_ sorted: [SleepSample]) -> [[SleepSample]] {
        var out: [[SleepSample]] = []
        var end = Date.distantPast
        for s in sorted {
            if out.isEmpty || s.start.timeIntervalSince(end) > 3600 {
                out.append([s])
                end = s.end
            } else {
                out[out.count - 1].append(s)
                end = max(end, s.end)
            }
        }
        return out
    }

    /// One sleep's samples as a single timeline: where samples overlap, the more specific stage wins.
    static func flatten(_ samples: [SleepSample]) -> [SleepSegment] {
        let edges = Array(Set(samples.flatMap { [$0.start, $0.end] })).sorted()
        var out: [SleepSegment] = []
        for (a, b) in zip(edges, edges.dropFirst()) {
            var stage: SleepStage?
            for s in samples where s.start <= a && s.end >= b {
                if stage == nil || s.stage.priority > stage!.priority { stage = s.stage }
            }
            guard let stage else { continue }
            if let last = out.last, last.stage == stage, last.end == a {
                out[out.count - 1] = SleepSegment(stage: stage, start: last.start, end: b)
            } else {
                out.append(SleepSegment(stage: stage, start: a, end: b))
            }
        }
        return out
    }

    static func night(from samples: [SleepSample], source: String, calendar: Calendar) -> SleepNight? {
        let segments = flatten(samples)
        let sleep = segments.filter { $0.stage.isAsleep }
        guard let first = sleep.first, let last = sleep.last,
              let bedtime = samples.map(\.start).min(), let wake = samples.map(\.end).max() else { return nil }
        let asleep = sleep.reduce(0) { $0 + $1.minutes }
        guard asleep > 0 else { return nil }
        let staged = segments.contains { $0.stage == .light || $0.stage == .deep || $0.stage == .rem }
        func total(_ stage: SleepStage) -> Double? {
            staged ? segments.filter { $0.stage == stage }.reduce(0) { $0 + $1.minutes } : nil
        }
        let (awakeInside, wakeups) = awakeBetween(segments, from: first.start, to: last.end)
        let awakeOutside = segments.filter { $0.stage == .awake && ($0.end <= first.start || $0.start >= last.end) }
            .reduce(0) { $0 + $1.minutes }
        return SleepNight(
            night: night(startingAt: bedtime, calendar: calendar), bedtime: bedtime, wake: wake,
            asleep: asleep, awake: awakeInside + awakeOutside,
            deep: total(.deep), light: total(.light), rem: total(.rem),
            latency: first.start > bedtime ? first.start.timeIntervalSince(bedtime) / 60 : nil,
            wakeups: wakeups, segments: segments, source: source)
    }

    /// Minutes not asleep between `from` and `to` (awake, only in bed, or nothing recorded), and how
    /// many separate times that was for a minute or more.
    static func awakeBetween(_ segments: [SleepSegment], from: Date, to: Date) -> (minutes: Double, times: Int) {
        var minutes = 0.0, times = 0
        var cursor = from
        var run = 0.0
        func close() {
            if run >= 1 { times += 1 }
            minutes += run
            run = 0
        }
        for s in segments where s.end > from && s.start < to {
            let a = max(s.start, from), b = min(s.end, to)
            if a > cursor { run += a.timeIntervalSince(cursor) / 60 }
            if s.stage.isAsleep { close() } else { run += b.timeIntervalSince(a) / 60 }
            cursor = max(cursor, b)
        }
        if to > cursor { run += to.timeIntervalSince(cursor) / 60 }
        close()
        return (minutes, times)
    }
}

/// Lowest heart rate per hour (from an Apple Health statistics query), to find each night's lowest
/// without loading every reading of the year.
public struct HeartRateLows: Sendable {
    let hours: [(start: Date, bpm: Double)]

    public init(hourly: [(start: Date, bpm: Double)]) {
        hours = hourly.filter { $0.bpm > 0 }.sorted { $0.start < $1.start }
    }

    /// The lowest reading in any hour that overlaps `from`…`to`.
    public func lowest(from: Date, to: Date) -> Double? {
        var lo = 0, hi = hours.count
        let first = from.addingTimeInterval(-3600)
        while lo < hi {
            let mid = (lo + hi) / 2
            if hours[mid].start <= first { lo = mid + 1 } else { hi = mid }
        }
        var best: Double?
        var i = lo
        while i < hours.count, hours[i].start < to {
            best = min(best ?? .infinity, hours[i].bpm)
            i += 1
        }
        return best
    }
}

// MARK: - Oura

/// What the Oura account says about one night, ready to merge with Apple Health.
public struct OuraNight: Hashable, Sendable {
    public var night: Day
    public var bedtime: Date?
    public var wake: Date?
    public var asleep: Double?
    public var awake: Double?
    public var deep: Double?
    public var light: Double?
    public var rem: Double?
    public var latency: Double?
    public var lowestHeartRate: Double?
    public var hrv: Double?
    public var score: Int?
    public var restfulness: Int?
    public var segments: [SleepSegment]

    public init(night: Day, bedtime: Date? = nil, wake: Date? = nil, asleep: Double? = nil, awake: Double? = nil,
                deep: Double? = nil, light: Double? = nil, rem: Double? = nil, latency: Double? = nil,
                lowestHeartRate: Double? = nil, hrv: Double? = nil, score: Int? = nil, restfulness: Int? = nil,
                segments: [SleepSegment] = []) {
        self.night = night
        self.bedtime = bedtime
        self.wake = wake
        self.asleep = asleep
        self.awake = awake
        self.deep = deep
        self.light = light
        self.rem = rem
        self.latency = latency
        self.lowestHeartRate = lowestHeartRate
        self.hrv = hrv
        self.score = score
        self.restfulness = restfulness
        self.segments = segments
    }

    /// Joins Oura's sleep periods and daily sleep scores into nights. Only Oura's main sleep of a
    /// night ("long_sleep") counts, so a nap never stands in for the night; a score joins the period
    /// with the same `day`.
    public static func nights(sleep: [OuraSleep], daily: [OuraDailySleep], calendar: Calendar = .current) -> [OuraNight] {
        var main: [Day: OuraSleep] = [:]
        for s in sleep where s.type == nil || s.type == "long_sleep" {
            guard let start = OuraAPI.date(s.bedtimeStart) else { continue }
            let night = SleepNight.night(startingAt: start, calendar: calendar)
            if let current = main[night], current.rank >= s.rank { continue }
            main[night] = s
        }
        var out: [Day: OuraNight] = [:]
        var nightForDay: [String: Day] = [:]
        for (night, s) in main {
            nightForDay[s.day] = night
            let start = OuraAPI.date(s.bedtimeStart)
            let m = { (seconds: Double?) in seconds.map { $0 / 60 } }
            out[night] = OuraNight(
                night: night, bedtime: start, wake: OuraAPI.date(s.bedtimeEnd),
                asleep: m(s.totalSleepDuration), awake: m(s.awakeTime), deep: m(s.deepSleepDuration),
                light: m(s.lightSleepDuration), rem: m(s.remSleepDuration), latency: m(s.latency),
                lowestHeartRate: s.lowestHeartRate, hrv: s.averageHrv,
                segments: start.map { OuraAPI.segments(s.sleepPhase5Min ?? "", from: $0) } ?? [])
        }
        for d in daily {
            guard let night = nightForDay[d.day] ?? Day(key: d.day)?.adding(days: -1) else { continue }
            var n = out[night] ?? OuraNight(night: night)
            n.score = d.score
            n.restfulness = d.contributors?.restfulness
            out[night] = n
        }
        return out.values.sorted { $0.night < $1.night }
    }
}

/// Oura API v2 documents, as `GET /v2/usercollection/sleep` and `/daily_sleep` return them. Every
/// field Deets doesn't need to find the night is optional, so a missing number never drops a night.
public struct OuraSleep: Codable, Hashable, Sendable {
    public let day: String
    public let bedtimeStart: String
    public let bedtimeEnd: String
    public let type: String?
    public let totalSleepDuration: Double?
    public let awakeTime: Double?
    public let deepSleepDuration: Double?
    public let lightSleepDuration: Double?
    public let remSleepDuration: Double?
    public let timeInBed: Double?
    public let latency: Double?
    public let lowestHeartRate: Double?
    public let averageHrv: Double?
    public let sleepPhase5Min: String?

    enum CodingKeys: String, CodingKey {
        case day, type, latency
        case bedtimeStart = "bedtime_start", bedtimeEnd = "bedtime_end"
        case totalSleepDuration = "total_sleep_duration", awakeTime = "awake_time"
        case deepSleepDuration = "deep_sleep_duration", lightSleepDuration = "light_sleep_duration"
        case remSleepDuration = "rem_sleep_duration", timeInBed = "time_in_bed"
        case lowestHeartRate = "lowest_heart_rate", averageHrv = "average_hrv"
        case sleepPhase5Min = "sleep_phase_5_min"
    }

    /// The longest wins when a night has two main sleeps.
    var rank: Double { totalSleepDuration ?? 0 }
}

public struct OuraDailySleep: Codable, Hashable, Sendable {
    public struct Contributors: Codable, Hashable, Sendable {
        public let deepSleep: Int?
        public let efficiency: Int?
        public let latency: Int?
        public let remSleep: Int?
        public let restfulness: Int?
        public let timing: Int?
        public let totalSleep: Int?

        enum CodingKeys: String, CodingKey {
            case efficiency, latency, restfulness, timing
            case deepSleep = "deep_sleep", remSleep = "rem_sleep", totalSleep = "total_sleep"
        }
    }

    public let day: String
    public let score: Int?
    public let contributors: Contributors?
}

/// One page of an Oura list; `nextToken` asks for the next.
public struct OuraPage<Item: Codable & Sendable>: Codable, Sendable {
    public let data: [Item]
    public let nextToken: String?

    enum CodingKeys: String, CodingKey {
        case data
        case nextToken = "next_token"
    }
}

public enum OuraAPI {
    /// "2026-12-08T23:11:30.000+01:00" (fractional seconds or not).
    public static func date(_ text: String) -> Date? {
        var s = text
        if let t = s.firstIndex(of: "T"), let dot = s[t...].firstIndex(of: ".") {
            var end = s.index(after: dot)
            while end < s.endIndex, s[end].isNumber { end = s.index(after: end) }
            s.removeSubrange(dot..<end)
        }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// Oura's five-minute stages ("1" deep, "2" light, "3" REM, "4" awake) as segments from `start`.
    public static func segments(_ phases: String, from start: Date) -> [SleepSegment] {
        var out: [SleepSegment] = []
        for (i, ch) in phases.enumerated() {
            let stage: SleepStage
            switch ch {
            case "1": stage = .deep
            case "2": stage = .light
            case "3": stage = .rem
            case "4": stage = .awake
            default: continue
            }
            let a = start.addingTimeInterval(Double(i) * 300), b = a.addingTimeInterval(300)
            if let last = out.last, last.stage == stage, last.end == a {
                out[out.count - 1] = SleepSegment(stage: stage, start: last.start, end: b)
            } else {
                out.append(SleepSegment(stage: stage, start: a, end: b))
            }
        }
        return out
    }
}

// MARK: - All nights

/// Every night, Apple Health and Oura together. Where the Oura account has a night, its numbers
/// win (so a night is never counted twice); Apple Health fills in the rest, and the lowest heart
/// rate when Oura doesn't have one.
public struct SleepNights: Sendable {
    public let byNight: [Day: SleepNight]
    /// Night keys, oldest first.
    public let days: [Day]

    public init(health: [SleepNight], oura: [OuraNight] = []) {
        var all = Dictionary(health.map { ($0.night, $0) }, uniquingKeysWith: { a, b in a.asleep >= b.asleep ? a : b })
        for o in oura {
            let h = all[o.night]
            if let bedtime = o.bedtime, let wake = o.wake, let asleep = o.asleep {
                var n = SleepNight(
                    night: o.night, bedtime: bedtime, wake: wake, asleep: asleep,
                    awake: o.awake ?? max(0, wake.timeIntervalSince(bedtime) / 60 - asleep),
                    deep: o.deep, light: o.light, rem: o.rem, latency: o.latency,
                    lowestHeartRate: o.lowestHeartRate ?? h?.lowestHeartRate, hrv: o.hrv,
                    score: o.score, restfulness: o.restfulness,
                    segments: o.segments.isEmpty ? (h?.segments ?? []) : o.segments,
                    source: "Oura", fromOura: true)
                if !n.segments.isEmpty, let first = n.segments.first(where: { $0.stage.isAsleep }),
                   let last = n.segments.last(where: { $0.stage.isAsleep }) {
                    n.wakeups = SleepNight.awakeBetween(n.segments, from: first.start, to: last.end).times
                }
                all[o.night] = n
            } else if var n = h {
                n.score = o.score ?? n.score
                n.restfulness = o.restfulness ?? n.restfulness
                n.hrv = o.hrv ?? n.hrv
                n.fromOura = n.score != nil || n.restfulness != nil
                all[o.night] = n
            }
        }
        byNight = all
        days = all.keys.sorted()
    }

    public subscript(night: Day) -> SleepNight? { byNight[night] }
    public var isEmpty: Bool { byNight.isEmpty }
    public var first: Day? { days.first }
    /// True when any night has a number from the Oura account.
    public var hasOura: Bool { byNight.values.contains { $0.fromOura } }

    /// The most recent finished night: last night, or the latest before it.
    public func latest(today: Day) -> Day? { days.last { $0 < today } }

    /// Nights with data before `night`, and after it but before `today`.
    public func previous(_ night: Day) -> Day? { days.last { $0 < night } }
    public func next(_ night: Day, today: Day) -> Day? { days.first { $0 > night && $0 < today } }

    public func value(_ metric: SleepMetric, on night: Day) -> Double? { byNight[night].flatMap(metric.value) }

    /// Values for the nights from `from` through `through` that have one.
    public func values(_ metric: SleepMetric, from: Day, through: Day) -> [Double] {
        var out: [Double] = []
        var d = from
        while d <= through {
            if let v = value(metric, on: d) { out.append(v) }
            d = d.adding(days: 1)
        }
        return out
    }
}

// MARK: - Plans

/// What a sleep plan can follow.
public enum SleepMetric: String, Codable, CaseIterable, Sendable {
    case score, restfulness, deep, awake, lowestHeartRate

    public var name: String {
        switch self {
        case .score: return "Sleep score"
        case .restfulness: return "Restfulness"
        case .deep: return "Deep sleep"
        case .awake: return "Time awake"
        case .lowestHeartRate: return "Lowest heart rate"
        }
    }

    /// For the narrow metric chips.
    public var shortName: String {
        switch self {
        case .score: return "Score"
        case .lowestHeartRate: return "Lowest HR"
        default: return name
        }
    }

    /// Score and restfulness only come from the Oura account.
    public var needsOura: Bool { self == .score || self == .restfulness }

    /// More is better for score, restfulness and deep sleep; less for time awake and heart rate.
    public var higherIsBetter: Bool { self == .score || self == .restfulness || self == .deep }

    /// How far one tap of − or + moves the plan.
    public var step: Double {
        switch self {
        case .score, .restfulness, .lowestHeartRate: return 1
        case .deep, .awake: return 5
        }
    }

    public func value(_ night: SleepNight) -> Double? {
        switch self {
        case .score: return night.score.map(Double.init)
        case .restfulness: return night.restfulness.map(Double.init)
        case .deep: return night.deep
        case .awake: return night.awake
        case .lowestHeartRate: return night.lowestHeartRate
        }
    }

    /// "82", "1h 18m", "36 min", "53".
    public func format(_ value: Double) -> String {
        switch self {
        case .deep, .awake: return SleepFormat.duration(value)
        default: return Format.whole(value)
        }
    }

    /// "80 or more", "1h 15m or more", "45 min or less", "54 bpm or less".
    public func targetText(_ target: Double) -> String {
        let amount = self == .lowestHeartRate ? "\(Format.whole(target)) bpm" : format(target)
        return "\(amount) or \(higherIsBetter ? "more" : "less")"
    }

    /// "Average sleep score", "awake on average": the label beside a year's average.
    public var averageLabel: String {
        switch self {
        case .score: return "average sleep score"
        case .restfulness: return "average restfulness"
        case .deep: return "deep sleep on average"
        case .awake: return "awake on average"
        case .lowestHeartRate: return "bpm, average lowest"
        }
    }

    public func meets(_ value: Double, _ target: Double) -> Bool {
        higherIsBetter ? value >= target - 1e-9 : value <= target + 1e-9
    }

    /// Where a plan starts with nothing to go on.
    var defaultTarget: Double {
        switch self {
        case .score: return 80
        case .restfulness: return 75
        case .deep: return 75
        case .awake: return 45
        case .lowestHeartRate: return 55
        }
    }

    /// Suggestions round to friendly numbers: scores to 5, deep sleep to 15 minutes.
    var suggestStep: Double {
        switch self {
        case .score, .restfulness, .awake: return 5
        case .deep: return 15
        case .lowestHeartRate: return 1
        }
    }
}

public struct SleepPlan: Codable, Hashable, Sendable {
    public var metric: SleepMetric
    public var target: Double
    public var isOn: Bool

    public init(metric: SleepMetric, target: Double, isOn: Bool) {
        self.metric = metric
        self.target = target
        self.isOn = isOn
    }

    public var title: String { "\(metric.name): \(metric.targetText(target))" }

    public mutating func stepTarget(up: Bool) {
        let s = metric.step
        let snapped = up ? (target / s + 1e-9).rounded(.down) * s + s : (target / s - 1e-9).rounded(.up) * s - s
        target = max(s, snapped)
    }

    public func meets(_ night: SleepNight) -> Bool? { metric.value(night).map { metric.meets($0, target) } }
}

/// The sleep plans someone follows, and what keeping one means.
public struct SleepPlans: Codable, Hashable, Sendable {
    public enum Rule: String, Codable, CaseIterable, Sendable {
        /// 5 of the last 7 nights meet it: one bad night doesn't undo a good week.
        case fiveOfSeven
        /// Night by night.
        case everyNight
        /// The last 7 nights average out to it.
        case average

        public var name: String {
            switch self {
            case .fiveOfSeven: return "5 nights a week"
            case .everyNight: return "Every night"
            case .average: return "On average"
            }
        }

        public var explanation: String {
            switch self {
            case .fiveOfSeven: return "Kept when 5 of the last 7 nights meet it. One bad night doesn’t undo a good week."
            case .everyNight: return "Kept night by night: each night meets it or it doesn’t."
            case .average: return "Kept when the last 7 nights average out to it."
            }
        }
    }

    public var rule: Rule
    /// One per metric, in `SleepMetric` order.
    public var plans: [SleepPlan]

    public init(rule: Rule, plans: [SleepPlan]) {
        self.rule = rule
        self.plans = SleepMetric.allCases.map { m in plans.first { $0.metric == m } ?? SleepPlan(metric: m, target: m.defaultTarget, isOn: false) }
    }

    public var active: [SleepPlan] { plans.filter(\.isOn) }
    public var isEmpty: Bool { active.isEmpty }

    public subscript(metric: SleepMetric) -> SleepPlan {
        get { plans.first { $0.metric == metric } ?? SleepPlan(metric: metric, target: metric.defaultTarget, isOn: false) }
        set {
            if let i = plans.firstIndex(where: { $0.metric == metric }) { plans[i] = newValue } else { plans.append(newValue) }
        }
    }

    /// First plans from the last 30 nights: a target they'd have met on about 6 nights in 10, so it's
    /// within reach but asks a little. Score and restfulness start on only with Oura numbers to follow;
    /// lowest heart rate starts off.
    public static func suggested(nights: SleepNights, today: Day) -> SleepPlans {
        let plans = SleepMetric.allCases.map { m -> SleepPlan in
            let target = suggestedTarget(m, nights: nights, today: today)
            let has = !nights.values(m, from: today.adding(days: -30), through: today.adding(days: -1)).isEmpty
            let on = m == .awake || (m != .lowestHeartRate && has)
            return SleepPlan(metric: m, target: target, isOn: on)
        }
        return SleepPlans(rule: .fiveOfSeven, plans: plans)
    }

    public static func suggestedTarget(_ m: SleepMetric, nights: SleepNights, today: Day) -> Double {
        let v = nights.values(m, from: today.adding(days: -30), through: today.adding(days: -1)).sorted()
        guard !v.isEmpty else { return m.defaultTarget }
        let q = m.higherIsBetter ? 0.4 : 0.6
        let raw = v[Int((q * Double(v.count - 1)).rounded())]
        let s = m.suggestStep
        return max(m.step, (raw / s).rounded() * s)
    }

    /// How a plan did over the 30 nights before `today`: the average, and the nights it would have been met.
    public static func lookBack(_ plan: SleepPlan, nights: SleepNights, today: Day) -> (average: Double?, met: Int, counted: Int) {
        let v = nights.values(plan.metric, from: today.adding(days: -30), through: today.adding(days: -1))
        let met = v.filter { plan.metric.meets($0, plan.target) }.count
        return (v.isEmpty ? nil : v.reduce(0, +) / Double(v.count), met, v.count)
    }

    public func status(_ plan: SleepPlan, nights: SleepNights, through last: Day) -> SleepPlanStatus {
        let week = (0..<7).map { last.adding(days: $0 - 6) }
        let values = week.map { nights.value(plan.metric, on: $0) }
        let met = values.compactMap { $0 }.filter { plan.metric.meets($0, plan.target) }.count
        let present = values.compactMap { $0 }
        let average = present.isEmpty ? nil : present.reduce(0, +) / Double(present.count)
        let kept: Bool?
        switch rule {
        case .everyNight: kept = values.last!.map { plan.metric.meets($0, plan.target) }
        case .fiveOfSeven: kept = present.isEmpty ? nil : met >= 5
        case .average: kept = average.map { plan.metric.meets($0, plan.target) }
        }
        return SleepPlanStatus(plan: plan, rule: rule,
                               week: values.map { v in v.map { plan.metric.meets($0, plan.target) } },
                               last: values.last!, average: average, met: met, counted: present.count, kept: kept)
    }
}

/// How one plan is going over the last 7 nights.
public struct SleepPlanStatus: Equatable, Sendable {
    public let plan: SleepPlan
    public let rule: SleepPlans.Rule
    /// Oldest first; nil for a night with no number.
    public let week: [Bool?]
    /// Last night's number.
    public let last: Double?
    public let average: Double?
    public let met: Int
    public let counted: Int
    /// Nil when there's nothing to go on yet.
    public let kept: Bool?

    /// "5 of 7", "Met", "avg 1h 12m".
    public var summary: String {
        switch rule {
        case .fiveOfSeven: return "\(met) of 7"
        case .everyNight: return kept == nil ? "—" : (kept! ? "Met" : "Missed")
        case .average: return average.map { "avg \(plan.metric.format($0))" } ?? "—"
        }
    }
}

public enum SleepFormat {
    /// "7h 05m" from an hour up, "45 min" below.
    public static func duration(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        if m < 60 { return "\(m) min" }
        return "\(m / 60)h \(String(format: "%02d", m % 60))m"
    }

    /// "Tuesday night".
    public static func nightName(_ night: Day) -> String {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return "\(names[night.weekday - 1]) night"
    }
}
