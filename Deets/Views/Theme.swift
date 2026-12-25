import SwiftUI
import UIKit
import DeetsCore

/// Black, white and one accent. Dark mode flips paper and ink.
enum Theme {
    static let accent = Color(light: 0xFF4D1A, dark: 0xFF4D1A)
    /// One bright color per section, a step off the primaries: drinks are the accent (tangerine).
    static let meditate = Color(light: 0x8A4DFF, dark: 0x8A4DFF)    // violet
    static let sleep = Color(light: 0x2F6BFF, dark: 0x2F6BFF)       // cobalt
    static let move = Color(light: 0x0FA855, dark: 0x1FD173)        // green, deeper on white
    /// Activity's green for small text: deeper still on white, so it reads.
    static let moveText = Color(light: 0x0A8040, dark: 0x1FD173)
    static let weight = Color(light: 0xF0A000, dark: 0xFFB627)      // marigold, deeper on white
    static let ink = Color(light: 0x111111, dark: 0xF2F2F2)
    static let muted = Color(light: 0x6B6B6B, dark: 0x9A9A9A)
    static let line = Color(light: 0xEAEAEA, dark: 0x262626)
    static let dot = Color(light: 0xC9C9C9, dark: 0x4A4A4A)
    static let paper = Color(light: 0xFFFFFF, dark: 0x000000)
    /// The plan line, the same in every chart: ink, dashed.
    static let planStroke = StrokeStyle(lineWidth: 1.25, dash: [3, 3])
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

/// Small grey caps: "LAST 7 DAYS".
struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 13, weight: .medium))
            .tracking(0.8)
            .foregroundStyle(Theme.muted)
    }
}

/// Pill button: black when selected, hairline outline otherwise.
struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .light))
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .foregroundStyle(selected ? Theme.paper : Theme.ink)
                .background(Capsule().fill(selected ? Theme.ink : Color.clear))
                .overlay(Capsule().stroke(selected ? Theme.ink : Theme.line, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1) }
}

/// The picked day on a year of dots: its date, then its main number, big, in the bottom-left corner,
/// where a right thumb dragging across the year doesn't cover it. Every year of dots ends with one.
struct DayReadout: View {
    let title: String
    let value: String
    var unit: String = ""
    var color: Color = Theme.ink
    /// A word or two after the date, such as what made the day active.
    var tag: String = ""
    var tagColor: Color = Theme.muted

    static let height: CGFloat = 82

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(title).foregroundStyle(Theme.ink)
                if !tag.isEmpty {
                    Text(" · ").foregroundStyle(Theme.muted)
                    Text(tag).foregroundStyle(tagColor)
                }
            }
            .font(.system(size: 15))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value)
                    .font(.system(size: 48, weight: .ultraLight))
                    .tracking(-1.5)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(1)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 17, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .bottomLeading)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
    }
}

/// A list that sits at the bottom of the room it's given, just above the day's readout, and
/// scrolls when it doesn't fit.
struct BottomScroll<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .bottomLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.bottom)
        }
    }
}

/// The orange-ringed "+" used on every add button.
struct PlusMark: View {
    var size: CGFloat = 34
    var color: Color = Theme.accent
    var body: some View {
        Text("+")
            .font(.system(size: size * 0.62, weight: .ultraLight))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .overlay(Circle().stroke(color, lineWidth: 1.25))
            .accessibilityHidden(true)
    }
}

/// − value + with round 44pt buttons.
struct AmountStepper: View {
    let value: String
    let minus: () -> Void
    let plus: () -> Void
    let minusLabel: String
    let plusLabel: String

    var body: some View {
        HStack {
            round("−", minusLabel, minus)
            Spacer(minLength: 4)
            Text(value).font(.system(size: 24, weight: .ultraLight)).foregroundStyle(Theme.ink).lineLimit(1)
            Spacer(minLength: 4)
            round("+", plusLabel, plus)
        }
        .frame(maxWidth: .infinity)
    }

    private func round(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(.system(size: 22, weight: .ultraLight))
                .foregroundStyle(Theme.ink)
                .frame(width: 44, height: 44)
                .overlay(Circle().stroke(Theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Dark confirmation bar with Undo.
struct ToastView: View {
    let text: String
    let onUndo: () -> Void

    var body: some View {
        HStack {
            Text(text).font(.system(size: 15, weight: .light))
            Spacer()
            Button("Undo", action: onUndo)
                .font(.system(size: 15, weight: .medium))
                .frame(minHeight: 44)
        }
        .padding(.leading, 18).padding(.trailing, 12)
        .frame(minHeight: 52)
        .foregroundStyle(Theme.paper)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.ink))
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .accessibilityElement(children: .contain)
    }
}

/// Opens the editor for one of The Usual.
struct UsualEdit: Identifiable {
    let id = UUID()
    let recipe: DrinkRecipe
}

/// ‹ 2026 › — the year shown on History and Meditation.
struct YearPicker: View {
    @Binding var year: Int
    let first: Int
    let last: Int
    var chevronWidth: CGFloat = 40

    var body: some View {
        HStack(spacing: 0) {
            Button { year -= 1 } label: { chevron("chevron.left", enabled: year > first) }
                .disabled(year <= first)
                .accessibilityLabel("Previous year")
            Text(String(year)).font(.system(size: 15))
            Button { year += 1 } label: { chevron("chevron.right", enabled: year < last) }
                .disabled(year >= last)
                .accessibilityLabel("Next year")
        }
        .foregroundStyle(Theme.ink)
    }

    private func chevron(_ name: String, enabled: Bool) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .light))
            .foregroundStyle(enabled ? Theme.muted : Theme.line)
            .frame(width: chevronWidth, height: 44)
    }
}

/// Week · Month · Year · All time: the row of period buttons on each section's trend page, the
/// picked one filled. The same everywhere, so every section changes period the same way.
struct PeriodChips<Item: Hashable>: View {
    let items: [Item]
    let selected: Item
    let title: (Item) -> String
    let pick: (Item) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(items, id: \.self) { item in
                chip(item, on: item == selected)
            }
            Spacer(minLength: 0)
        }
    }

    private func chip(_ item: Item, on: Bool) -> some View {
        Button { pick(item) } label: {
            Text(title(item))
                .font(.system(size: 13, weight: on ? .medium : .regular))
                .foregroundStyle(on ? Theme.paper : Theme.ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 11)
                .frame(height: 32)
                .background(Capsule().fill(on ? Theme.ink : Color.clear))
                .overlay(Capsule().stroke(on ? Theme.ink : Theme.line, lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The plan's own stretch · Rest of 2026 · 2027: above each plan's header while it's adjusted, so
/// next year's plan can be seen from January 1 to December 31.
struct PlanWindowChips: View {
    @Binding var window: PlanWindow
    /// The plan's own stretch, such as "To Feb 23".
    let ahead: String
    let today: Day

    var body: some View {
        PeriodChips(items: PlanWindow.allCases, selected: window,
                    title: { (w: PlanWindow) -> String in w.title(ahead: ahead, today: today) },
                    pick: { (w: PlanWindow) in window = w })
    }
}

extension PlanWindow {
    /// "Dec 25 to Dec 31", or "Jan 1 to Dec 31, 2027" for next year.
    func span(_ r: Range) -> String {
        let span = "\(r.start.shortTitle) to \(r.last.shortTitle)"
        return self == .nextYear ? "\(span), \(r.last.year)" : span
    }
}
