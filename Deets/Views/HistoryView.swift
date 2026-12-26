import SwiftUI
import SwiftData
import DeetsCore

/// A year of dots: one row per month, one dot per day. Dry days are tiny grey dots, drinking days
/// orange and sized to your own range. Tap any past day, or drag across the year, to see, delete or
/// add its drinks: the day under your thumb is ringed, and its total shows big in the bottom-left
/// corner, which a right thumb on the dots doesn't cover.
///
/// The page doesn't scroll, so a drag on the dots always picks days. The month rows give a little
/// on shorter phones, and the day's drinks take the room that's left above the total; only their
/// list scrolls.
struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query private var entries: [Entry]
    @Query private var checks: [RuleCheck]
    @Binding var year: Int
    let onLog: (Day) -> Void
    @Environment(\.readOnly) private var readOnly
    @Environment(\.scenePhase) private var scenePhase

    @State private var selected: Day?
    @State private var editing: Entry?

    var body: some View {
        let today = AppClock.today
        let totals = entries.totals
        let t = TrendSummary(totals: totals, annualPlan: 0, year: year, today: today)
        let yearValues = totals.values(inYear: year)
        let scale = DotScale(values: yearValues)
        let drinkDays = t.daily.prefix(t.finishedDays).filter { $0 > 0 }.count
        let day = selected ?? defaultDay(totals: totals, today: today)

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(Format.amount(yearValues.reduce(0, +)))
                    .font(.system(size: 56, weight: .ultraLight))
                    .tracking(-2)
                Text("standard drinks").font(.system(size: 17, weight: .light)).foregroundStyle(Theme.muted)
            }
            .foregroundStyle(Theme.ink)
            .padding(.top, 12)
            Text("\(drinkDays) days with drinks · \(t.trackedDays - drinkDays) dry days")
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Theme.muted)
                .padding(.top, 8)

            VStack(spacing: 0) {
                ForEach(1...12, id: \.self) { month in
                    MonthRow(year: year, month: month, totals: totals, today: today, selected: day, scale: scale)
                }
            }
            .overlay {
                GeometryReader { geo in
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                            pick(at: drag.location, size: geo.size, today: today)
                        })
                }
            }
            .sensoryFeedback(.selection, trigger: day)
            .padding(.top, 24)
            // The year gets its full height first; the day's details make do with the rest.
            .layoutPriority(1)

            DayDetail(day: day, entries: entries.filter { $0.dayKey == day.key }, total: totals[day],
                      markedDry: DryDayMarks.isMarked(day, in: checks),
                      onAdd: { onLog(day) }, onEdit: { editing = $0 }, onDelete: delete)
                .padding(.top, 20)
                .frame(minHeight: DayDetail.minHeight + 20, maxHeight: .infinity, alignment: .bottom)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(item: $editing) { entry in DrinkEditor(mode: .entry(entry)) }
        .onChange(of: year) { _, _ in selected = nil }
        // A day picked earlier doesn't linger: back from the background, it's today again.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { selected = nil }
        }
    }

    /// The day under a finger on the year grid; future days aren't picked.
    private func pick(at point: CGPoint, size: CGSize, today: Day) {
        let month = min(12, max(1, Int(point.y / (size.height / 12)) + 1))
        let pitch = (size.width - MonthRow.labelWidth - MonthRow.totalWidth) / 31
        let first = Day(year: year, month: month, day: 1)
        let next = month == 12 ? Day(year: year + 1, month: 1, day: 1) : Day(year: year, month: month + 1, day: 1)
        let d = min(first.days(to: next), max(1, Int((point.x - MonthRow.labelWidth) / pitch) + 1))
        let day = Day(year: year, month: month, day: d)
        guard day <= today, day != selected else { return }
        selected = day
    }

    /// Today in this year, so Add a drink adds to today. Another year, or someone else's Deets
    /// (where nothing is added), opens on the most recent drinking day instead.
    private func defaultDay(totals: DayTotals, today: Day) -> Day {
        if year == today.year && !readOnly { return today }
        let days = totals.byDay.keys.filter { $0.year == year && $0 <= today }
        if let latest = days.max() { return latest }
        return year == today.year ? today : Day(year: year, month: 12, day: 31)
    }

    private func delete(_ entry: Entry) {
        context.delete(entry)
        try? context.save()
    }
}

private struct MonthRow: View {
    let year: Int
    let month: Int
    let totals: DayTotals
    let today: Day
    let selected: Day
    let scale: DotScale

    /// 26 points a month, down to 20 on shorter phones.
    static let height: CGFloat = 26
    static let minHeight: CGFloat = 20
    static let labelWidth: CGFloat = 28
    static let totalWidth: CGFloat = 34
    /// Room either side so a big dot on the 1st or the 31st isn't cut off.
    private static let bleed: CGFloat = 10

