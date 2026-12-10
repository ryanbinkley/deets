import Foundation
import HealthKit
import DeetsCore

/// Sleep from Apple Health: the stages any ring, watch or app writes there (Oura included), and
/// heart rate to find each night's lowest.
///
/// Like Meditation, only read and kept in memory while the app runs: Apple Health stays the record,
/// and nothing from it goes to iCloud.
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

    private init() {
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

    func refresh() async {
        guard !AppClock.isDemo, access != .unavailable else { return }
        let status = try? await store.statusForAuthorizationRequest(toShare: [], read: readTypes)
        access = status == .shouldRequest ? .notAsked : .asked
        checked = true
        if access == .asked { await load() }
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

    /// Three calendar years back is plenty for the year view and keeps the first load quick.
    private var loadFrom: Date {
        let c = Calendar.current
        return c.date(from: DateComponents(year: AppClock.today.year - 2, month: 1, day: 1)) ?? Date.distantPast
    }

    private func load() async {
        let from = loadFrom
        let sleepQuery = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: sleepType, predicate: HKQuery.predicateForSamples(withStart: from, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        let samples: [SleepSample] = ((try? await sleepQuery.result(for: store)) ?? []).compactMap { s in
            guard let stage = Self.stage(s.value) else { return nil }
            return SleepSample(start: s.startDate, end: s.endDate, stage: stage, source: s.sourceRevision.source.name)
        }
        let lows = await hourlyLows(from: from)
        var built = await Task.detached(priority: .userInitiated) {
            var nights = SleepNight.nights(from: samples)
            for i in nights.indices {
                nights[i].lowestHeartRate = lows.lowest(from: nights[i].bedtime, to: nights[i].wake)
            }
            return nights
        }.value
        // Recent nights (last night and the plans) still without a lowest get it read directly, in
        // case the hourly summaries came back empty.
        let recent = Date().addingTimeInterval(-45 * 86_400)
        for i in built.indices.reversed() where built[i].wake > recent && built[i].lowestHeartRate == nil {
            if let low = await lowestReading(from: built[i].bedtime, to: built[i].wake) {
                built[i].lowestHeartRate = low.bpm
            }
        }
        nights = built
        loaded = true
    }

    private static func stage(_ value: Int) -> SleepStage? {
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
    /// time: one request for three years of readings can fail, and one failed month shouldn't hide
    /// the others.
    private func hourlyLows(from: Date) async -> HeartRateLows {
        let calendar = Calendar.current
        let end = Date()
        var start = calendar.startOfDay(for: from)
        var hours: [(start: Date, bpm: Double)] = []
        var problem: String?
        while start < end {
            let next = min(end, calendar.date(byAdding: .month, value: 1, to: start) ?? end)
            let query = HKStatisticsCollectionQueryDescriptor(
                predicate: .quantitySample(type: heartRate, predicate: HKQuery.predicateForSamples(withStart: start, end: next)),
                options: .discreteMin,
                anchorDate: start,
                intervalComponents: DateComponents(hour: 1))
            do {
                let collection = try await query.result(for: store)
                for stats in collection.statistics() {
                    if let low = stats.minimumQuantity() { hours.append((start: stats.startDate, bpm: low.doubleValue(for: bpm))) }
                }
            } catch {
                if (error as? HKError)?.code != .errorNoData { problem = problem ?? "Hourly heart rate: \(error.localizedDescription)" }
            }
            start = next
        }
        heartRateProblem = problem
        return HeartRateLows(hourly: hours)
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
