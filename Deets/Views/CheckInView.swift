import SwiftUI
import SwiftData
import DeetsCore

/// Opens the check-in list for a week or month.
struct CheckInRequest: Identifiable {
    let id = UUID()
    let from: Day
    let through: Day
}

/// A weekly or monthly check-in: each day with what's logged (or "Dry"), and a + to add to it.
struct CheckInView: View {
    let from: Day
    let through: Day
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var entries: [Entry]
    @Query private var records: [PlanRecord]
    @Query private var checks: [RuleCheck]
    @State private var logDay: LogRequest?

    private var title: String {
        if from.day == 1 && from.month == through.month && from.days(to: through) > 7 {
            return "This month"
        }
        return from == through ? "Today" : "This week"
    }

    var body: some View {
        let totals = entries.totals
        let days = (0...max(0, from.days(to: through))).map { through.adding(days: -$0) }
        let total = totals.sum(from: from, through: through)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.system(size: 17))
                        .foregroundStyle(Theme.ink)
                        .frame(minHeight: 44)
                }
                Text(title)
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Theme.ink)
                Text("\(from.shortTitle) – \(through.shortTitle) · \(Format.amount(total)) logged")
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 4)
                Text("Days with nothing logged count as dry. Tap + to add a drink to any day.")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 14)

                Hairline().padding(.top, 18)
                ForEach(days, id: \.self) { day in
                    HStack {
                        Text("\(day.weekdayName), \(day.shortTitle)")
                            .font(.system(size: 16, weight: .light))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Text(totals[day] > 0 ? Format.amount(totals[day])
                             : SoberDays.isMarked(day, in: checks) ? "Sober day" : "Dry")
                            .font(.system(size: 15, weight: .light))
                            .foregroundStyle(totals[day] > 0 ? Theme.ink : Theme.muted)
                            .padding(.trailing, 14)
                        Button { logDay = LogRequest(day: day) } label: { PlusMark(size: 30) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Add a drink to \(day.longTitle)")
                    }
                    .frame(minHeight: 52)
                    Hairline()
                }
                habitQuestions
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
        }
        .background(Theme.paper.ignoresSafeArea())
        .sheet(item: $logDay) { request in LogView(initialDay: request.day) }
    }

    /// Rules the calendar can't show ("Water between drinks"): a yes, mostly or no for the night.
    @ViewBuilder private var habitQuestions: some View {
        let habits = PlanRecordStore.checkInRules(PlanRecordStore.current(records)?.plan)
        if !habits.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel(from == through ? "Your other rules today" : "Your other rules, \(through.shortTitle)")
                    .padding(.top, 28)
                ForEach(habits, id: \.self) { h in
                    let answer = checks.first { $0.dayKey == through.key && $0.rule == h.text }?.answer
                    VStack(alignment: .leading, spacing: 8) {
                        Text(h.text).font(.system(size: 16, weight: .light)).foregroundStyle(Theme.ink)
                        HStack(spacing: 8) {
                            ForEach(0..<3, id: \.self) { i in
                                let value = 2 - i
                                Chip(title: ["Yes", "Mostly", "No"][i], selected: answer == value) {
                                    PlanRecordStore.record(value, rule: h.text, day: through, existing: checks, context: context)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 12)
                    .overlay(alignment: .bottom) { Hairline() }
                }
            }
        }
    }
}
