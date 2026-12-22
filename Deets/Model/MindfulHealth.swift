import Foundation
import HealthKit
import DeetsCore

/// Meditation sessions from Apple Health (Mindful Minutes, which TM and other apps write).
///
/// Only read, never saved: the sessions live in memory while the app runs, and Health stays the
/// record. Apple doesn't let apps keep health data in iCloud, and it doesn't tell an app whether
/// reading was allowed, so "no sessions" can mean either none yet or access turned off.
@MainActor
final class MindfulHealth: ObservableObject {
    static let shared = MindfulHealth()

    enum Access: Equatable {
        /// Health isn't on this device (it is on every iPhone; this is for completeness).
        case unavailable
        /// We haven't asked yet: show Connect Apple Health.
        case notAsked
        /// Asked (allowed or not, Apple doesn't say).
        case asked
    }

    @Published private(set) var access: Access = .notAsked
    @Published private(set) var sessions: [MeditationSession] = []
    @Published private(set) var loaded = false
    /// True once we know whether we've asked, so Connect doesn't flash up first.
    @Published private(set) var checked = false

    private let store = HKHealthStore()
    private let mindful = HKObjectType.categoryType(forIdentifier: .mindfulSession)!

    /// True for a partner's copy (from a share): it holds their numbers and never touches Apple Health.
    let isPartnerCopy: Bool

    init(partner sessions: [MeditationSession]) {
        isPartnerCopy = true
        access = .asked
        self.sessions = sessions
        loaded = true
        checked = true
    }

    private init() {
        isPartnerCopy = false
        if AppClock.isDemo {
            access = .asked
            sessions = DemoData.meditation(today: AppClock.today)
            loaded = true
            checked = true
        } else if !HKHealthStore.isHealthDataAvailable() {
            access = .unavailable
            checked = true
        }
    }

    /// Works out whether we've asked before, and loads the sessions if so.
    func refresh() async {
        guard !AppClock.isDemo, !isPartnerCopy, access != .unavailable else { return }
        let status = try? await store.statusForAuthorizationRequest(toShare: [], read: [mindful])
        access = status == .shouldRequest ? .notAsked : .asked
        checked = true
        if access == .asked { await load() }
    }

    /// Shows Apple's permission sheet, then loads what it may.
    func connect() async {
        guard !AppClock.isDemo, access != .unavailable else { return }
        do {
            try await store.requestAuthorization(toShare: [], read: [mindful])
        } catch {
            // The sheet couldn't be shown (no entitlement in a simulator build, say). Stay as we were.
            return
        }
        access = .asked
        await load()
    }

    private func load() async {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: mindful)],
            sortDescriptors: [SortDescriptor(\.startDate)])
        if let samples = try? await descriptor.result(for: store) {
            sessions = samples.map {
                MeditationSession(start: $0.startDate, end: $0.endDate, source: $0.sourceRevision.source.name)
            }
        }
        loaded = true
    }
}
