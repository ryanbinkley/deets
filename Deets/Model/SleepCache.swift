import Foundation
import DeetsCore

/// Sleep kept on this iPhone between launches, so Sleep opens straight away and only new nights
/// are fetched. The files are locked while the iPhone is locked, left out of iCloud backups (and so
/// never leave the phone), and the Oura copy is deleted when Oura is disconnected.
enum SleepCache {
    static let health = "health-sleep.json"
    static let oura = "oura-sleep.json"

    private static var folder: URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                      appropriateFor: nil, create: true) else { return nil }
        var url = base.appendingPathComponent("Sleep", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
        }
        return url
    }

    static func save<T: Encodable>(_ value: T, as name: String) {
        guard let folder, let data = try? JSONEncoder().encode(value) else { return }
        var url = folder.appendingPathComponent(name)
        guard (try? data.write(to: url, options: [.atomic, .completeFileProtection])) != nil else { return }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func delete(_ name: String) {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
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
