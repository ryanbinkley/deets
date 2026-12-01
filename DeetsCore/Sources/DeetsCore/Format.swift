import Foundation

/// How amounts are shown, and the "over plan" test that goes with it.
public enum Format {
    /// "169.6" below 1,000; "1,095" from 1,000 up.
    public static func amount(_ value: Double) -> String {
        if value >= 1000 { return grouped(Int(value.rounded())) }
        return String(format: "%.1f", value)
    }

    /// Rounded to a whole number: "178", "1,183".
    public static func whole(_ value: Double) -> String { grouped(Int(value.rounded())) }

    /// The value exactly as `amount(_:)` displays it.
    public static func shown(_ value: Double) -> Double {
        value >= 1000 ? value.rounded() : (value * 10).rounded() / 10
    }

    /// Over plan means over **as displayed**: "19.2 of 19.2" is a tie, and a tie is not over.
    public static func isOver(_ amount: Double, plan: Double) -> Bool {
        shown(amount) > shown(plan)
    }

    /// "13%" or "5.8%".
    public static func abv(_ value: Double) -> String {
        let r = (value * 10).rounded() / 10
        return r == r.rounded() ? "\(Int(r))%" : String(format: "%.1f%%", r)
    }

    /// "250" or "250.5", for editing fields.
    public static func plain(_ value: Double) -> String {
        value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value)
    }

    static func grouped(_ n: Int) -> String {
        var digits = String(abs(n))
        var out = ""
        while digits.count > 3 {
            out = "," + String(digits.suffix(3)) + out
            digits = String(digits.dropLast(3))
        }
        return (n < 0 ? "-" : "") + digits + out
    }
}
