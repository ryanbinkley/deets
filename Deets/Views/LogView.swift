import SwiftUI
import SwiftData
import DeetsCore

/// Log a drink: pick the day, then tap one of The Usual, or build something else. Or mark the day
/// a dry day.
struct LogView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Entry.loggedAt, order: .reverse) private var entries: [Entry]
    @Query private var overrides: [UsualOverride]
    @Query private var checks: [RuleCheck]
    @AppStorage("units") private var unitsRaw = VolumeUnit.oz.rawValue

    @State private var when: Day = AppClock.today
    @State private var kind: DrinkKind = .wine
    @State private var sizeIndex = DrinkKind.wine.defaultSizeIndex
    @State private var abvByKind: [DrinkKind: Double] = Dictionary(uniqueKeysWithValues: DrinkKind.allCases.map { ($0, $0.defaultABV) })
    @State private var count = 1
    @State private var showCalendar = false
    @State private var toast: String?
    /// What Undo takes back.
    @State private var lastChange: LastChange?
    /// When Dry day was last tapped: a second tap straight away is a slip, not a change of mind.
    @State private var lastDryDayTap: Date?
    @State private var logs = 0
    @State private var editingUsual: UsualEdit?
    /// The drink just added and when: a second tap on it straight away is a slip, not a second drink.
    @State private var lastAdd: (recipe: DrinkRecipe, day: Day, at: Date)?
    /// True for a moment after Add, while the button says "Added" and can't add again.
    @State private var justAdded = false

    private enum LastChange {
        /// A drink added, and the day whose dry-day mark it took off, if any.
        case drink(Entry, unmarked: Day?)
        /// A day marked dry (true) or its mark taken off (false).
        case dryDay(Day, marked: Bool)
    }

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
                    dryDayRow(today: today).padding(.top, 20)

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

    /// "Dry day" for the chosen day: tap to mark it, tap again to take the mark off. A day with
    /// drinks logged can't be marked.
    private func dryDayRow(today: Day) -> some View {
        let logged = entries.filter { $0.dayKey == when.key }.reduce(0.0) { $0 + $1.standardDrinks }
        let hasDrinks = logged > 0
        let marked = !hasDrinks && DryDayMarks.isMarked(when, in: checks)
        let on = onDay(when, today: today)
        let note: String
        if hasDrinks {
            note = "\(Format.amount(logged)) already logged \(on)"
        } else if marked {
            note = "Marked for \(dayWord(when, today: today))"
        } else {
            note = "Nothing to drink \(on)"
        }
        return VStack(spacing: 0) {
            Hairline()
            Button { toggleDryDay(marked: marked) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Dry day")
                            .font(.system(size: 18, weight: .light))
                            .foregroundStyle(hasDrinks ? Theme.muted : Theme.ink)
                        Text(note).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    DryCheck(on: marked, dimmed: hasDrinks)
                }
                .frame(minHeight: 58)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(hasDrinks)
            .accessibilityLabel("Dry day")
            .accessibilityValue(note)
            .accessibilityAddTraits(marked ? .isSelected : [])
            Hairline()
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

    /// "today", "yesterday" or "Dec 9".
    private func dayWord(_ day: Day, today: Day) -> String {
        if day == today { return "today" }
        if day == today.adding(days: -1) { return "yesterday" }
        return day.shortTitle
    }

    /// "today", "yesterday" or "on Dec 9".
    private func onDay(_ day: Day, today: Day) -> String {
        day == today || day == today.adding(days: -1) ? dayWord(day, today: today) : "on \(day.shortTitle)"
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
        // A drink on a day marked dry takes the mark off (Undo puts it back).
        let unmarked: Day? = DryDayMarks.isMarked(when, in: checks) ? when : nil
        if let unmarked { DryDayMarks.unmark(unmarked, existing: checks, context: context) }
        lastChange = .drink(entry, unmarked: unmarked)
        toast = "\(recipe.name) · \(Format.amount(entry.standardDrinks)) added to \(dayWord(when, today: AppClock.today))"
        logs += 1
    }

    private func toggleDryDay(marked: Bool) {
        let now = Date()
        if let last = lastDryDayTap, now.timeIntervalSince(last) < 1 { return }
        lastDryDayTap = now
        let word = dayWord(when, today: AppClock.today)
        if marked {
            DryDayMarks.unmark(when, existing: checks, context: context)
            toast = "Dry day taken off \(word)"
        } else {
            DryDayMarks.mark(when, existing: checks, context: context)
            let title = word.prefix(1).uppercased() + String(word.dropFirst())
            toast = "\(title) marked as a dry day"
        }
        lastChange = .dryDay(when, marked: !marked)
        lastAdd = nil
        justAdded = false
        logs += 1
        // Marking a day dry is the end of logging it: the check fills, then the panel closes.
        // Taking a mark off keeps the panel open, since a drink is likely next.
        if !marked {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                dismiss()
            }
        }
    }

    private func undo() {
        if let change = lastChange {
            switch change {
            case .drink(let entry, let unmarked):
                context.delete(entry)
                try? context.save()
                if let unmarked { DryDayMarks.mark(unmarked, existing: checks, context: context) }
            case .dryDay(let day, let marked):
                if marked {
                    DryDayMarks.unmark(day, existing: checks, context: context)
                } else {
                    DryDayMarks.mark(day, existing: checks, context: context)
                }
            }
        }
        lastChange = nil
        lastAdd = nil
        justAdded = false
        toast = nil
    }
}

/// A round check for Dry day: filled once the day is marked, faint when it can't be.
private struct DryCheck: View {
    var size: CGFloat = 32
    let on: Bool
    let dimmed: Bool

    var body: some View {
        let color = dimmed ? Theme.dot : Theme.ink
        Image(systemName: "checkmark")
            .font(.system(size: size * 0.4, weight: on ? .medium : .light))
            .foregroundStyle(on ? Theme.paper : color)
            .frame(width: size, height: size)
            .background(Circle().fill(on ? Theme.ink : Color.clear))
            .overlay(Circle().stroke(color, lineWidth: 1.25))
            .accessibilityHidden(true)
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
