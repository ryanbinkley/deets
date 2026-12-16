import Foundation
import DeetsCore

/// Sleep, weight and activity kept on this iPhone between launches, so their sections open straight away and
/// only what's new is fetched. The files are locked while the iPhone is locked, left out of iCloud
/// backups (and so never leave the phone), and the Oura copy is deleted when Oura is disconnected.
enum SleepCache {
    static let health = "health-sleep.json"
    static let oura = "oura-sleep.json"
    /// Weigh-ins from Apple Health, in their own folder.
    static let weight = "health-weight.json"
    static let weightFolder = "Weight"
    /// Activity days from Apple Health, in their own folder.
    static let activity = "health-activity.json"
    static let activityFolder = "Activity"

    private static func folder(_ name: String) -> URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true) else { return nil }
        var url = base.appendingPathComponent(name, isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
        return url
    }

    static func save<T: Encodable>(_ value: T, as name: String, in folderName: String = "Sleep") {
        guard let dir = folder(folderName), let data = try? JSONEncoder().encode(value) else { return }
        var url = dir.appendingPathComponent(name)
        guard (try? data.write(to: url, options: [.atomic, .completeFileProtection])) != nil else { return }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    static func load<T: Decodable>(_ type: T.Type, from name: String, in folderName: String = "Sleep") -> T? {
        guard let dir = folder(folderName), let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func delete(_ name: String, in folderName: String = "Sleep") {
        guard let dir = folder(folderName) else { return }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
    }
}

/// What's kept from Apple Health: the nights (without their stage-by-stage timeline, which nothing
/// shows any more), the last day read, and when everything was last read from the start.
struct HealthSleepCache: Codable, Sendable {
    var nights: [SleepNight]
    var readThrough: Day
    var fullReadAt: Date
}

/// What's kept from the Oura account: what it sent, and whether the older years are all there.
struct OuraSleepCache: Codable, Sendable {
    var sleep: [OuraSleep]
    var daily: [OuraDailySleep]
    var hasHistory: Bool
}

/// What's kept from Apple Health for Weight: each day's weigh-in, and the unit Health shows.
struct HealthWeightCache: Codable, Sendable {
    var weighIns: [WeighIn]
    var unit: WeightUnit
}
