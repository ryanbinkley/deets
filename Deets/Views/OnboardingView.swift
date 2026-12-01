import SwiftUI
import SwiftData
import DeetsCore

/// First launch: the year's plan, then bedtime check-ins.
struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var plans: [YearPlan]
    @AppStorage("onboarded") private var onboarded = false
    @AppStorage("checkInFrequency") private var frequencyRaw = CheckInFrequency.none.rawValue
    @AppStorage("bedtimeMinutes") private var bedtimeMinutes = Bedtime.defaultMinutes

    @State private var step = 0
    @State private var planText = ""
    @State private var frequency: CheckInFrequency = .nightly
    @State private var bedtime = Bedtime.date(Bedtime.defaultMinutes)
    @FocusState private var planFocused: Bool

    private var year: Int { AppClock.today.year }
    private var planValue: Double? { Double(planText.replacingOccurrences(of: ",", with: "")) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Deets").font(.system(size: 17, weight: .semibold))
                Spacer()
                Text("\(step + 1) of 2").font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
            }
            .frame(minHeight: 44)

            if step == 0 { planStep } else { checkInStep }

            Spacer(minLength: 24)
            Button(action: next) {
                Text(step == 0 ? "Next" : "Start")
                    .font(.system(size: 17))
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(Theme.paper)
                    .background(Capsule().fill(Theme.ink))
            }
            .buttonStyle(.plain)
            .disabled(step == 0 && (planValue ?? 0) <= 0)
            .opacity(step == 0 && (planValue ?? 0) <= 0 ? 0.4 : 1)
            .padding(.bottom, 12)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 24)
        .background(Theme.paper.ignoresSafeArea())
        .onAppear {
            planText = Format.plain(PlanStore.amount(for: year, in: plans).rounded())
            bedtime = Bedtime.date(bedtimeMinutes)
        }
    }

    private var planStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Your plan for \(String(year))")
                .font(.system(size: 34, weight: .light))
                .padding(.top, 28)
            Text("How many standard drinks do you plan on for the year? One standard drink is 10 g of pure alcohol (WHO). A 6 oz glass of wine at 13% is about 1.8.")
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Theme.muted)
                .lineSpacing(3)
                .padding(.top, 12)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                TextField("250", text: $planText)
                    .font(.system(size: 72, weight: .ultraLight))
                    .keyboardType(.numberPad)
                    .focused($planFocused)
                    .fixedSize()
                Text("standard drinks").font(.system(size: 17, weight: .light)).foregroundStyle(Theme.muted)
            }
            .padding(.top, 28)
            Hairline()
            if let plan = planValue, plan > 0 {
                Text("About \(String(format: "%.1f", plan * 7 / Double(Day.daysInYear(year)))) a week. The WHO low-risk level is about \(Format.whole(WHO.annualLowRisk(year))) a year (10 a week).")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 10)
            }
            Text("You can change it any time in Settings.")
                .font(.system(size: 13, weight: .light))
                .foregroundStyle(Theme.muted)
                .padding(.top, 6)
        }
    }

    private var checkInStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Check-ins")
                .font(.system(size: 34, weight: .light))
                .padding(.top, 28)
            Text("Want a nudge at bedtime to log what you drank? Days with nothing logged count as dry, so a quick check keeps your numbers honest.")
                .font(.system(size: 15, weight: .light))
                .foregroundStyle(Theme.muted)
                .lineSpacing(3)
                .padding(.top, 12)
            VStack(spacing: 0) {
                Hairline()
                ForEach([CheckInFrequency.nightly, .weekly, .monthly, .none], id: \.self) { option in
                    Button { frequency = option } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title).font(.system(size: 17, weight: .light)).foregroundStyle(Theme.ink)
                                Text(option.detail).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Circle()
                                .strokeBorder(frequency == option ? Theme.ink : Theme.line, lineWidth: 1.5)
                                .background(Circle().fill(frequency == option ? Theme.accent : Color.clear).padding(5))
                                .frame(width: 22, height: 22)
                        }
                        .frame(minHeight: 58)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(option.title), \(option.detail)")
                    .accessibilityAddTraits(frequency == option ? .isSelected : [])
                    Hairline()
                }
            }
            .padding(.top, 24)
            if frequency != .none {
                HStack {
                    Text("Bedtime").font(.system(size: 17, weight: .light))
                    Spacer()
                    DatePicker("Bedtime", selection: $bedtime, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }
                .frame(minHeight: 58)
                .overlay(alignment: .bottom) { Hairline() }
            }
        }
    }

    private func next() {
        if step == 0 {
            if let plan = planValue, plan > 0 {
                PlanStore.set(plan, for: year, in: plans, context: context)
            }
            planFocused = false
            withAnimation(.easeOut(duration: 0.2)) { step = 1 }
            return
        }
        bedtimeMinutes = Bedtime.minutes(bedtime)
        let chosen = frequency
        Task { @MainActor in
            if chosen != .none, await CheckIns.requestPermission() {
                frequencyRaw = chosen.rawValue
            } else {
                frequencyRaw = CheckInFrequency.none.rawValue
            }
            onboarded = true
            dismiss()
        }
    }
}
