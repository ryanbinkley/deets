import SwiftUI
import SwiftData

@main
struct DeetsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    let container: ModelContainer

    init() {
        let schema = Schema([Entry.self, YearPlan.self, UsualOverride.self])
        // `-demo` (used by the screenshot tests) runs on throwaway sample data.
        // Otherwise data lives on the device and syncs through the user's iCloud.
        let config = AppClock.isDemo
            ? ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            : ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)
        do {
            container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Could not open the Deets store: \(error)")
        }
        if AppClock.isDemo {
            DemoData.seed(container.mainContext)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }
}
