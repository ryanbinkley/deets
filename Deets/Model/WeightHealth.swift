import Foundation
import HealthKit
import DeetsCore

/// Weight and body fat from Apple Health, where Withings Health Mate (and any scale or app) writes
/// them. A day's weigh-in is its first weight, with the body fat taken with it.
///
/// Only read: Apple Health stays the record. The weigh-ins are kept on this iPhone (see
/// `SleepCache`) so Weight opens straight away, and nothing from it goes to iCloud.
@MainActor
final class WeightHealth: ObservableObject {
    static let shared = WeightHealth()

    enum Access: Equatable { case unavailable, notAsked, asked }

    @Published private(set) var access: Access = .notAsked
    @Published private(set) var weighIns: [WeighIn] = []
    /// Pounds or kilograms, as Apple Health shows weight.
    @Published private(set) var unit: WeightUnit = WeightHealth.localUnit
    @Published private(set) var loaded = false
    @Published private(set) var checked = false

    private let store = HKHealthStore()
    private let mass = HKQuantityType(.bodyMass)
    private let fat = HKQuantityType(.bodyFatPercentage)
    private var readTypes: Set<HKObjectType> { [mass, fat] }

    private var lastLoad: Date?
    private var running: Task<Void, Never>?
    private var restoring: Task<Void, Never>?
    private static let freshFor: TimeInterval = 10 * 60

    private static var localUnit: WeightUnit { Locale.current.measurementSystem == .us ? .lb : .kg }

    /// True for a partner's copy (from a share): it holds their numbers and never touches Apple Health.
    let isPartnerCopy: Bool

    init(partner weighIns: [WeighIn], unit: WeightUnit) {
        isPartnerCopy = true
        access = .asked
        self.weighIns = weighIns
        self.unit = unit
        loaded = true
        checked = true
    }

    private init() {
        isPartnerCopy = false
        if AppClock.isDemo {
            access = .asked
            weighIns = DemoData.weighIns(today: AppClock.today)
            unit = .lb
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
        await restore()
        let status = try? await store.statusForAuthorizationRequest(toShare: [], read: readTypes)
        access = status == .shouldRequest ? .notAsked : .asked
        checked = true
        guard access == .asked else { return }
        if !force, let lastLoad, Date().timeIntervalSince(lastLoad) < Self.freshFor { return }
        await load()
    }

    /// Shows Apple's permission sheet, then reads what it may.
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

    private func restore() async {
        if restoring == nil { restoring = Task { await self.readCache() } }
        await restoring?.value
    }

    private func readCache() async {
        let cache = await Task.detached(priority: .userInitiated) {
            SleepCache.load(HealthWeightCache.self, from: SleepCache.weight, in: SleepCache.weightFolder)
        }.value
        guard let cache, weighIns.isEmpty else { return }
        weighIns = cache.weighIns
        unit = cache.unit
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

    /// Every weight and body fat reading (a few a day at most, so this is quick), turned into a
    /// weigh-in a day.
    private func read() async {
        async let weights = Self.samples(store, mass, unit: .gramUnit(with: .kilo), scale: 1)
        async let fats = Self.samples(store, fat, unit: .percent(), scale: 100)
        let (w, f) = await (weights, fats)
        // Nothing read can mean no access as well as no data: keep what's on the phone then.
        if w.isEmpty && !weighIns.isEmpty {
            loaded = true
            return
        }
        let list = await Task.detached(priority: .userInitiated) {
            WeightLog(weights: w, bodyFat: f).weighIns
        }.value
        weighIns = list
        if let preferred = try? await store.preferredUnits(for: [mass])[mass] {
            unit = preferred == .gramUnit(with: .kilo) || preferred == .gram() ? .kg : .lb
        }
        loaded = true
        let cache = HealthWeightCache(weighIns: list, unit: unit)
        Task.detached(priority: .utility) {
            SleepCache.save(cache, as: SleepCache.weight, in: SleepCache.weightFolder)
        }
    }

    private nonisolated static func samples(_ store: HKHealthStore, _ type: HKQuantityType, unit: HKUnit,
                                            scale: Double) async -> [WeightSample] {
        let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type)],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        guard let found = try? await query.result(for: store) else { return [] }
        return found.map { WeightSample(date: $0.startDate, value: $0.quantity.doubleValue(for: unit) * scale) }
    }
}
