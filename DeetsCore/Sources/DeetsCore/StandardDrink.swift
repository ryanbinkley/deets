import Foundation

public enum DrinkKind: String, Codable, CaseIterable, Sendable {
    case beer, wine, cocktail, shot

    public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// Starting strength for a new drink of this kind, in % ABV.
    public var defaultABV: Double {
        switch self {
        case .beer: return 5
        case .wine: return 13
        case .cocktail, .shot: return 40
        }
    }

    /// Size buttons offered when logging, in the order shown.
    public var sizes: [SizePreset] {
        switch self {
        case .beer:
            return [.init("12 oz", 355), .init("16 oz", 473), .init("20 oz", 591), .init("32 oz crowler", 946)]
        case .wine:
            return [.init("3 oz", 89), .init("6 oz", 177), .init("9 oz", 266), .init("½ bottle", 375), .init("Bottle", 750)]
        case .cocktail:
            return [.init("1.5 oz spirit", 44), .init("2 oz", 59), .init("3 oz", 89)]
        case .shot:
            return [.init("1 oz", 30), .init("1.5 oz", 44), .init("2 oz", 59)]
        }
    }

    public var defaultSizeIndex: Int {
        switch self {
        case .wine, .shot: return 1
        case .beer, .cocktail: return 0
        }
    }
}

public struct SizePreset: Hashable, Sendable {
    public let label: String
    public let ml: Double
    public init(_ label: String, _ ml: Double) {
        self.label = label
        self.ml = ml
    }
}

/// WHO standard drink: 10 g of pure alcohol.
public enum StandardDrink {
    public static let gramsPerStandardDrink = 10.0
    /// Density of ethanol, g/ml.
    public static let ethanolDensity = 0.789

    /// Grams of pure alcohol. `abv` is a percentage (13 means 13%).
    public static func grams(volumeML: Double, abv: Double, count: Int = 1) -> Double {
        volumeML * (abv / 100) * ethanolDensity * Double(count)
    }

    public static func count(volumeML: Double, abv: Double, count: Int = 1) -> Double {
        grams(volumeML: volumeML, abv: abv, count: count) / gramsPerStandardDrink
    }
}

/// WHO low-risk reference: about 2 standard drinks a day with at least 2 dry days a week,
/// i.e. 10 a week.
public enum WHO {
    public static let weeklyLowRisk = 10.0

    public static func annualLowRisk(_ year: Int) -> Double {
        weeklyLowRisk * Double(Day.daysInYear(year)) / 7
    }
}

public enum VolumeUnit: String, CaseIterable, Sendable {
    case oz, ml
}

public enum Volume {
    public static let mlPerOunce = 29.5735

    public static func ml(fromOunces oz: Double) -> Double { oz * mlPerOunce }
    public static func ounces(fromML ml: Double) -> Double { ml / mlPerOunce }

    /// "6 oz" (rounded to the nearest half ounce) or "177 ml".
    public static func label(ml: Double, unit: VolumeUnit) -> String {
        switch unit {
        case .ml:
            return "\(Int(ml.rounded())) ml"
        case .oz:
            let oz = (ounces(fromML: ml) * 2).rounded() / 2
            return oz == oz.rounded() ? "\(Int(oz)) oz" : String(format: "%.1f oz", oz)
        }
    }
}
