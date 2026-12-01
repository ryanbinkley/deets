import Foundation

/// Dot sizes relative to a person's own range, so a 1-to-3 drinker and a 5-to-10 drinker see the
/// same contrast. The smallest drinking day gets the smallest dot and the ~95th-percentile day the
/// largest (bigger days are capped). Area, not width, grows with the amount.
public struct DotScale: Sendable {
    public let low: Double
    public let high: Double
    public let minRadius: Double
    public let maxRadius: Double

    public init(values: [Double], minRadius: Double = 2.6, maxRadius: Double = 9) {
        let v = values.filter { $0 > 0 }.sorted()
        low = v.first ?? 1
        high = v.isEmpty ? 1 : v[Int(0.95 * Double(v.count - 1))]
        self.minRadius = minRadius
        self.maxRadius = maxRadius
    }

    public func radius(_ value: Double) -> Double {
        guard value > 0 else { return 0 }
        let t = high > low ? min(1, max(0, (value - low) / (high - low))) : 1
        return (minRadius * minRadius + t * (maxRadius * maxRadius - minRadius * minRadius)).squareRoot()
    }
}
