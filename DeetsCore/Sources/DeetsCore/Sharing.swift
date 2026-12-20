import Foundation

// Sharing with accountability partners. The owner's iPhone builds a snapshot of the sections a partner
// may see, the app compresses and encrypts it with that partner's own key (CryptoKit, in the app), and
// the sharing server only ever holds the sealed copy. The partner's Deets opens it and shows the same
// screens, read-only.

/// A part of Deets that can be shared, each with its own switch per partner.
public enum ShareSection: String, Codable, CaseIterable, Hashable, Sendable {
    case drinks, meditation, sleep, activity, weight

    public var title: String {
        switch self {
        case .drinks: return "Drinks"
        case .meditation: return "Meditate"
        case .sleep: return "Sleep"
        case .activity: return "Activity"
        case .weight: return "Weight"
        }
    }

    /// Shown under the switch on the invite screen.
    public var detail: String {
        switch self {
        case .drinks: return "Every drink, dry days and your drinking plan"
        case .meditation: return "Every session and your plan"
        case .sleep: return "Each night's numbers and your sleep plans"
        case .activity: return "Workouts, steps, heart rate and your plans"
        case .weight: return "Every weigh-in, body fat and your plan"
        }
    }
}

/// One logged drink, as the partner sees it.
public struct SharedDrink: Codable, Hashable, Sendable {
    public var day: String
    public var loggedAt: Date
    public var kind: String
    public var name: String
    public var volumeML: Double
    public var abv: Double
    public var count: Int
    public var note: String

    public init(day: String, loggedAt: Date, kind: String, name: String, volumeML: Double, abv: Double,
                count: Int, note: String) {
        self.day = day
        self.loggedAt = loggedAt
        self.kind = kind
        self.name = name
        self.volumeML = volumeML
        self.abv = abv
        self.count = count
        self.note = note
    }
}

/// A bedtime check-in answer to a rule ("water between drinks").
public struct SharedRuleCheck: Codable, Hashable, Sendable {
    public var day: String
    public var rule: String
    public var answer: Int
    public var updatedAt: Date

    public init(day: String, rule: String, answer: Int, updatedAt: Date) {
        self.day = day
        self.rule = rule
        self.answer = answer
        self.updatedAt = updatedAt
    }
}

/// A drinking plan as made at first launch or in Settings: its JSON, untouched.
public struct SharedPlanRecord: Codable, Hashable, Sendable {
    public var kind: String
    public var plan: Data
    public var createdAt: Date

    public init(kind: String, plan: Data, createdAt: Date) {
        self.kind = kind
        self.plan = plan
        self.createdAt = createdAt
    }
}

public struct SharedYearPlan: Codable, Hashable, Sendable {
    public var year: Int
    public var amount: Double

    public init(year: Int, amount: Double) {
        self.year = year
        self.amount = amount
    }
}

/// Everything a partner may see, as of `sentAt`. Plans travel as the same JSON the app keeps in its
/// settings, so the partner's Deets reads them exactly as the owner's does.
public struct ShareSnapshot: Codable, Hashable, Sendable {
    public static let currentVersion = 1

    public struct Drinks: Codable, Hashable, Sendable {
        public var entries: [SharedDrink]
        public var checks: [SharedRuleCheck]
        public var plans: [SharedPlanRecord]
        public var yearPlans: [SharedYearPlan]

        public init(entries: [SharedDrink], checks: [SharedRuleCheck], plans: [SharedPlanRecord],
                    yearPlans: [SharedYearPlan]) {
            self.entries = entries
            self.checks = checks
            self.plans = plans
            self.yearPlans = yearPlans
        }
    }

    public struct Meditation: Codable, Hashable, Sendable {
        public var sessions: [MeditationSession]
        public var plan: String

        public init(sessions: [MeditationSession], plan: String) {
            self.sessions = sessions
            self.plan = plan
        }
    }

    public struct Sleep: Codable, Hashable, Sendable {
        public var nights: [SleepNight]
        public var plans: String
        /// Scores come from Oura; without it the screens say so instead of showing empty charts.
        public var oura: Bool

        public init(nights: [SleepNight], plans: String, oura: Bool) {
            self.nights = nights
            self.plans = plans
            self.oura = oura
        }
    }

    public struct Activity: Codable, Hashable, Sendable {
        public var days: [ActivityDay]
        public var plans: String

        public init(days: [ActivityDay], plans: String) {
            self.days = days
            self.plans = plans
        }
    }

    public struct Weight: Codable, Hashable, Sendable {
        public var weighIns: [WeighIn]
        public var plan: String
        public var dotLow: Double
        public var dotHigh: Double
        /// "lb" or "kg": the owner's unit.
        public var unit: String

        public init(weighIns: [WeighIn], plan: String, dotLow: Double, dotHigh: Double, unit: String) {
            self.weighIns = weighIns
            self.plan = plan
            self.dotLow = dotLow
            self.dotHigh = dotHigh
            self.unit = unit
        }
    }

