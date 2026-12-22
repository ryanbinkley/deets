import SwiftUI
import DeetsCore

/// "What we heard": the reading of their answers as a typical week they can check and nudge.
struct HeardScreen: View {
    let model: FirstLaunchModel
    @FocusState private var fixFocused: Bool

    var body: some View {
        FlowScreen {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel("What we heard")
                if model.reading || model.profile == nil {
                    ReadingIndicator()
                        .padding(.top, 18)
                    Text(readingNote)
                        .font(.system(size: 15, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .padding(.top, 12)
                } else if let p = model.profile {
                    Text(p.summary)
                        .font(.system(size: 19, weight: .light))
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                    // Where "a drink" stops meaning a glass or a can.
                    HStack(alignment: .top, spacing: 8) {
                        Circle().fill(Theme.accent).frame(width: 8, height: 8).padding(.top, 5)
                        Text("From here on, every number is in standard drinks (10\u{00A0}g of alcohol each), not glasses, cans or bottles. A big glass of wine or a pint of IPA is more than one.")
                            .font(.system(size: 14, weight: .light))
                            .foregroundStyle(Theme.muted)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 14)
                    if model.showCorrection {
                        correction
                    } else {
                        week(p)
                    }
                }
            }
        } buttons: {
            if !model.reading, model.profile != nil, !model.showCorrection {
                HStack(spacing: 12) {
                    SecondaryButton(title: "Not quite") {
                        model.showCorrection = true
                        fixFocused = true
                    }
                    PrimaryButton(title: "That’s about right") { model.go(.pastData) }
                }
            }
        }
    }

    /// In testing builds, the note that a copy goes to the developer; once released, that they stay put.
    private var readingNote: String {
        let who = Reader.usesAppleIntelligence ? "Apple Intelligence is reading your answers on your iPhone." : "Reading your answers on your iPhone."
        if Testing.shares {
            return who + " While JoshDeets is in testing, your answers and how JoshDeets reads them are shared with its developer to improve the app."
        }
        return who + " They don’t leave it."
    }

    private var correction: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What did we get wrong?").font(.system(size: 15)).padding(.top, 20)
            TextField("Wine most nights, but usually just the one glass.",
                      text: Binding(get: { model.correction }, set: { model.correction = $0 }), axis: .vertical)
                .font(.system(size: 17, weight: .light))
                .lineLimit(3...8)
                .focused($fixFocused)
                .tint(Theme.accent)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(fixFocused ? Theme.ink : Theme.line, lineWidth: 1))
                .padding(.top, 8)
            HStack(spacing: 12) {
                Button("Try again") {
                    fixFocused = false
                    model.retryWithCorrection()
                }
                .font(.system(size: 15))
                .padding(.horizontal, 20)
                .frame(minHeight: 44)
                .overlay(Capsule().stroke(Theme.ink, lineWidth: 1))
                .buttonStyle(.plain)
                .disabled(model.correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Cancel") {
                    fixFocused = false
                    model.showCorrection = false
                }
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Theme.muted)
                .frame(minHeight: 44)
                .buttonStyle(.plain)
            }
            .padding(.top, 12)
        }
    }

    private func week(_ p: DrinkingProfile) -> some View {
        let kinds = kindsInOrder(p)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel("A typical week")
                Spacer()
                HStack(spacing: 12) {
                    ForEach(Array(kinds.prefix(3).enumerated()), id: \.offset) { i, k in
                        HStack(spacing: 5) {
                            if i == 0 {
                                Circle().fill(Theme.accent).frame(width: 9, height: 9)
                            } else {
                                Circle().stroke(Theme.accent, lineWidth: 1.5).frame(width: 7, height: 7)
                            }
                            Text(k.shortName).font(.system(size: 12, weight: .light)).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            .padding(.top, 26)
            WeekDots(days: p.days, kinds: kinds)
                .frame(height: 128)
                .padding(.top, 10)
            HStack(spacing: 0) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, d in
                    Text(d).font(.system(size: 11)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 4)
            .accessibilityHidden(true)
            Text(p.math)
                .font(.system(size: 15, weight: .light))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 22)
            HStack(alignment: .center, spacing: 10) {
                Text(Format.amount(p.week.total))
                    .font(.system(size: 56, weight: .ultraLight))
                    .tracking(-2)
                    .contentTransition(.numericText())
                Text("standard drinks\na week").font(.system(size: 15, weight: .light)).foregroundStyle(Theme.muted)
                Spacer()
                let one = p.mainKind.noun(1)
                HStack(spacing: 10) {
                    roundButton("minus", "One less \(one) a week", enabled: (p.days.contains { ($0.counts[p.mainKind] ?? 0) > 0 })) {
                        model.nudge(-1)
                    }
                    roundButton("plus", "One more \(one) a week", enabled: p.days.reduce(0) { $0 + $1.total } < 70) {
                        model.nudge(1)
                    }
                }
            }
            .padding(.top, 6)
            .animation(.easeOut(duration: 0.2), value: p.week.total)
            Text("Close is good: you’ll see your real week once you start logging.")
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Theme.muted)
                .padding(.top, 6)
        }
    }

    private func roundButton(_ symbol: String, _ label: String, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .light))
                .frame(width: 44, height: 44)
                .overlay(Circle().stroke(Theme.ink, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }

    /// The kind they drink most first (drawn filled), then the others (drawn as rings).
    private func kindsInOrder(_ p: DrinkingProfile) -> [Serving] {
        var totals: [Serving: Int] = [:]
        for d in p.days { for (k, n) in d.counts { totals[k, default: 0] += n } }
        let rest = Serving.allCases.filter { $0 != p.mainKind && (totals[$0] ?? 0) > 0 }
            .sorted { (totals[$0] ?? 0) > (totals[$1] ?? 0) }
        return [p.mainKind] + rest
    }
}

