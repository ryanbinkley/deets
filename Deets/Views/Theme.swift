import SwiftUI
import UIKit

/// Black, white and one accent. Dark mode flips paper and ink.
enum Theme {
    static let accent = Color(light: 0xFF4D1A, dark: 0xFF4D1A)
    static let ink = Color(light: 0x111111, dark: 0xF2F2F2)
    static let muted = Color(light: 0x6B6B6B, dark: 0x9A9A9A)
    static let line = Color(light: 0xEAEAEA, dark: 0x262626)
    static let dot = Color(light: 0xC9C9C9, dark: 0x4A4A4A)
    static let paper = Color(light: 0xFFFFFF, dark: 0x000000)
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

/// The orange-ringed "+" used on every add button.
struct PlusMark: View {
    var size: CGFloat = 34
    var body: some View {
        Text("+")
            .font(.system(size: size * 0.62, weight: .ultraLight))
            .foregroundStyle(Theme.accent)
            .frame(width: size, height: size)
            .overlay(Circle().stroke(Theme.accent, lineWidth: 1.25))
            .accessibilityHidden(true)
    }
}