    public var version: Int
    /// The owner's first name, as they typed it ("Ryan").
    public var name: String
    public var sentAt: Date
    public var drinks: Drinks?
    public var meditation: Meditation?
    public var sleep: Sleep?
    public var activity: Activity?
    public var weight: Weight?

    public init(name: String, sentAt: Date, drinks: Drinks? = nil, meditation: Meditation? = nil,
                sleep: Sleep? = nil, activity: Activity? = nil, weight: Weight? = nil) {
        self.version = Self.currentVersion
        self.name = name
        self.sentAt = sentAt
        self.drinks = drinks
        self.meditation = meditation
        self.sleep = sleep
        self.activity = activity
        self.weight = weight
    }

    /// The sections in this snapshot, in tab order.
    public var sections: [ShareSection] {
        ShareSection.allCases.filter { (s: ShareSection) -> Bool in
            switch s {
            case .drinks: return drinks != nil
            case .meditation: return meditation != nil
            case .sleep: return sleep != nil
            case .activity: return activity != nil
            case .weight: return weight != nil
            }
        }
    }

    /// The same snapshot with only the sections one partner may see.
    public func only(_ allowed: Set<ShareSection>) -> ShareSnapshot {
        var s = self
        if !allowed.contains(.drinks) { s.drinks = nil }
        if !allowed.contains(.meditation) { s.meditation = nil }
        if !allowed.contains(.sleep) { s.sleep = nil }
        if !allowed.contains(.activity) { s.activity = nil }
        if !allowed.contains(.weight) { s.weight = nil }
        return s
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys]
        return try e.encode(self)
    }

    public static func decode(_ data: Data) throws -> ShareSnapshot {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        let s = try d.decode(ShareSnapshot.self, from: data)
        guard s.version <= currentVersion else { throw ShareError.newerVersion }
        return s
    }

    /// "Updated just now", "12 min ago", "3 h ago", "yesterday", "4 days ago".
    public static func ageText(_ sentAt: Date, now: Date) -> String {
        let s = max(0, now.timeIntervalSince(sentAt))
        if s < 120 { return "just now" }
        if s < 3600 { return "\(Int(s / 60)) min ago" }
        if s < 86_400 { return "\(Int(s / 3600)) h ago" }
        let days = Int(s / 86_400)
        return days == 1 ? "yesterday" : "\(days) days ago"
    }
}

public enum ShareError: Error, Equatable {
    /// Made by a newer Deets than this one: update to see it.
    case newerVersion
    case badLink
}

/// What an invite carries: the share's ID on the server and the key that opens it. The key rides after
/// the "#", which browsers never send to a server, so the sharing server never sees it.
public struct ShareInvite: Hashable, Sendable {
    public var id: String
    public var key: Data
    /// The owner's name, so the partner's Deets can say whose stats these are before the first download.
    public var name: String

    public init(id: String, key: Data, name: String) {
        self.id = id
        self.key = key
        self.name = name
    }

    /// The link to send: "https://host/j/ID#k=KEY&n=Ryan". It opens a page that hands it to Deets.
    public func webURL(host: String) -> URL {
        URL(string: "https://\(host)/j/\(id)#\(fragment)")!
    }

    /// The same invite for Deets itself: "deets://join/ID#k=KEY&n=Ryan".
    public var appURL: URL { URL(string: "deets://join/\(id)#\(fragment)")! }

    private var fragment: String {
        let n = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return "k=\(Self.base64URL(key))&n=\(n)"
    }

    /// Reads either form of the link.
    public static func parse(_ url: URL) -> ShareInvite? {
        let parts = url.absoluteString.split(separator: "#", maxSplits: 1).map(String.init)
        guard parts.count == 2, let base = URL(string: parts[0]) else { return nil }
        let path = base.pathComponents.filter { (p: String) -> Bool in p != "/" }
        let id: String
        if base.scheme == "deets", base.host == "join", path.count == 1 {
            id = path[0]
        } else if base.scheme == "https", path.count == 2, path[0] == "j" {
            id = path[1]
        } else {
            return nil
        }
        guard id.count >= 16, id.count <= 64,
              id.allSatisfy({ (c: Character) -> Bool in c.isASCII && (c.isLetter || c.isNumber || c == "-" || c == "_") })
        else { return nil }
        var fields: [String: String] = [:]
        for pair in parts[1].split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2 { fields[kv[0]] = kv[1] }
        }
        guard let k = fields["k"], let key = base64URLDecode(k), key.count == 32 else { return nil }
        let name = (fields["n"] ?? "").removingPercentEncoding ?? ""
        return ShareInvite(id: id, key: key, name: String(name.prefix(40)))
    }

    public static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func base64URLDecode(_ text: String) -> Data? {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        return Data(base64Encoded: s)
    }
}
