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
        /// Open Log a drink set to yesterday (from the morning reminder).
        case logYesterday
    }

    @Published var pending: Action?

    func handle(_ item: UIApplicationShortcutItem) {
        if let recipe = QuickActions.recipe(from: item) { pending = .log(recipe) }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        // A quick action that launches the app arrives here; later ones go to the scene delegate.
        if let item = options.shortcutItem {
            Task { @MainActor in ActionCenter.shared.handle(item) }
        }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.notification.request.content.categoryIdentifier == Reminders.category {
            Task { @MainActor in ActionCenter.shared.pending = .logYesterday }
        }
        completionHandler()
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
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

/// The morning reminder: "Anything to log from yesterday?"
///
/// Scheduled a week or two ahead and refreshed whenever the app opens or something is logged.
/// A morning is skipped when the day before already has drinks logged (you clearly remembered).
enum Reminders {
    static let category = "deets.log-yesterday"
    static let daysAhead = 14

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func schedule(minutes: Int, loggedDays: Set<String>, today: Day = AppClock.today) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for offset in 0..<daysAhead {
            let day = today.adding(days: offset)
            if loggedDays.contains(day.adding(days: -1).key) { continue }
            let when = DateComponents(year: day.year, month: day.month, day: day.day, hour: minutes / 60, minute: minutes % 60)
            guard let fire = Calendar.current.date(from: when), fire > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Deets"
            content.body = "Anything to log from yesterday?"
            content.categoryIdentifier = category
            center.add(UNNotificationRequest(identifier: "reminder-\(day.key)", content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }

    static func cancel() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
}
