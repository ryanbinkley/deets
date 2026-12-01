import Foundation

public struct ImportedDrink: Sendable, Equatable {
    public let day: Day
    public let recipe: DrinkRecipe
    public let count: Int
    /// Stable per source row, so importing the same file twice adds nothing the second time.
    public let sourceKey: String

    public var standardDrinks: Double {
        StandardDrink.count(volumeML: recipe.volumeML, abv: recipe.abv, count: count)
    }
}

/// Reads a DrinkControl CSV export (semicolon-separated, one row per logged entry).
///
/// The drink belongs to `AccountedForDate` (the day it was counted for), not `RegisteredDate`
/// (when it was typed in, which is often after midnight). Price and calorie columns are ignored.
public enum DrinkControlImport {
    public enum Failure: Error, Equatable {
        case empty
        case missingColumns([String])
    }

    static let required = ["AccountedForDate", "Name", "DrinkSizeInMl", "AlcoholVolumePercentage", "NumberOfDrinks"]

    public static func parse(_ text: String) throws -> [ImportedDrink] {
        let rows = CSV.rows(text, delimiter: ";").filter { row in
            !(row.count == 1 && row[0].trimmingCharacters(in: .whitespaces).isEmpty)
        }
        guard let header = rows.first else { throw Failure.empty }
        var columns: [String: Int] = [:]
        for (i, name) in header.enumerated() {
            let key = name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\u{FEFF}", with: "")
            if columns[key] == nil { columns[key] = i }
        }
        let missing = required.filter { columns[$0] == nil }
        guard missing.isEmpty else { throw Failure.missingColumns(missing) }

        func field(_ row: [String], _ name: String) -> String {
            guard let i = columns[name], i < row.count else { return "" }
            return row[i].trimmingCharacters(in: .whitespaces)
        }

        var out: [ImportedDrink] = []
        for row in rows.dropFirst() {
            let dateText = field(row, "AccountedForDate")
            guard let day = Day(key: dateText),
                  let ml = Double(field(row, "DrinkSizeInMl")),
                  let fraction = Double(field(row, "AlcoholVolumePercentage")),
                  let count = Int(field(row, "NumberOfDrinks")),
                  ml > 0, count > 0 else { continue }
            let raw = field(row, "Name").lowercased()
            let kind: DrinkKind
            switch raw {
            case "beer": kind = .beer
            case "wine": kind = .wine
            case "cocktail": kind = .cocktail
            default: kind = .shot
            }
            let name = raw.isEmpty ? kind.title : raw.prefix(1).uppercased() + raw.dropFirst()
            // DrinkControl stores strength as a fraction (0.120 = 12%).
            let abv = ((fraction <= 1 ? fraction * 100 : fraction) * 100).rounded() / 100
            let key = ["drinkcontrol", dateText, field(row, "RegisteredDate"), raw,
                       field(row, "DrinkSizeInMl"), field(row, "AlcoholVolumePercentage"), String(count)]
                .joined(separator: "|")
            out.append(ImportedDrink(day: day,
                                     recipe: DrinkRecipe(kind: kind, name: name, volumeML: ml, abv: abv),
                                     count: count, sourceKey: key))
        }
        return out
    }
}

/// A small CSV reader: quoted fields, doubled quotes inside quotes, and \n, \r\n or \r line ends.
enum CSV {
    static func rows(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(ch)
                }
            } else if ch == "\"" {
                inQuotes = true
            } else if ch == delimiter {
                row.append(field)
                field = ""
            } else if ch == "\n" || ch == "\r\n" || ch == "\r" {
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else {
                field.append(ch)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}
