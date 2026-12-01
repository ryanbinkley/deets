import Foundation

/// How often Deets asks, at bedtime, whether you drank.
public enum CheckInFrequency: String, CaseIterable, Sendable {
    case none, nightly, weekly, monthly

    public var title: String {
        switch self {
        case .none: return "None"
        case .nightly: return "Nightly"
        case .weekly: return "Weekly"
        case .monthly: return "Monthly"
        }
    }

    public var detail: String {
        switch self {
        case .none: return "No prompts"
        case .nightly: return "Every night at bedtime"
        case .weekly: return "Sunday nights, for the week"
        case .monthly: return "The last night of each month"
        }
    }
}

/// One bedtime prompt: the night it fires, the days it asks about, and what it says.
public struct CheckIn: Equatable, Sendable {
    public let night: Day
    public let from: Day
    public let through: Day
    public let message: String
}

public enum CheckInPlan {
    /// The days a check-in on `night` asks about: that day, its week (Monday–Sunday) or its month.
    public static func period(_ frequency: CheckInFrequency, night: Day) -> (from: Day, through: Day) {
        switch frequency {
        case .none, .nightly: return (night, night)
        case .weekly: return (night.weekStart, night)
        case .monthly: return (Day(year: night.year, month: night.month, day: 1), night)
        }
    }

    public static func isCheckInNight(_ frequency: CheckInFrequency, _ day: Day) -> Bool {
        switch frequency {
        case .none: return false
        case .nightly: return true
        case .weekly: return day.weekday == 1                       // Sunday
        case .monthly: return day.adding(days: 1).month != day.month // last day of the month
        }
    }

    /// "Did you drink today?", or "So far today: 2.8. Anything to add?" once something's logged.
    public static func message(_ frequency: CheckInFrequency, logged: Double) -> String {
        let amount = Format.amount(logged)
        switch frequency {
        case .none, .nightly:
            return logged > 0 ? "So far today: \(amount). Anything to add?" : "Did you drink today?"
        case .weekly:
            return logged > 0 ? "This week so far: \(amount). Anything missing?" : "Did you drink this week?"
        case .monthly:
            return logged > 0 ? "This month so far: \(amount). Anything missing?" : "Did you drink this month?"
        }
    }

    /// The next check-ins starting tonight: 14 nights, 8 weeks or 4 months ahead. The app
    /// reschedules whenever it opens or something is logged, so messages stay current.
    public static func upcoming(_ frequency: CheckInFrequency, today: Day, totals: DayTotals) -> [CheckIn] {
        let limit: Int
        switch frequency {
        case .none: return []
        case .nightly: limit = 14
        case .weekly: limit = 8
        case .monthly: limit = 4
        }
        var out: [CheckIn] = []
        var night = today
        while out.count < limit && today.days(to: night) < 400 {
            if isCheckInNight(frequency, night) {
                let p = period(frequency, night: night)
                let logged = totals.sum(from: p.from, through: p.through)
                out.append(CheckIn(night: night, from: p.from, through: p.through, message: message(frequency, logged: logged)))
            }
            night = night.adding(days: 1)
        }
        return out
    }
}
