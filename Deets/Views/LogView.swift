import SwiftUI
import SwiftData
import DeetsCore

/// Log a drink: pick the day, then tap one of The Usual, or build something else.
struct LogView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Entry.loggedAt, order: .reverse) private var entries: [Entry]
    @Query private var overrides: [UsualOverride]
    @AppStorage("units") private var unitsRaw = VolumeUnit.oz.rawValue

    @State private var when: Day = AppClock.today
    @State private var kind: DrinkKind = .wine
    @State private var sizeIndex = DrinkKind.wine.defaultSizeIndex
    @State private var abvByKind: [DrinkKind: Double] = Dictionary(uniqueKeysWithValues: DrinkKind.allCases.map { ($0, $0.defaultABV) })
    @State private var count = 1
    @State private var showCalendar = false
    @State private var toast: String?
    @State private var lastEntry: Entry?
    @State private var logs = 0
    @State private var editingUsual: UsualEdit?
    /// The drink just added and when: a second tap on it straight away is a slip, not a second drink.
    @State private var lastAdd: (recipe: DrinkRecipe, day: Day, at: Date)?
    /// True for a moment after Add, while the button says "Added" and can't add again.
    @State private var justAdded = false

    init(initialDay: Day = AppClock.today) {
        _when = State(initialValue: initialDay)
    }

    private var units: VolumeUnit { VolumeUnit(rawValue: unitsRaw) ?? .oz }

    private var custom: DrinkRecipe {
        let sizes = kind.sizes
        let size = sizes[min(sizeIndex, sizes.count - 1)]
        return DrinkRecipe(kind: kind, name: kind.title, volumeML: size.ml, abv: abvByKind[kind] ?? kind.defaultABV)
    }

    var body: some View {
        let today = AppClock.today
        let usual = UsualStore.current(entries: entries, overrides: overrides, today: today)

        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    dayRow(today: today).padding(.top, 18)

                    SectionLabel("The Usual").padding(.top, 32)
                    VStack(spacing: 0) {
                        Hairline()
                        ForEach(usual, id: \.self) { recipe in
                            Button { log(recipe, count: 1) } label: { usualRow(recipe) }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Add \(recipe.name), \(Volume.label(ml: recipe.volumeML, unit: units)), \(Format.abv(recipe.abv))")
                                .contextMenu {
                                    Button { editingUsual = UsualEdit(recipe: recipe) } label: {
                                        Label("Change size or strength", systemImage: "slider.horizontal.3")
                                    }
                                }
                            Hairline()
                        }
                    }
                    .padding(.top, 6)

                    SectionLabel("Something else").padding(.top, 56)
                    kindTabs.padding(.top, 4)
                    sizeRow.padding(.top, 12)
                    HStack(spacing: 16) {
                        AmountStepper(value: abvText, minus: { setABV(-0.5) }, plus: { setABV(0.5) }, minusLabel: "Lower strength", plusLabel: "Raise strength")
                        AmountStepper(value: "× \(count)", minus: { count = max(1, count - 1) }, plus: { count += 1 }, minusLabel: "One fewer", plusLabel: "One more")
                    }
                    .padding(.top, 14)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 140)
            }

            VStack(spacing: 12) {
                if let toast {
                    HStack {
                        Text(toast).font(.system(size: 15, weight: .light))
                        Spacer()
                        Button("Undo") { undo() }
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
                HStack(alignment: .center, spacing: 16) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(Format.amount(custom.standardDrinks * Double(count)))
                            .font(.system(size: 44, weight: .ultraLight))
                            .foregroundStyle(Theme.accent)
                        Text("standard\ndrinks")
                            .font(.system(size: 13, weight: .light))
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Button { log(custom, count: count, fromAdd: true) } label: {
                        HStack(spacing: 6) {
                            if justAdded { Image(systemName: "checkmark").font(.system(size: 15, weight: .medium)) }
                            Text(justAdded ? "Added" : addLabel(today: today))
                        }
                        .font(.system(size: 17))
                        .padding(.horizontal, 28)
                        .frame(minHeight: 56)
                        .foregroundStyle(Theme.paper)
                        .background(Capsule().fill(Theme.ink))
                    }
                    .buttonStyle(.plain)
                    .disabled(justAdded)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .background(Theme.paper)
        }
        .background(Theme.paper.ignoresSafeArea())
        .animation(.easeOut(duration: 0.2), value: toast)
        .sensoryFeedback(.success, trigger: logs)
        .task(id: logs) {
            guard toast != nil else { return }
            // A newer add cancels this one: then it leaves the button and the toast to the new one.
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            justAdded = false
            do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
            toast = nil
        }
        .sheet(item: $editingUsual) { edit in DrinkEditor(mode: .usual(edit.recipe)) }
        .sheet(isPresented: $showCalendar) {
            DayPickerSheet(day: $when, latest: today)
                .presentationDetents([.medium])
        }
    }

    private var header: some View {
        ZStack {
            Text("Log a drink").font(.system(size: 17, weight: .medium))
            HStack {
                Button("Close") { dismiss() }
                    .font(.system(size: 17, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .frame(minHeight: 44)
                Spacer()
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.top, 12)
    }

    private func dayRow(today: Day) -> some View {
        let options: [(String, Day)] = [
            (today.adding(days: -2).weekdayName, today.adding(days: -2)),
            ("Yesterday", today.adding(days: -1)),
            ("Today", today)
        ]
        let earlier = !options.contains { $0.1 == when }
        return HStack(spacing: 8) {
            ForEach(options.indices, id: \.self) { i in
                Chip(title: options[i].0, selected: when == options[i].1) { when = options[i].1 }
            }
            Spacer(minLength: 0)
            Button { showCalendar = true } label: {
                Image(systemName: "calendar")
                    .font(.system(size: 17, weight: .light))
                    .frame(width: 44, height: 44)
                    .overlay(Circle().stroke(earlier ? Theme.ink : Theme.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.ink)
            .accessibilityLabel(earlier ? "Logging for \(when.longTitle). Pick another day" : "Pick an earlier day")
        }
    }

    private func usualRow(_ recipe: DrinkRecipe) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(recipe.name).font(.system(size: 18, weight: .light)).foregroundStyle(Theme.ink)
                Text("\(Volume.label(ml: recipe.volumeML, unit: units)) · \(Format.abv(recipe.abv))")
                    .font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
            }
            Spacer()
            Text(Format.amount(recipe.standardDrinks))
                .font(.system(size: 16, weight: .light)).foregroundStyle(Theme.muted)
                .padding(.trailing, 16)
            PlusMark(size: 32)
        }
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }

    private var kindTabs: some View {
        HStack {
            ForEach(DrinkKind.allCases, id: \.self) { k in
                Button {
                    kind = k
                    sizeIndex = k.defaultSizeIndex
                } label: {
                    Text(k.title)
                        .font(.system(size: 16, weight: kind == k ? .regular : .light))
                        .foregroundStyle(kind == k ? Theme.ink : Theme.muted)
                        .frame(minHeight: 44)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(kind == k ? Theme.ink : Color.clear).frame(height: 1.5)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(kind == k ? .isSelected : [])
                if k != DrinkKind.allCases.last { Spacer() }
            }
        }
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var sizeRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(kind.sizes.enumerated()), id: \.offset) { i, size in
                    Chip(title: units == .ml && !size.label.contains("bottle") && size.label != "Bottle"
                            ? "\(Int(size.ml.rounded())) ml" : size.label,
                         selected: sizeIndex == i) { sizeIndex = i }
                }
            }
            .padding(.horizontal, 24)
        }
        .padding(.horizontal, -24)
    }

    private var abvText: String {
        String(format: "%.1f%%", abvByKind[kind] ?? kind.defaultABV)
    }

    private func setABV(_ delta: Double) {
        let current = abvByKind[kind] ?? kind.defaultABV
        abvByKind[kind] = min(80, max(0.5, ((current + delta) * 2).rounded() / 2))
    }

    private func addLabel(today: Day) -> String {
        if when == today { return "Add" }
        if when == today.adding(days: -1) { return "Add to yesterday" }
        return "Add to \(when.shortTitle)"
    }

    private func log(_ recipe: DrinkRecipe, count: Int, fromAdd: Bool = false) {
        // One tap, one drink. The same drink again within a moment and a half is a double tap (the
        // sheet stays open after Add, so it's easy to tap twice); × 2 is the way to add two.
        let now = Date()
        if let last = lastAdd, last.recipe == recipe, last.day == when, now.timeIntervalSince(last.at) < 1.5 { return }
        lastAdd = (recipe, when, now)
        if fromAdd { justAdded = true }
        let entry = Entry(day: when, recipe: recipe, count: count)
        context.insert(entry)
        try? context.save()
        lastEntry = entry
        let today = AppClock.today
        let dayWord = when == today ? "today" : when == today.adding(days: -1) ? "yesterday" : when.shortTitle
        toast = "\(recipe.name) · \(Format.amount(entry.standardDrinks)) added to \(dayWord)"
        logs += 1
    }

    private func undo() {
        if let lastEntry {
            context.delete(lastEntry)
            try? context.save()
        }
        lastEntry = nil
        lastAdd = nil
        justAdded = false
        toast = nil
    }
}

/// Pick any day up to today.
struct DayPickerSheet: View {
    @Binding var day: Day
    let latest: Day
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Done") {
                    day = Day(date)
                    dismiss()
                }
                .font(.system(size: 17))
                .foregroundStyle(Theme.ink)
                .frame(minHeight: 44)
            }
            DatePicker("Day", selection: $date, in: ...latest.date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(Theme.accent)
        }
        .padding(.horizontal, 24)
        .onAppear { date = day.date }
    }
}
