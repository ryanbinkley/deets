import SwiftUI
import UIKit
import UserNotifications
import DeetsCore

/// Things that reach the app from outside it: Home Screen quick actions and reminder taps.
@MainActor
final class ActionCenter: ObservableObject {
    static let shared = ActionCenter()

    enum Action: Equatable {
        /// Log this drink for today right away (from a Home Screen quick action).
        case log(DrinkRecipe)
        /// Ask about these days (from a bedtime check-in): one day opens Log a drink,
        /// a week or month opens the day-by-day list.
        case checkIn(from: Day, through: Day)
    }

    @Published var pending: Action?
    private var lastQuickAction: (recipe: DrinkRecipe, at: Date)?

    func handle(_ item: UIApplicationShortcutItem) {
        guard let recipe = QuickActions.recipe(from: item) else { return }
        // One press, one drink: if the same quick action arrives twice in a row (at launch it can come
        // through more than one way), the second is ignored.
        let now = Date()
        if let last = lastQuickAction, last.recipe == recipe, now.timeIntervalSince(last.at) < 3 { return }
        lastQuickAction = (recipe, now)
        pending = .log(recipe)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: CheckIns.category, actions: [
                UNNotificationAction(identifier: CheckIns.logAction, title: "Log a drink", options: [.foreground]),
                UNNotificationAction(identifier: CheckIns.nothingAction, title: "Nothing to add", options: [])
            ], intentIdentifiers: [])
        ])
        // Partners kept up to date in the background (see ShareBackground). Apple requires the
        // background task to be registered before launch finishes, so this can't wait.
        MainActor.assumeIsolated {
            ShareBackground.register()
            ShareBackground.start()
        }
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        // A quick action that launches the app arrives here; later ones go to the scene delegate.
        if let item = options.shortcutItem {
            Task { @MainActor in ActionCenter.shared.handle(item) }
        }
        // So does an invite link that launches the app.
        for context in options.urlContexts {
            let url = context.url
            Task { @MainActor in Following.shared.open(url) }
        }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content
        let opens = response.actionIdentifier == UNNotificationDefaultActionIdentifier
            || response.actionIdentifier == CheckIns.logAction
        if content.categoryIdentifier == CheckIns.category, opens,
           let from = (content.userInfo["from"] as? String).flatMap({ Day(key: $0) }),
           let through = (content.userInfo["through"] as? String).flatMap({ Day(key: $0) }) {
            Task { @MainActor in ActionCenter.shared.pending = .checkIn(from: from, through: through) }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        for context in URLContexts {
            let url = context.url
            Task { @MainActor in Following.shared.open(url) }
        }
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        Task { @MainActor in ActionCenter.shared.handle(shortcutItem) }
        completionHandler(true)
    }
}

/// Press and hold the Deets icon: The Usual, one tap each.
enum QuickActions {
    static let type = "deets.log-usual"

    @MainActor
    static func update(_ usual: [DrinkRecipe], units: VolumeUnit) {
        UIApplication.shared.shortcutItems = usual.map { r in
            UIApplicationShortcutItem(
                type: type,
                localizedTitle: "Log \(r.name)",
                localizedSubtitle: "\(Volume.label(ml: r.volumeML, unit: units)) · \(Format.abv(r.abv)) · \(Format.amount(r.standardDrinks))",
                icon: UIApplicationShortcutIcon(systemImageName: "plus.circle"),
                userInfo: [
                    "kind": r.kind.rawValue as NSString,
                    "name": r.name as NSString,
                    "ml": NSNumber(value: r.volumeML),
                    "abv": NSNumber(value: r.abv)
                ])
        }
    }

    static func recipe(from item: UIApplicationShortcutItem) -> DrinkRecipe? {
        guard item.type == type, let info = item.userInfo,
              let kindRaw = info["kind"] as? String, let kind = DrinkKind(rawValue: kindRaw),
              let name = info["name"] as? String,
              let ml = (info["ml"] as? NSNumber)?.doubleValue,
              let abv = (info["abv"] as? NSNumber)?.doubleValue else { return nil }
        return DrinkRecipe(kind: kind, name: name, volumeML: ml, abv: abv)
    }
}

/// Bedtime check-ins: "Did you drink today / this week / this month?"
///
/// Scheduled ahead (see `CheckInPlan.upcoming`) and refreshed whenever the app opens or
/// something is logged, so the message can say what's already been logged.
enum CheckIns {
    static let category = "deets.checkin"
    static let logAction = "deets.checkin.log"
    static let nothingAction = "deets.checkin.nothing"

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static let prefix = "checkin-"

    /// Schedules the next check-ins. Each night has a fixed identifier, so re-adding it replaces the
    /// old one; only nights no longer wanted are removed. (Removing everything and adding again
    /// could lose the new ones: iOS removes in the background, sometimes after the adds.)
    static func schedule(_ frequency: CheckInFrequency, bedtimeMinutes: Int, totals: DayTotals, today: Day = AppClock.today) {
        var requests: [UNNotificationRequest] = []
        for checkIn in CheckInPlan.upcoming(frequency, today: today, totals: totals) {
            let night = checkIn.night
            let when = DateComponents(year: night.year, month: night.month, day: night.day,
                                      hour: bedtimeMinutes / 60, minute: bedtimeMinutes % 60)
            guard let fire = Calendar.current.date(from: when), fire > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = "JoshDeets"
            content.body = checkIn.message
            content.categoryIdentifier = category
            content.userInfo = ["from": checkIn.from.key, "through": checkIn.through.key]
            // A sound (and the buzz that comes with it), so the check-in is noticed: without one it
            // arrives silently and is easy to miss on a locked iPhone.
            content.sound = .default
            content.interruptionLevel = .active
            requests.append(UNNotificationRequest(identifier: prefix + night.key, content: content,
                                                  trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
        Task { await CheckInScheduler.shared.replace(with: requests) }
    }

    static func cancel() {
        Task { await CheckInScheduler.shared.replace(with: []) }
    }

    /// When the next check-in will come, or nil if none is scheduled.
    static func next() async -> Date? {
        await UNUserNotificationCenter.current().pendingNotificationRequests()
            .filter { $0.identifier.hasPrefix(prefix) }
            .compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() }
            .min()
    }

    /// Whether iPhone Settings lets Deets show notifications.
    static func allowed() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional || status == .ephemeral
    }
}

/// One reschedule at a time, so refreshes in quick succession (opening the app, logging) can't undo
/// each other.
actor CheckInScheduler {
    static let shared = CheckInScheduler()

    func replace(with requests: [UNNotificationRequest]) async {
        let center = UNUserNotificationCenter.current()
        let wanted = Set(requests.map(\.identifier))
        let stale = await center.pendingNotificationRequests()
            .map(\.identifier)
            .filter { $0.hasPrefix(CheckIns.prefix) && !wanted.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        for request in requests { try? await center.add(request) }
    }
}

/// Bedtime as minutes after midnight <-> a Date for pickers.
enum Bedtime {
    static let defaultMinutes = 22 * 60 + 30

    static func date(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    static func minutes(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 22) * 60 + (c.minute ?? 30)
    }
}
