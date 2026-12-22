import Foundation
import HealthKit
import DeetsCore

/// Sleep from Apple Health: the stages any ring, watch or app writes there (Oura included), and
/// heart rate to find each night's lowest.
///
/// Only read: Apple Health stays the record. The nights worked out from it are kept on this iPhone
/// (see `SleepCache`) so Sleep opens straight away, and nothing from it goes to iCloud.
@MainActor
final class SleepHealth: ObservableObject {
    static let shared = SleepHealth()

    enum Access: Equatable { case unavailable, notAsked, asked }

    @Published private(set) var access: Access = .notAsked
    @Published private(set) var nights: [SleepNight] = []
    @Published private(set) var loaded = false
    @Published private(set) var checked = false
    /// Why heart rate couldn't be read, in Apple Health's words; shown only in TestFlight builds.
    @Published private(set) var heartRateProblem: String?

    private let store = HKHealthStore()
    private let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!
    private let heartRate = HKQuantityType(.heartRate)
    private let bpm = HKUnit.count().unitDivided(by: .minute())

    /// True for a partner's copy (from a share): it holds their numbers and never touches Apple Health.
    let isPartnerCopy: Bool

    /// A partner's nights, already merged with their Oura numbers.
    init(partner nights: [SleepNight]) {
        isPartnerCopy = true
        access = .asked
        self.nights = nights
        loaded = true
        checked = true
    }

    private init() {
        isPartnerCopy = false
        if AppClock.isDemo {
            access = .asked
            nights = DemoData.sleepNights(today: AppClock.today)
            loaded = true
            checked = true
        } else if !HKHealthStore.isHealthDataAvailable() {
            access = .unavailable
            checked = true
        }
    }

    private var readTypes: Set<HKObjectType> { [sleepType, heartRate] }

    /// When the last load finished, and the load under way, if any: opening Sleep, coming back to the
    /// app and the launch preload all ask, and a fresh load or the one already running answers them.
    private var lastLoad: Date?
    private var running: Task<Void, Never>?
    /// From the copy on this iPhone: the last day read, and when everything was last read from the
    /// start. With them, a load reads only the last couple of weeks.
    private var readThrough: Day?
    private var fullReadAt: Date?
    private var restoring: Task<Void, Never>?
    /// A load from the last few minutes is fresh enough: nothing in the past changes that fast.
    private static let freshFor: TimeInterval = 10 * 60

    func refresh(force: Bool = false) async {
        guard !AppClock.isDemo, !isPartnerCopy, access != .unavailable else { return }
        await restore()
        let status = try? await store.statusForAuthorizationRequest(toShare: [], read: readTypes)
        access = status == .shouldRequest ? .notAsked : .asked
        checked = true
        guard access == .asked else { return }
        if !force, let lastLoad, Date().timeIntervalSince(lastLoad) < Self.freshFor { return }
        await load()
    }

