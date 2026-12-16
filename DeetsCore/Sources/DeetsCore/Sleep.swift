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
public struct SleepNight: Hashable, Codable, Sendable {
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
    /// Oura's sleep efficiency, 1–100, when the night comes from the Oura account.
    public var ouraEfficiency: Int?
    public var segments: [SleepSegment]
    /// Who wrote it: "Oura" for the Oura account, else the Apple Health source.
    public var source: String
    /// True when the numbers come from the Oura account.
    public var fromOura: Bool

    public init(night: Day, bedtime: Date, wake: Date, asleep: Double, awake: Double, deep: Double? = nil,
                light: Double? = nil, rem: Double? = nil, latency: Double? = nil, wakeups: Int? = nil,
                lowestHeartRate: Double? = nil, hrv: Double? = nil, score: Int? = nil, restfulness: Int? = nil,
                ouraEfficiency: Int? = nil, segments: [SleepSegment] = [], source: String, fromOura: Bool = false) {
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
        self.ouraEfficiency = ouraEfficiency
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
    public var efficiency: Int?
    public var segments: [SleepSegment]

    public init(night: Day, bedtime: Date? = nil, wake: Date? = nil, asleep: Double? = nil, awake: Double? = nil,
                deep: Double? = nil, light: Double? = nil, rem: Double? = nil, latency: Double? = nil,
                lowestHeartRate: Double? = nil, hrv: Double? = nil, score: Int? = nil, restfulness: Int? = nil,
                efficiency: Int? = nil, segments: [SleepSegment] = []) {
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
        self.efficiency = efficiency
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
                lowestHeartRate: s.lowestHeartRate, hrv: s.averageHrv, efficiency: s.efficiency,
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
    /// Share of time in bed asleep, 1–100.
    public let efficiency: Int?
    public let sleepPhase5Min: String?

    enum CodingKeys: String, CodingKey {
        case day, type, latency, efficiency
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
    /// "2026-12-08T23:11:30.000+01:00" (fractional seconds or not; "Z" or an offset), to the whole
    /// second. Read by hand rather than with a date formatter: five years of nights is thousands of
    /// dates, and making formatters for them took seconds.
    public static func date(_ text: String) -> Date? {
        let u = Array(text.utf8)
        func number(_ at: Int, _ count: Int) -> Int? {
            guard at >= 0, at + count <= u.count else { return nil }
            var v = 0
            for i in at..<(at + count) {
                let d = Int(u[i]) - 48
                guard (0...9).contains(d) else { return nil }
                v = v * 10 + d
            }
            return v
        }
        guard u.count >= 20, u[4] == 45, u[7] == 45, u[10] == 84, u[13] == 58, u[16] == 58,
              let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
              let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2),
              (1...12).contains(month), (1...31).contains(day), hour < 24, minute < 60, second < 61
        else { return nil }
        var i = 19
        if u[i] == 46 {                                     // "." and the fraction, dropped
            i += 1
            while i < u.count, (48...57).contains(u[i]) { i += 1 }
        }
        guard i < u.count else { return nil }
        var offset = 0
        if u[i] == 90 {                                     // "Z"
            i += 1
        } else if u[i] == 43 || u[i] == 45 {                // "+01:00", "-0800"
            guard let h = number(i + 1, 2) else { return nil }
            var j = i + 3
            if j < u.count, u[j] == 58 { j += 1 }
            guard let m = number(j, 2) else { return nil }
            offset = (u[i] == 45 ? -1 : 1) * (h * 3600 + m * 60)
            i = j + 2
        } else {
            return nil
        }
        guard i == u.count else { return nil }
        // Days since 1970 for a calendar date (Howard Hinnant's days_from_civil).
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * ((month + 9) % 12) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        let days = era * 146_097 + dayOfEra - 719_468
        return Date(timeIntervalSince1970: Double(days * 86_400 + hour * 3600 + minute * 60 + second - offset))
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
                    score: o.score, restfulness: o.restfulness, ouraEfficiency: o.efficiency,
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
                n.ouraEfficiency = o.efficiency ?? n.ouraEfficiency
                n.lowestHeartRate = o.lowestHeartRate ?? n.lowestHeartRate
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

/// The four things a sleep plan follows. Each has a number for the week's average to reach.
public enum SleepMetric: String, Codable, CaseIterable, Sendable {
    /// In the order the charts and plans show them. Heart rate is last: its chart hangs from the top.
    case score, deepRem, efficiency, lowestHeartRate

    public var name: String {
        switch self {
        case .score: return "Sleep score"
        case .lowestHeartRate: return "Lowest heart rate"
        case .deepRem: return "Deep + REM"
        case .efficiency: return "Efficiency"
        }
    }

    /// The score only comes from the Oura account; the rest Apple Health has too.
    public var needsOura: Bool { self == .score }

    /// Lower is better only for heart rate.
    public var higherIsBetter: Bool { self != .lowestHeartRate }

    /// How far one tap of − or + moves the number.
    public var step: Double { self == .deepRem ? 5 : 1 }

    /// Where a plan's number can go.
    public var range: ClosedRange<Double> {
        switch self {
        case .score: return 40...99
        case .lowestHeartRate: return 30...90
        case .deepRem: return 30...360
        case .efficiency: return 50...99
        }
    }

    /// The narrowest a chart's scale gets, so a steady stretch doesn't look wild.
    public var minimumSpan: Double {
        switch self {
        case .score: return 20
        case .lowestHeartRate: return 10
        case .deepRem: return 90
        case .efficiency: return 15
        }
    }

    /// Where a plan starts with nothing to go on.
    public var defaultTarget: Double {
        switch self {
        case .score: return 75
        case .lowestHeartRate: return 55
        case .deepRem: return 150
        case .efficiency: return 85
        }
    }

    public func value(_ night: SleepNight) -> Double? {
        switch self {
        case .score: return night.score.map(Double.init)
        case .lowestHeartRate: return night.lowestHeartRate
        case .deepRem:
            guard night.deep != nil || night.rem != nil else { return nil }
            return (night.deep ?? 0) + (night.rem ?? 0)
        case .efficiency:
            if let e = night.ouraEfficiency { return Double(e) }
            return night.inBed > 0 ? night.efficiency * 100 : nil
        }
    }

    /// "82", "53 bpm", "2h 45m", "88%".
    public func format(_ value: Double) -> String {
        switch self {
        case .score: return Format.whole(value)
        case .lowestHeartRate: return "\(Format.whole(value)) bpm"
        case .deepRem: return SleepFormat.duration(value)
        case .efficiency: return "\(Format.whole(value))%"
        }
    }

    /// The plan line's label at the chart's edge: "75", "54", "2h45", "88%".
    public func lineLabel(_ target: Double) -> String {
        switch self {
        case .deepRem:
            let m = Int(target.rounded())
            return m < 60 ? "\(m)m" : "\(m / 60)h\(String(format: "%02d", m % 60))"
        case .lowestHeartRate: return Format.whole(target)
        default: return format(target)
        }
    }

    /// "75 or higher", "54 bpm or lower", "2h 45m or more", "88% or higher".
    public func targetText(_ target: Double) -> String {
        switch self {
        case .lowestHeartRate: return "\(format(target)) or lower"
        case .deepRem: return "\(format(target)) or more"
        default: return "\(format(target)) or higher"
        }
    }

    /// Judged on the number as shown (every metric shows as a whole score, bpm, % or minute), so an
    /// average that reads "4h 55m" never shows as missing a 4h 55m plan.
    public func meets(_ value: Double, _ target: Double) -> Bool {
        let shown = value.rounded()
        return higherIsBetter ? shown >= target - 1e-9 : shown <= target + 1e-9
    }
}

/// A number for each week's average to reach: "a weekly average of 75 or higher". A week (Monday
/// night to Sunday night) is on plan when the average of its nights reaches it.
public struct SleepPlan: Codable, Hashable, Sendable {
    public var metric: SleepMetric
    public var target: Double

    public init(metric: SleepMetric, target: Double) {
        self.metric = metric
        self.target = min(metric.range.upperBound, max(metric.range.lowerBound, target))
    }

    // Plans saved when they had a share of nights keep their number; the share is dropped.
    enum CodingKeys: String, CodingKey { case metric, target }

    /// "a weekly average of 54 bpm or lower".
    public var text: String { "a weekly average of \(metric.targetText(target))" }

    public func meets(_ value: Double) -> Bool { metric.meets(value, target) }
    public func meets(_ night: SleepNight) -> Bool? { metric.value(night).map { metric.meets($0, target) } }

    public mutating func stepTarget(up: Bool) {
        let s = metric.step
        let snapped = up ? (target / s + 1e-9).rounded(.down) * s + s : (target / s - 1e-9).rounded(.up) * s - s
        target = min(metric.range.upperBound, max(metric.range.lowerBound, snapped))
    }
}

/// All four sleep plans, in `SleepMetric` order.
public struct SleepPlans: Codable, Hashable, Sendable {
    public var plans: [SleepPlan]

    /// Suggestions and the Plans sheet's history look back this many finished weeks.
    public static let weeksBack = 12

    public init(plans: [SleepPlan]) {
        self.plans = SleepMetric.allCases.map { m in plans.first { $0.metric == m } ?? SleepPlan(metric: m, target: m.defaultTarget) }
    }

    public subscript(metric: SleepMetric) -> SleepPlan {
        get { plans.first { $0.metric == metric } ?? SleepPlan(metric: metric, target: metric.defaultTarget) }
        set {
            if let i = plans.firstIndex(where: { $0.metric == metric }) { plans[i] = newValue } else { plans.append(newValue) }
        }
    }

    /// Where plans start before anyone sets them: each number is what the weekly average reached in
    /// 9 of the last 12 weeks, so a plan starts where you are.
    public static func suggested(nights: SleepNights, today: Day) -> SleepPlans {
        SleepPlans(plans: SleepMetric.allCases.map { m in
            SleepPlan(metric: m, target: suggestedTarget(m, nights: nights, today: today) ?? m.defaultTarget)
        })
    }

    /// The weekly average reached in three of every four of the last 12 finished weeks: a low
    /// quartile when higher is better, a high one when lower is. Rounded to the plan's step, toward
    /// the easier side.
    public static func suggestedTarget(_ m: SleepMetric, nights: SleepNights, today: Day) -> Double? {
        let v = recentWeeks(today: today).compactMap { (w: Day) -> Double? in
            let n = nights.values(m, from: w, through: w.adding(days: 6))
            return n.isEmpty ? nil : n.reduce(0, +) / Double(n.count)
        }.sorted()
        guard !v.isEmpty else { return nil }
        let q = m.higherIsBetter ? 0.25 : 0.75
        let raw = v[min(v.count - 1, max(0, Int((q * Double(v.count - 1)).rounded(.down))))]
        let s = m.step
        let rounded = m.higherIsBetter ? (raw / s + 1e-9).rounded(.down) * s : (raw / s - 1e-9).rounded(.up) * s
        return min(m.range.upperBound, max(m.range.lowerBound, rounded))
    }

    /// The last 12 finished weeks that averaged on plan, and those with a night.
    public static func lastWeeks(_ plan: SleepPlan, nights: SleepNights, today: Day) -> SleepWeeks {
        nights.weeks(plan, mondays: recentWeeks(today: today))
    }

    /// Mondays of the last 12 finished weeks, oldest first.
    static func recentWeeks(today: Day) -> [Day] {
        let thisWeek = today.weekStart
        return (1...weeksBack).reversed().map { thisWeek.adding(days: -7 * $0) }
    }
}

/// How a plan did over a stretch of nights: the average, and how many nights reached the number.
public struct SleepStretch: Equatable, Sendable {
    public let plan: SleepPlan
    public let average: Double?
    public let met: Int
    public let counted: Int

    /// True when the stretch's average reaches the plan's number; nil without nights. For a week
    /// that's the plan; for one night, the night against the number.
    public var isOnPlan: Bool? { average.map { plan.meets($0) } }
}

/// How many weeks averaged on plan, of those with a night.
public struct SleepWeeks: Equatable, Sendable {
    public let met: Int
    public let counted: Int

    public init(met: Int, counted: Int) {
        self.met = met
        self.counted = counted
    }

    /// Rounded percent of weeks on plan; nil without weeks.
    public var percent: Int? { counted > 0 ? Int((Double(met) / Double(counted) * 100).rounded()) : nil }
}

extension SleepNights {
    public func stretch(_ plan: SleepPlan, from: Day, through: Day) -> SleepStretch {
        let v = values(plan.metric, from: from, through: through)
        return SleepStretch(plan: plan, average: v.isEmpty ? nil : v.reduce(0, +) / Double(v.count),
                            met: v.filter { plan.meets($0) }.count, counted: v.count)
    }

    /// The weeks starting on `mondays` that averaged on plan; weeks without a night aren't counted.
    public func weeks(_ plan: SleepPlan, mondays: [Day]) -> SleepWeeks {
        var met = 0, counted = 0
        for m in mondays {
            guard let on = stretch(plan, from: m, through: m.adding(days: 6)).isOnPlan else { continue }
            counted += 1
            if on { met += 1 }
        }
        return SleepWeeks(met: met, counted: counted)
    }
}

/// The weeks and months the charts show. A week runs Monday night to Sunday night and is over on
/// Monday; a month is over on the 1st of the next. Only finished ones are drawn, since these charts
/// are for the long run, not the week in progress.
public enum SleepPeriods {
    /// Monday of the first week slot of `year` (on or before Jan 1).
    public static func firstWeek(of year: Int) -> Day { Day(year: year, month: 1, day: 1).weekStart }

    /// How many week slots `year` spans, finished or not: 53 or 54.
    public static func weekSlots(in year: Int) -> Int {
        firstWeek(of: year).days(to: Day(year: year, month: 12, day: 31).weekStart) / 7 + 1
    }

    /// Mondays of the year's finished weeks, oldest first.
    public static func finishedWeeks(in year: Int, today: Day) -> [Day] {
        let first = firstWeek(of: year)
        return (0..<weekSlots(in: year)).map { first.adding(days: 7 * $0) }.filter { $0.adding(days: 6) < today }
    }

    /// The 1st of each finished month from `first`'s month on, oldest first.
    public static func finishedMonths(from first: Day, today: Day) -> [Day] {
        var out: [Day] = []
        var m = Day(year: first.year, month: first.month, day: 1)
        while nextMonth(m) <= today {
            out.append(m)
            m = nextMonth(m)
        }
        return out
    }

    /// Mondays from `from` through `through` whose week is over by `today`, oldest first: the
    /// finished weeks that start in a month, or lie inside a stretch of nights.
    public static func finishedWeeks(startingFrom from: Day, through: Day, today: Day) -> [Day] {
        var m = from.weekStart < from ? from.weekStart.adding(days: 7) : from.weekStart
        var out: [Day] = []
        while m <= through && m.adding(days: 6) < today {
            out.append(m)
            m = m.adding(days: 7)
        }
        return out
    }

    public static func nextMonth(_ d: Day) -> Day {
        d.month == 12 ? Day(year: d.year + 1, month: 1, day: 1) : Day(year: d.year, month: d.month + 1, day: 1)
    }

    /// The last night of the month that starts at `first`.
    public static func monthEnd(_ first: Day) -> Day { nextMonth(first).adding(days: -1) }
}

/// Dot size on the year of nights: a speck 13 or more below the plan's score, the middle size at
/// it, and touching its neighbours 13 or more above. 0–1, of the biggest dot.
public enum SleepScoreDots {
    public static func size(_ score: Double, plan: Double) -> Double {
        min(1, max(0, (score - (plan - 13)) / 26))
    }
}

/// The vertical scale of a plan's bar chart. It doesn't start at zero, so a change of a few beats
/// or minutes shows; it always takes in the plan's line.
public struct SleepBarScale: Equatable, Sendable {
    public let low: Double
    public let high: Double

    public init(metric: SleepMetric, values: [Double], plan: Double) {
        let all = values + [plan]
        var lo = all.min()!, hi = all.max()!
        if hi - lo < metric.minimumSpan {
            let mid = (lo + hi) / 2
            lo = mid - metric.minimumSpan / 2
            hi = mid + metric.minimumSpan / 2
        }
        let span = hi - lo
        low = lo - span * 0.18
        high = hi + span * 0.06
    }

    /// 0 at the bottom of the chart, 1 at the top.
    public func fraction(_ value: Double) -> Double { min(1, max(0, (value - low) / (high - low))) }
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