    private static let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    var body: some View {
        let first = Day(year: year, month: month, day: 1)
        let next = month == 12 ? Day(year: year + 1, month: 1, day: 1) : Day(year: year, month: month + 1, day: 1)
        let length = first.days(to: next)
        let monthTotal = (0..<length).reduce(0.0) { $0 + totals[first.adding(days: $1)] }

        HStack(spacing: 0) {
            Text(Self.names[month - 1])
                .font(.system(size: 11))
                .foregroundStyle(Theme.muted)
                .frame(width: Self.labelWidth, alignment: .leading)
            GeometryReader { geo in
                let pitch = geo.size.width / 31
                let bleed = Self.bleed
                Canvas { ctx, size in
                    let cy = size.height / 2
                    func circle(_ d: Int, _ r: CGFloat) -> Path {
                        let cx = bleed + pitch * (CGFloat(d) - 0.5)
                        return Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
                    }
                    var drinks = Path()
                    for d in 1...length {
                        let day = Day(year: year, month: month, day: d)
                        if day > today { break }
                        let v = totals[day]
                        if v > 0 {
                            drinks.addPath(circle(d, CGFloat(scale.radius(v))))
                        } else if day == today {
                            ctx.stroke(circle(d, 3.5), with: .color(Theme.ink), lineWidth: 1.25)
                        } else {
                            ctx.fill(circle(d, 1.4), with: .color(Theme.dot))
                        }
                    }
                    // Overlapping days merge into one shape.
                    ctx.fill(drinks, with: .color(Theme.accent))
                    if selected.year == year && selected.month == month {
                        let v = totals[selected]
                        let r = v > 0 ? CGFloat(scale.radius(v)) : 3.5
                        ctx.stroke(circle(selected.day, r), with: .color(Theme.ink), lineWidth: 1.5)
                    }
                }
                .frame(width: geo.size.width + 2 * bleed, height: geo.size.height)
                .offset(x: -bleed)
            }
            .frame(minHeight: Self.minHeight, maxHeight: Self.height)
            Text(monthTotal > 0 ? (monthTotal >= 100 ? Format.whole(monthTotal) : Format.amount(monthTotal)) : "—")
                .font(.system(size: 11, weight: .light))
                .foregroundStyle(monthTotal > 0 ? Theme.ink : Theme.muted)
                .frame(width: Self.totalWidth, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Self.names[month - 1]): \(Format.amount(monthTotal)) standard drinks")
    }
}

private struct DayDetail: View {
    let day: Day
    let entries: [Entry]
    let total: Double
    /// Marked a dry day from Log a drink (shown as "Dry ✓").
    let markedDry: Bool
    let onAdd: () -> Void
    let onEdit: (Entry) -> Void
    let onDelete: (Entry) -> Void

    @AppStorage("units") private var unitsRaw = VolumeUnit.oz.rawValue
    @Environment(\.readOnly) private var readOnly

    var body: some View {
        let units = VolumeUnit(rawValue: unitsRaw) ?? .oz
        let amount = Format.amount(total)
        VStack(alignment: .leading, spacing: 0) {
            // The day's drinks, just above its total; a busy day's list scrolls here, not the page.
            BottomScroll {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(entries.sorted { $0.loggedAt < $1.loggedAt }) { entry in
                        Button { onEdit(entry) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.count > 1 ? "\(entry.name) × \(entry.count)" : entry.name)
                                        .font(.system(size: 16, weight: .light))
                                        .foregroundStyle(Theme.ink)
                                    Text("\(Volume.label(ml: entry.volumeML, unit: units)) · \(Format.abv(entry.abv))")
                                        .font(.system(size: 13, weight: .light))
                                        .foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                Text(Format.amount(entry.standardDrinks))
                                    .font(.system(size: 15, weight: .light))
                                    .foregroundStyle(Theme.muted)
                            }
                            .frame(minHeight: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(readOnly)
                        .accessibilityLabel(readOnly ? "\(entry.name), \(Format.amount(entry.standardDrinks)) standard drinks"
                                                     : "Edit \(entry.name), \(Format.amount(entry.standardDrinks)) standard drinks")
                        .contextMenu {
                            if !readOnly {
                                Button(role: .destructive) { onDelete(entry) } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                        Hairline()
                    }
                    if !readOnly {
                        Button(action: onAdd) {
                            HStack(spacing: 12) {
                                PlusMark(size: 28)
                                Text("Add a drink to this day").font(.system(size: 15, weight: .light)).foregroundStyle(Theme.ink)
                            }
                            .frame(minHeight: 52)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add a drink to \(day.longTitle)")
                    }
                }
            }
            .frame(minHeight: 52)
            Hairline().padding(.top, 4).padding(.bottom, 10)
            DayReadout(title: day.longTitle, value: total > 0 ? amount : "Dry",
                       unit: total > 0 ? (amount == "1.0" ? "standard drink" : "standard drinks") : (markedDry ? "✓" : ""))
        }
    }

    /// One row, then the day's total.
    static let minHeight: CGFloat = 52 + 15 + DayReadout.height + 4
}
