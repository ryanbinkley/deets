import Foundation

/// A calendar day with no time or time zone attached, e.g. 2026-11-24.
///
/// Drinks belong to a day, not an instant, so logging "yesterday" or travelling across time zones
/// never moves a drink to a different day. Arithmetic runs on a fixed UTC Gregorian calendar,
/// which keeps it free of daylight-saving surprises.
public struct Day: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses "2026-11-24" (anything after the first 10 characters is ignored).
    public init?(key: String) {
        let parts = key.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    /// The day `date` falls on in `calendar` (the device's calendar and time zone by default).
    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    public var key: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public var description: String { key }

    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    var utcDate: Date { Day.utc.date(from: DateComponents(year: year, month: month, day: day))! }

    public func adding(days n: Int) -> Day {
        Day(Day.utc.date(byAdding: .day, value: n, to: utcDate)!, calendar: Day.utc)
    }

    /// Whole days from `self` to `other` (positive when `other` is later).
    public func days(to other: Day) -> Int {
        Day.utc.dateComponents([.day], from: utcDate, to: other.utcDate).day ?? 0
    }

    /// 1 for January 1.
    public var dayOfYear: Int { Day.utc.ordinality(of: .day, in: .year, for: utcDate) ?? 1 }

    public static func daysInYear(_ year: Int) -> Int {
        Day(year: year, month: 1, day: 1).days(to: Day(year: year + 1, month: 1, day: 1))
    }

    /// 1 = Sunday … 7 = Saturday.
    public var weekday: Int { Day.utc.component(.weekday, from: utcDate) }

    /// The Monday that starts this day's week.
    public var weekStart: Day { adding(days: -((weekday + 5) % 7)) }

    public static func < (a: Day, b: Day) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}