    func connect() async {
        guard !AppClock.isDemo, access != .unavailable else { return }
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
        } catch {
            return
        }
        access = .asked
        await load()
    }

    /// Five calendar years back, so All Time shows years of progress.
    private var loadFrom: Date {
        let c = Calendar.current
        return c.date(from: DateComponents(year: AppClock.today.year - 5, month: 1, day: 1)) ?? Date.distantPast
    }

    /// The nights kept on this iPhone from last time, shown at once while new ones are read.
    private func restore() async {
        if restoring == nil { restoring = Task { await self.readCache() } }
        await restoring?.value
    }

    private func readCache() async {
        let cache = await Task.detached(priority: .userInitiated) {
            SleepCache.load(HealthSleepCache.self, from: SleepCache.health)
        }.value
        guard let cache, nights.isEmpty else { return }
        nights = cache.nights
        readThrough = cache.readThrough
        fullReadAt = cache.fullReadAt
        loaded = true
        access = .asked
        checked = true
    }

    private func load() async {
        if let running {
            await running.value
            return
        }
        let task = Task { await self.read() }
        running = task
        await task.value
        running = nil
        lastLoad = Date()
    }

    private func read() async {
        let today = AppClock.today
        // Everything from five Januaries ago the first time and once a week (in case older nights
        // changed); otherwise from two weeks before the last read, since late syncs land there.
        let full = readThrough == nil || Date().timeIntervalSince(fullReadAt ?? .distantPast) > 7 * 86_400
        let since = full ? Day(year: today.year - 5, month: 1, day: 1) : (readThrough ?? today).adding(days: -14)
        let from = full ? loadFrom : since.adding(days: -1).date   // noon the day before: whole nights
        let kept = nights
        let store = self.store
        // The nights' stages and the heart rate at the same time, each off the main thread.
        async let stages = Self.sleepSamples(store: store, from: from)
        async let hourly = Self.hourlyLows(store: store, from: from)
        let (samples, (lows, problem)) = await (stages, hourly)
        heartRateProblem = problem
        var built = await Task.detached(priority: .userInitiated) {
            var nights = SleepNight.nights(from: samples)
            for i in nights.indices {
                nights[i].lowestHeartRate = lows.lowest(from: nights[i].bedtime, to: nights[i].wake)
            }
            return nights
        }.value
        // Recent nights (the plans' last 45) still without a lowest get it read directly, in case
        // the hourly summaries came back empty. All at once, not one after another.
        let recent = Date().addingTimeInterval(-45 * 86_400)
        let missing = built.indices.filter { built[$0].wake > recent && built[$0].lowestHeartRate == nil }
        if !missing.isEmpty {
            let spans = missing.map { (index: $0, from: built[$0].bedtime, to: built[$0].wake) }
            let found = await withTaskGroup(of: (Int, Double?).self, returning: [Int: Double].self) { group in
                for span in spans {
                    group.addTask {
                        let low = await Self.lowest(store: store, from: span.from, to: span.to)
                        return (span.index, low)
                    }
                }
                var out: [Int: Double] = [:]
                for await (index, low) in group { if let low { out[index] = low } }
                return out
            }
            for (index, low) in found { built[index].lowestHeartRate = low }
        }
        if !full {
            built = kept.filter { $0.night < since } + built.filter { $0.night >= since }
        }
        nights = built
        loaded = true
        readThrough = today
        if full { fullReadAt = Date() }
        let cache = HealthSleepCache(nights: built, readThrough: today, fullReadAt: fullReadAt ?? Date())
        Task.detached(priority: .utility) {
            var trimmed = cache
            for i in trimmed.nights.indices { trimmed.nights[i].segments = [] }
            SleepCache.save(trimmed, as: SleepCache.health)
        }
    }

    /// Every sleep sample since `from`, as stages.
    nonisolated private static func sleepSamples(store: HKHealthStore, from: Date) async -> [SleepSample] {
        let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!
        let query = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: sleepType, predicate: HKQuery.predicateForSamples(withStart: from, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        return ((try? await query.result(for: store)) ?? []).compactMap { s in
            guard let stage = stage(s.value) else { return nil }
            return SleepSample(start: s.startDate, end: s.endDate, stage: stage, source: s.sourceRevision.source.name)
        }
    }

    /// The lowest single reading between two times, or nil.
    nonisolated private static func lowest(store: HKHealthStore, from: Date, to: Date) async -> Double? {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: from, end: to))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let samples = try? await query.result(for: store) else { return nil }
        return samples.map { $0.quantity.doubleValue(for: bpm) }.min()
    }

    nonisolated private static func stage(_ value: Int) -> SleepStage? {
        switch HKCategoryValueSleepAnalysis(rawValue: value) {
        case .inBed: return .inBed
        case .asleepUnspecified: return .asleep
        case .awake: return .awake
        case .asleepCore: return .light
        case .asleepDeep: return .deep
        case .asleepREM: return .rem
        default: return nil
        }
    }

    /// The lowest heart rate in each hour, rather than every reading of the year. Asked a month at a
    /// time (one request for years of readings can fail, and one failed month shouldn't hide the
    /// others), a dozen months at once.
    nonisolated private static func hourlyLows(store: HKHealthStore, from: Date) async -> (HeartRateLows, String?) {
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
        let bpm = HKUnit.count().unitDivided(by: .minute())
        @Sendable func month(_ start: Date, _ end: Date) async -> ([(start: Date, bpm: Double)], String?) {
            let query = HKStatisticsCollectionQueryDescriptor(
                predicate: .quantitySample(type: heartRate, predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
                options: .discreteMin,
                anchorDate: start,
                intervalComponents: DateComponents(hour: 1))
            do {
                let collection = try await query.result(for: store)
                return (collection.statistics().compactMap { stats in
                    stats.minimumQuantity().map { (start: stats.startDate, bpm: $0.doubleValue(for: bpm)) }
                }, nil)
            } catch {
                if (error as? HKError)?.code == .errorNoData { return ([], nil) }
                return ([], "Hourly heart rate: \(error.localizedDescription)")
            }
        }
        return await withTaskGroup(of: ([(start: Date, bpm: Double)], String?).self,
                                  returning: (HeartRateLows, String?).self) { group in
            var waiting = months[...]
            for _ in 0..<12 {
                guard let m = waiting.popFirst() else { break }
                group.addTask { await month(m.start, m.end) }
            }
            var hours: [(start: Date, bpm: Double)] = []
            var problem: String?
            for await (found, trouble) in group {
                hours += found
                problem = problem ?? trouble
                if let m = waiting.popFirst() { group.addTask { await month(m.start, m.end) } }
            }
            return (HeartRateLows(hourly: hours), problem)
        }
    }

    /// The lowest reading of one night and when it was, for the dashed line on the night's chart.
    func lowestReading(from: Date, to: Date) async -> (at: Date, bpm: Double)? {
        if AppClock.isDemo {
            guard let n = nights.first(where: { $0.bedtime == from }), let low = n.lowestHeartRate else { return nil }
            return (from.addingTimeInterval(to.timeIntervalSince(from) * 0.46), low)
        }
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: heartRate, predicate: HKQuery.predicateForSamples(withStart: from, end: to))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        let samples: [HKQuantitySample]
        do {
            samples = try await query.result(for: store)
        } catch {
            heartRateProblem = heartRateProblem ?? "Night's heart rate: \(error.localizedDescription)"
            return nil
        }
        let low = samples.min { $0.quantity.doubleValue(for: bpm) < $1.quantity.doubleValue(for: bpm) }
        return low.map { ($0.startDate, $0.quantity.doubleValue(for: bpm)) }
    }
}

/// Sleep's two sources, loaded side by side. Each skips the work when it loaded in the last few
/// minutes, and joins a load that's already running. Started at launch too, so Sleep is ready by
/// the time it's opened.
@MainActor
enum SleepData {
    static func refresh() async {
        async let health: Void = SleepHealth.shared.refresh()
        async let oura: Void = OuraLink.shared.load()
        _ = await (health, oura)
    }
}