extension Serving {
    var shortName: String {
        switch self {
        case .wine: return "wine"
        case .beer: return "beer"
        case .spirit: return "spirits"
        case .cocktail: return "cocktails"
        }
    }
}

/// One dot per drink, stacked up from the baseline; the main kind filled, others as rings; a dry day is a small grey ring.
struct WeekDots: View {
    let days: [DayDrinks]
    let kinds: [Serving]

    var body: some View {
        Canvas { ctx, size in
            let pitch = size.width / 7
            let base = size.height - 18
            let most = days.map(\.total).max() ?? 0
            let gap = most > 1 ? min(15, (base - 8) / CGFloat(most - 1)) : 15
            for (i, d) in days.enumerated() {
                let cx = pitch * (CGFloat(i) + 0.5)
                var k = 0
                for (j, kind) in kinds.enumerated() {
                    for _ in 0..<(d.counts[kind] ?? 0) {
                        let cy = base - gap * CGFloat(k)
                        if j == 0 {
                            ctx.fill(Path(ellipseIn: CGRect(x: cx - 5.5, y: cy - 5.5, width: 11, height: 11)), with: .color(Theme.accent))
                        } else {
                            ctx.stroke(Path(ellipseIn: CGRect(x: cx - 4.75, y: cy - 4.75, width: 9.5, height: 9.5)),
                                       with: .color(Theme.accent), lineWidth: 1.5)
                        }
                        k += 1
                    }
                }
                if k == 0 {
                    ctx.stroke(Path(ellipseIn: CGRect(x: cx - 3.5, y: base - 3.5, width: 7, height: 7)), with: .color(Theme.muted), lineWidth: 1)
                }
            }
            var line = Path()
            line.move(to: CGPoint(x: 0, y: size.height - 7.5))
            line.addLine(to: CGPoint(x: size.width, y: size.height - 7.5))
            ctx.stroke(line, with: .color(Theme.line), lineWidth: 1)
        }
        .accessibilityElement()
        .accessibilityLabel(label)
    }

    private var label: String {
        let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        return "A typical week: " + days.enumerated().map { i, d in
            d.total > 0 ? "\(names[i]) \(d.total)" : "\(names[i]) none"
        }.joined(separator: ", ") + "."
    }
}

/// Three dots that breathe while the answers are read.
struct ReadingIndicator: View {
    @State private var on = false

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(Theme.accent).frame(width: 10, height: 10)
                    .opacity(on ? 1 : 0.25)
                    .animation(.easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.2), value: on)
            }
        }
        .onAppear { on = true }
        .accessibilityLabel("Reading your answers")
    }
}
