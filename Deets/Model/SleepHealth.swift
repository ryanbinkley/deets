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
        nights = await Task.detached(priority: .userInitiated) {
            var nights = SleepNight.nights(from: samples)
            for i in nights.indices {
                nights[i].lowestHeartRate = lows.lowest(from: nights[i].bedtime, to: nights[i].wake)
            }
            return nights
        }.value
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

    /// The lowest heart rate in each hour, in one query rather than every reading of the year.
    private func hourlyLows(from: Date) async -> HeartRateLows {
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: heartRate, predicate: HKQuery.predicateForSamples(withStart: from, end: nil)),
            options: .discreteMin,
            anchorDate: Calendar.current.startOfDay(for: from),
            intervalComponents: DateComponents(hour: 1))
        guard let collection = try? await query.result(for: store) else { return HeartRateLows(hourly: []) }
        let hours: [(start: Date, bpm: Double)] = collection.statistics().compactMap { stats in
            stats.minimumQuantity().map { (stats.startDate, $0.doubleValue(for: bpm)) }
        }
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
        guard let samples = try? await query.result(for: store) else { return nil }
        let low = samples.min { $0.quantity.doubleValue(for: bpm) < $1.quantity.doubleValue(for: bpm) }
        return low.map { ($0.startDate, $0.quantity.doubleValue(for: bpm)) }
    }
}
