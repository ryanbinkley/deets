import Foundation
import HealthKit
import DeetsCore

/// Activity from Apple Health, where the Apple Watch writes it: strength workouts and the effort
/// you rate after each, daily steps, each day's highest heart rate, and every time it went over
/// the plan's heart rate.
///
/// Only read: Apple Health stays the record. The days are kept on this iPhone (see `SleepCache`)
/// so Activity opens straight away, and nothing from it goes to iCloud.
@MainActor
final class ActivityHealth: ObservableObject {
    static let shared = ActivityHealth()

    enum Access: Equatable { case unavailable, notAsked, asked }

    @Published private(set) var access: Access = .notAsked
    @Published private(set) var days: [ActivityDay] = []
    @Published private(set) var loaded = false
    @Published private(set) var checked = false

    private let store = HKHealthStore()
    private let steps = HKQuantityType(.stepCount)
    private let heartRate = HKQuantityType(.heartRate)

    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [HKObjectType.workoutType(), steps, heartRate]
        if #available(iOS 18.0, *) {
            types.insert(HKQuantityType(.workoutEffortScore))
            types.insert(HKQuantityType(.estimatedWorkoutEffortScore))
        }
        return types
    }

    private var readThrough: Day?
    private var fullReadAt: Date?
    /// The heart rate the times over were counted against; a new one means counting again.
    private var countedOver: Int?
    /// What's kept on the phone from before rowing sprints were read is read again from the start.
    private var cacheVersion = HealthActivityCache.currentVersion
    private var lastLoad: Date?
    private var running: Task<Void, Never>?
    private var restoring: Task<Void, Never>?
    private static let freshFor: TimeInterval = 10 * 60

    /// True for a partner's copy (from a share): it holds their numbers and never touches Apple Health.
    let isPartnerCopy: Bool

    init(partner days: [ActivityDay]) {
        isPartnerCopy = true
        access = .asked
        self.days = days
        loaded = true
        checked = true
    }

    private init() {
        isPartnerCopy = false
        if AppClock.isDemo {
            access = .asked
            days = DemoData.activity(today: AppClock.today)
            loaded = true
            checked = true
        } else if !HKHealthStore.isHealthDataAvailable() {
            access = .unavailable
            checked = true
        }
    }

    /// Shows what's kept on the phone at once, then reads Health again unless it did so in the
    /// last few minutes. `force` reads regardless (after a pull to refresh, say).
    func refresh(force: Bool = false) async {
        guard !AppClock.isDemo, !isPartnerCopy, access != .unavailable else { return }
        let over = ActivityPlansStore.current.heartRate
        await restore()
        let status = try? await store.statusForAuthorizationRequest(toShare: [], read: readTypes)
        access = status == .shouldRequest ? .notAsked : .asked
        checked = true
        guard access == .asked else { return }
        let recount = countedOver != nil && countedOver != over
        if !force && !recount, let lastLoad, Date().timeIntervalSince(lastLoad) < Self.freshFor { return }
        await load(over: over, full: recount)
    }

    /// Shows Apple's permission sheet, then reads what it may.
    func connect() async {
        guard !AppClock.isDemo, access != .unavailable else { return }
        let over = ActivityPlansStore.current.heartRate
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
        } catch {
            return
        }
        access = .asked
        await load(over: over, full: false)
    }

    private func restore() async {
        if restoring == nil { restoring = Task { await self.readCache() } }
        await restoring?.value
    }

    private func readCache() async {
        let cache = await Task.detached(priority: .userInitiated) {
            SleepCache.load(HealthActivityCache.self, from: SleepCache.activity, in: SleepCache.activityFolder)
        }.value
        guard let cache, days.isEmpty else { return }
        days = cache.days
        readThrough = cache.readThrough
        fullReadAt = cache.fullReadAt
        countedOver = cache.heartRate
        cacheVersion = cache.version ?? 1
        loaded = true
        access = .asked
        checked = true
    }

    private func load(over: Int, full: Bool) async {
        if let running {
            await running.value
            return
        }
        let task = Task { await self.read(over: over, forceFull: full) }
        running = task
        await task.value
        running = nil
        lastLoad = Date()
    }

    /// Everything from five Januaries ago the first time, once a week, and when the plan's heart
    /// rate changes; otherwise from two weeks before the last read, since the Watch can sync late.
    private func read(over: Int, forceFull: Bool) async {
        let today = AppClock.today
        let full = forceFull || readThrough == nil || countedOver != over || cacheVersion != HealthActivityCache.currentVersion
            || Date().timeIntervalSince(fullReadAt ?? .distantPast) > 7 * 86_400
        let since = full ? Day(year: today.year - 5, month: 1, day: 1) : (readThrough ?? today).adding(days: -14)
        let from = Calendar.current.startOfDay(for: since.date)
        let store = self.store
        async let workouts = Self.strength(store: store, from: from)
        async let efforts = Self.efforts(store: store, from: from)
        async let daily = Self.daily(store: store, from: from)
        async let readings = Self.readingsOver(store: store, from: from, bpm: Double(over))
        async let rows = Self.rowingSprints(store: store, from: from)
        let (w, e, d, r, s) = await (workouts, efforts, daily, readings, rows)
        let built = await Task.detached(priority: .userInitiated) {
            ActivityDay.build(steps: d.steps, maxHeartRate: d.maxHeartRate, times: HeartRateTimes.count(r),
                              sprints: HeartRateTimes.sprints(s, readings: r),
                              sessions: StrengthSession.withEfforts(w, e))
        }.value
        // Nothing read can mean no access as well as no data: keep what's on the phone then.
        if built.isEmpty && !days.isEmpty {
            loaded = true
            return
        }
        days = full ? built : days.filter { $0.day < since } + built.filter { $0.day >= since }
        loaded = true
        readThrough = today
        countedOver = over
        if full {
            fullReadAt = Date()
            cacheVersion = HealthActivityCache.currentVersion
        }
        let cache = HealthActivityCache(days: days, readThrough: today, fullReadAt: fullReadAt ?? Date(), heartRate: over,
                                        version: cacheVersion)
        Task.detached(priority: .utility) {
            SleepCache.save(cache, as: SleepCache.activity, in: SleepCache.activityFolder)
        }
    }

    /// Traditional and functional strength workouts.
    nonisolated private static func strength(store: HKHealthStore, from: Date) async -> [StrengthSession] {
        let kinds: [HKWorkoutActivityType] = [.traditionalStrengthTraining, .functionalStrengthTraining]
        let kind = NSCompoundPredicate(orPredicateWithSubpredicates: kinds.map { HKQuery.predicateForWorkouts(with: $0) })
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            kind, HKQuery.predicateForSamples(withStart: from, end: nil),
        ])
        let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
        guard let found = try? await query.result(for: store) else { return [] }
        return found.map { StrengthSession(start: $0.startDate, minutes: $0.duration / 60) }
    }

    /// Rowing workouts of two minutes or less (sprints on the rower, from the Oura ring or anything
    /// else that writes workouts), as their start and end.
    nonisolated private static func rowingSprints(store: HKHealthStore, from: Date) async -> [DateInterval] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForWorkouts(with: .rowing), HKQuery.predicateForSamples(withStart: from, end: nil),
        ])
        let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
        guard let found = try? await query.result(for: store) else { return [] }
        return found.filter { $0.duration > 0 && $0.duration <= HeartRateTimes.sprintLength }
            .map { DateInterval(start: $0.startDate, duration: $0.duration) }
    }

    /// The effort scores you rated after workouts, and the Watch's estimates (iOS 18 and later).
    nonisolated private static func efforts(store: HKHealthStore, from: Date) async -> [EffortReading] {
        guard #available(iOS 18.0, *) else { return [] }
        let unit = HKUnit.appleEffortScore()
        var out: [EffortReading] = []
        for (identifier, rated) in [(HKQuantityTypeIdentifier.workoutEffortScore, true),
                                    (HKQuantityTypeIdentifier.estimatedWorkoutEffortScore, false)] {
            let query = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: HKQuantityType(identifier),
                                             predicate: HKQuery.predicateForSamples(withStart: from, end: nil))],
                sortDescriptors: [SortDescriptor(\.startDate)])
            guard let found = try? await query.result(for: store) else { continue }
            out += found.map {
                EffortReading(start: $0.startDate, end: $0.endDate, value: $0.quantity.doubleValue(for: unit), rated: rated)
            }
        }
        return out
    }

    /// Each day's steps (Health counts the iPhone's and the Watch's once) and highest heart rate,
    /// a year at a time.
    nonisolated private static func daily(store: HKHealthStore, from: Date) async
        -> (steps: [Day: Double], maxHeartRate: [Day: Double]) {
        let calendar = Calendar.current
        let end = Date()
        var years: [(start: Date, end: Date)] = []
        var start = calendar.startOfDay(for: from)
        while start < end {
            let next = min(end, calendar.date(byAdding: .year, value: 1, to: start) ?? end)
            years.append((start, next))
            start = next
        }
        let steps = HKQuantityType(.stepCount)
        let heartRate = HKQuantityType(.heartRate)
        let bpm = HKUnit.count().unitDivided(by: .minute())
        @Sendable func days(_ type: HKQuantityType, _ option: HKStatisticsOptions, _ start: Date, _ end: Date,
                            value: @escaping @Sendable (HKStatistics) -> Double?) async -> [Day: Double] {
            let query = HKStatisticsCollectionQueryDescriptor(
                predicate: .quantitySample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
                options: option,
                anchorDate: start,
                intervalComponents: DateComponents(day: 1))
            guard let collection = try? await query.result(for: store) else { return [:] }
            var out: [Day: Double] = [:]
            for stats in collection.statistics() {
                if let v = value(stats), v > 0 { out[Day(stats.startDate)] = v }
            }
            return out
        }
        return await withTaskGroup(of: (Bool, [Day: Double]).self,
                                   returning: (steps: [Day: Double], maxHeartRate: [Day: Double]).self) { group in
            for y in years {
                group.addTask {
                    let found = await days(steps, .cumulativeSum, y.start, y.end, value: { (s: HKStatistics) -> Double? in
                        s.sumQuantity()?.doubleValue(for: HKUnit.count())
                    })
                    return (true, found)
                }
                group.addTask {
                    let found = await days(heartRate, .discreteMax, y.start, y.end, value: { (s: HKStatistics) -> Double? in
                        s.maximumQuantity()?.doubleValue(for: bpm)
                    })
                    return (false, found)
                }
            }
            var stepsOut: [Day: Double] = [:]
            var heartOut: [Day: Double] = [:]
            for await (isSteps, found) in group {
                if isSteps {
                    stepsOut.merge(found) { a, _ in a }
                } else {
                    heartOut.merge(found) { a, _ in a }
                }
            }
            return (stepsOut, heartOut)
        }
    }

    /// When each heart rate reading over `bpm` was taken. Only the readings over it are asked
    /// for, a month at a time, so years of them stay quick.
    nonisolated private static func readingsOver(store: HKHealthStore, from: Date, bpm: Double) async -> [Date] {
        let calendar = Calendar.current
        let end = Date()
        var months: [(start: Date, end: Date)] = []
        var start = calendar.startOfDay(for: from)
        while start < end {
            let next = min(end, calendar.date(byAdding: .month, value: 1, to: start) ?? end)
            months.append((start, next))
            start = next
        }
        let heartRate = HKQuantityType(.heartRate)
        let over = HKQuery.predicateForQuantitySamples(with: .greaterThan,
                                                       quantity: HKQuantity(unit: HKUnit.count().unitDivided(by: .minute()),
                                                                            doubleValue: bpm))
        @Sendable func month(_ start: Date, _ end: Date) async -> [Date] {
            let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
                HKQuery.predicateForSamples(withStart: start, end: end), over,
            ])
            let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: heartRate, predicate: predicate)],
                                                sortDescriptors: [SortDescriptor(\.startDate)])
            return ((try? await query.result(for: store)) ?? []).map(\.startDate)
        }
        return await withTaskGroup(of: [Date].self, returning: [Date].self) { group in
            var waiting = months[...]
            for _ in 0..<12 {
                guard let m = waiting.popFirst() else { break }
                group.addTask { await month(m.start, m.end) }
            }
            var out: [Date] = []
            for await found in group {
                out += found
                if let m = waiting.popFirst() { group.addTask { await month(m.start, m.end) } }
            }
            return out
        }
    }
}

/// What's kept from Apple Health for Activity: the days, the last day read, when everything was
/// last read from the start, and the heart rate the times over were counted against.
struct HealthActivityCache: Codable, Sendable {
    var days: [ActivityDay]
    var readThrough: Day
    var fullReadAt: Date
    var heartRate: Int
    /// 2 once rowing sprints are read; nil (1) before.
    var version: Int?

    static let currentVersion = 2
}

/// Activity's plans, saved on this iPhone (they're settings, not health data).
enum ActivityPlansStore {
    static let key = "activityPlans"

    static func decode(_ text: String) -> ActivityPlans? {
        guard !text.isEmpty, let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(ActivityPlans.self, from: data)
    }

    static func encode(_ plans: ActivityPlans) -> String {
        guard let data = try? JSONEncoder().encode(plans) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// The saved plans, or the starting ones.
    static var current: ActivityPlans { decode(UserDefaults.standard.string(forKey: key) ?? "") ?? ActivityPlans() }
}
