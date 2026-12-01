import SwiftUI
import SwiftData
import DeetsCore

/// Edit a logged drink (from History), or change one of The Usual from now on.
struct DrinkEditor: View {
    enum Mode {
        case entry(Entry)
        case usual(DrinkRecipe)
    }

    let mode: Mode
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var overrides: [UsualOverride]
    @AppStorage("units") private var unitsRaw = VolumeUnit.oz.rawValue

    @State private var kind: DrinkKind
    @State private var name: String
    @State private var volumeML: Double
    @State private var abv: Double
    @State private var count: Int
    @State private var date: Date
    @State private var note: String

    init(mode: Mode) {
        self.mode = mode
        switch mode {
        case .entry(let e):
            _kind = State(initialValue: e.kind)
            _name = State(initialValue: e.name)
            _volumeML = State(initialValue: e.volumeML)
            _abv = State(initialValue: e.abv)
            _count = State(initialValue: e.count)
            _date = State(initialValue: e.day.date)
            _note = State(initialValue: e.note)
        case .usual(let r):
            _kind = State(initialValue: r.kind)
            _name = State(initialValue: r.name)
            _volumeML = State(initialValue: r.volumeML)
            _abv = State(initialValue: r.abv)
            _count = State(initialValue: 1)
            _date = State(initialValue: AppClock.today.date)
            _note = State(initialValue: "")
        }
    }

    private var isEntry: Bool {
        if case .entry = mode { return true }
        return false
    }

    private var units: VolumeUnit { VolumeUnit(rawValue: unitsRaw) ?? .oz }

    private var recipe: DrinkRecipe {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return DrinkRecipe(kind: kind, name: trimmed.isEmpty ? kind.title : trimmed, volumeML: volumeML, abv: abv)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    Text(isEntry ? "Edit drink" : "Edit The Usual").font(.system(size: 17, weight: .medium))
                    HStack {
                        Button("Cancel") { dismiss() }
                            .font(.system(size: 17, weight: .light))
                            .foregroundStyle(Theme.muted)
                        Spacer()
                        Button("Save") { save() }
                            .font(.system(size: 17))
                            .foregroundStyle(Theme.ink)
                    }
                    .frame(minHeight: 44)
                }
                .foregroundStyle(Theme.ink)
                .padding(.top, 12)

                if !isEntry {
                    Text("Changes apply from now on. Drinks you've already logged stay as they were.")
                        .font(.system(size: 13, weight: .light))
                        .foregroundStyle(Theme.muted)
                        .padding(.top, 10)
                }

                SectionLabel("Name").padding(.top, 24)
                TextField(kind.title, text: $name)
                    .font(.system(size: 18, weight: .light))
                    .frame(minHeight: 44)
                    .overlay(alignment: .bottom) { Hairline() }

                SectionLabel("Type").padding(.top, 24)
                HStack(spacing: 8) {
                    ForEach(DrinkKind.allCases, id: \.self) { k in
                        Chip(title: k.title, selected: kind == k) { kind = k }
                    }
                }
                .padding(.top, 10)

                SectionLabel("Size").padding(.top, 24)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(kind.sizes.enumerated()), id: \.offset) { _, size in
                            Chip(title: units == .ml ? "\(Int(size.ml.rounded())) ml" : size.label,
                                 selected: abs(size.ml - volumeML) < 1) { volumeML = size.ml }
                        }
                    }
                    .padding(.horizontal, 24)
                }
                .padding(.horizontal, -24)
                .padding(.top, 10)
                AmountStepper(value: Volume.label(ml: volumeML, unit: units),
                              minus: { volumeML = max(10, volumeML - sizeStep) },
                              plus: { volumeML = min(2000, volumeML + sizeStep) },
                              minusLabel: "Smaller", plusLabel: "Bigger")
                    .padding(.top, 12)

                SectionLabel("Strength").padding(.top, 24)
                AmountStepper(value: String(format: "%.1f%%", abv),
                              minus: { abv = max(0.5, ((abv - 0.5) * 2).rounded() / 2) },
                              plus: { abv = min(80, ((abv + 0.5) * 2).rounded() / 2) },
                              minusLabel: "Lower strength", plusLabel: "Raise strength")
                    .padding(.top, 8)

                if isEntry {
                    SectionLabel("How many").padding(.top, 24)
                    AmountStepper(value: "× \(count)",
                                  minus: { count = max(1, count - 1) }, plus: { count += 1 },
                                  minusLabel: "One fewer", plusLabel: "One more")
                        .padding(.top, 8)

                    SectionLabel("Day").padding(.top, 24)
                    DatePicker("Day", selection: $date, in: ...AppClock.today.date, displayedComponents: .date)
                        .labelsHidden()
                        .tint(Theme.accent)
                        .padding(.top, 8)

                    SectionLabel("Note").padding(.top, 24)
                    TextField("Optional", text: $note)
                        .font(.system(size: 16, weight: .light))
                        .frame(minHeight: 44)
                        .overlay(alignment: .bottom) { Hairline() }
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(Format.amount(recipe.standardDrinks * Double(isEntry ? count : 1)))
                        .font(.system(size: 44, weight: .ultraLight))
                        .foregroundStyle(Theme.accent)
                    Text("standard drinks").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                }
                .padding(.top, 28)

                if case .entry(let entry) = mode {
                    Button(role: .destructive) {
                        context.delete(entry)
                        try? context.save()
                        dismiss()
                    } label: {
                        Text("Delete this drink")
                            .font(.system(size: 16, weight: .light))
                            .foregroundStyle(Theme.accent)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 20)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.paper.ignoresSafeArea())
    }

    /// Half an ounce, or 10 ml.
    private var sizeStep: Double { units == .oz ? Volume.ml(fromOunces: 0.5) : 10 }

    private func save() {
        switch mode {
        case .entry(let e):
            e.kindRaw = kind.rawValue
            e.name = recipe.name
            e.volumeML = volumeML
            e.abv = abv
            e.count = count
            e.dayKey = Day(date).key
            e.note = note
            try? context.save()
        case .usual(let old):
            UsualStore.replace(old, with: recipe, overrides: overrides, context: context)
        }
        dismiss()
    }
}
