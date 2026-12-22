import Foundation
import HealthKit
import BackgroundTasks
import UIKit

/// Keeps partners up to date without Deets being opened. Apple Health wakes Deets when something
/// new is saved (sleep from Oura, a workout, a weigh-in, steps at most hourly), and a background
/// refresh every few hours catches the rest. Either way Deets only sends once the iPhone has been
/// unlocked, because Apple Health can't be read while it's locked.
@MainActor
enum ShareBackground {
    /// Also in Info.plist's BGTaskSchedulerPermittedIdentifiers.
    static let refreshID = "deets.share.refresh"
    private static let store = HKHealthStore()
    private static var watching = false

    /// What's worth an update when it changes, and how often Apple lets each wake Deets.
    private static var watched: [(HKSampleType, HKUpdateFrequency)] {
        [(HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!, .immediate),
         (HKObjectType.workoutType(), .immediate),
         (HKQuantityType(.bodyMass), .immediate),
         (HKQuantityType(.bodyFatPercentage), .immediate),
         (HKObjectType.categoryType(forIdentifier: .mindfulSession)!, .immediate),
         (HKQuantityType(.stepCount), .hourly)]
    }

    /// At launch, before it finishes (Apple's rule for background tasks).
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshID, using: nil) { (task: BGTask) in
            Task { @MainActor in handle(task) }
        }
    }

    /// Starts the Apple Health watch (each launch, as Apple asks) and books the next refresh, when
    /// there's someone to send to or follow.
    static func start() {
        guard !AppClock.isDemo, HKHealthStore.isHealthDataAvailable() else { return }
        if Sharing.shared.hasPartners { watchHealth() }
        if Sharing.shared.hasPartners || Following.shared.isFollowing { schedule() }
    }

    private static func watchHealth() {
        guard !watching else { return }
        watching = true
        for (type, frequency) in watched {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { (_: HKObserverQuery, done: @escaping HKObserverQueryCompletionHandler, error: Error?) in
                guard error == nil else { done(); return }
                Task { @MainActor in
                    await Sharing.shared.sendIfDue()
                    done()
                }
            }
            store.execute(query)
            store.enableBackgroundDelivery(for: type, frequency: frequency) { (_: Bool, _: Error?) in }
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 2 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGTask) {
        schedule()
        let work = Task { @MainActor in
            await Sharing.shared.sendIfDue()
            await Following.shared.refreshAll()
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel() }
    }
}
