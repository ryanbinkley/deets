import SwiftUI
import SwiftData
import DeetsCore

/// First launch (and "Make a plan" later): a few questions, what we heard, then a plan.
struct FirstLaunchView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("onboarded") private var onboarded = false
    @State private var model: FirstLaunchModel

    init(includeCheckIns: Bool) {
        _model = State(initialValue: FirstLaunchModel(today: AppClock.today, includeCheckIns: includeCheckIns))
    }

    /// Adjusting the plan they have: opens on its adjuster, and Back leads to choosing another kind.
    init(editing plan: DrinkingPlan, answers: Answers) {
        _model = State(initialValue: FirstLaunchModel(today: AppClock.today, editing: plan, answers: answers))
    }

    var body: some View {
        VStack(spacing: 0) {
            FlowHeader(progress: model.progress, onBack: model.canGoBack ? { model.back() } : nil,
                       onClose: onboarded ? { dismiss() } : nil)
                .padding(.horizontal, 24)
            screen
                .id(model.step)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 14)), removal: .opacity))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .foregroundStyle(Theme.ink)
        .background(Theme.paper.ignoresSafeArea())
        .animation(.easeOut(duration: 0.35), value: model.step)
    }

    @ViewBuilder private var screen: some View {
        switch model.step {
        case .drink: StandardDrinkScreen(model: model)
        case .ask(let i): QuestionScreen(model: model, index: i)
        case .heard: HeardScreen(model: model)
        case .pastData: PastDataScreen(model: model)
        case .safety: SafetyScreen(model: model)
        case .safetyInfo: SafetyInfoScreen(model: model)
        case .approach: ApproachScreen(model: model)
        case .planType: PlanTypeScreen(model: model)
        case .planSummary: PlanSummaryScreen(model: model, onNext: { model.go(.planAdjust) })
        case .planAdjust: PlanAdjustScreen(model: model, onStart: finish)
        case .rulesSummary: PlanSummaryScreen(model: model, onNext: {
            if !model.rulesChange.isEmpty { model.addRule(model.rulesChange) }
            model.rulesChange = ""
            model.go(.rulesAdjust)
        })
        case .rulesAdjust: RulesAdjustScreen(model: model, onStart: finish)
        case .steadyAdjust: SteadyAdjustScreen(model: model, onStart: finish)
        case .checkIns: CheckInSetupScreen(onDone: { onboarded = true; dismiss() })
        }
    }

    /// Saves the plan, then asks about check-ins on a first launch.
    private func finish() {
        let plan: DrinkingPlan?
        switch model.step {
        case .rulesAdjust: plan = model.rules.map { .rules($0) }
        case .steadyAdjust: plan = model.steady.map { .steady($0) }
        default: plan = model.staged.map { .steps($0) }
        }
        if let plan {
            PlanRecordStore.save(plan, want: model.want, answers: model.answers, context: context)
        }
        if Testing.shares && !model.editing {
            TesterUploads.enqueue(model.log(chosen: plan))
            Task { await TesterUploads.shared.flush() }
        }
        if model.includeCheckIns {
            model.go(.checkIns)
        } else {
            onboarded = true
            dismiss()
        }
    }
}

/// Back, a thin progress bar in the accent, and Close when they've been through it before.
struct FlowHeader: View {
    let progress: Double
    let onBack: (() -> Void)?
    let onClose: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            Button { onBack?() } label: {
                Image(systemName: "chevron.left").font(.system(size: 18, weight: .light))
                    .frame(width: 44, height: 44, alignment: .leading)
            }
            .buttonStyle(.plain)
            .opacity(onBack == nil ? 0 : 1)
            .disabled(onBack == nil)
            .accessibilityLabel("Back")
            .accessibilityHidden(onBack == nil)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.line).frame(height: 2)
                    Rectangle().fill(Theme.accent).frame(width: geo.size.width * progress, height: 2)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 44)
            .accessibilityHidden(true)
            Button { onClose?() } label: {
                Text("Close").font(.system(size: 15, weight: .light)).foregroundStyle(Theme.muted)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            }
            .buttonStyle(.plain)
            .opacity(onClose == nil ? 0 : 1)
            .disabled(onClose == nil)
            .accessibilityHidden(onClose == nil)
        }
        .animation(.easeOut(duration: 0.5), value: progress)
    }
}

/// The black pill at the bottom of each screen.
struct PrimaryButton: View {
    let title: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17))
                .frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(Theme.paper)
                .background(Capsule().fill(Theme.ink))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

/// An outlined pill.
struct SecondaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17))
                .frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(Theme.ink)
                .overlay(Capsule().stroke(Theme.ink, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// − value + with round outlined 44pt buttons that grey out when they can't change anything.
struct GoalStepper: View {
    let value: String
    let canLess: Bool
    let canMore: Bool
    let less: () -> Void
    let more: () -> Void
    let lessLabel: String
    let moreLabel: String

    var body: some View {
        HStack(spacing: 10) {
            round("minus", lessLabel, canLess, less)
            Text(value)
                .font(.system(size: 28, weight: .ultraLight))
                .frame(minWidth: 56)
                .contentTransition(.numericText())
            round("plus", moreLabel, canMore, more)
        }
    }

    private func round(_ symbol: String, _ label: String, _ enabled: Bool, _ action: @escaping () -> Void) -> some View {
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
}

/// A title-sized question or heading with a small grey label above.
struct ScreenTitle: View {
    let label: String
    let title: String
    var detail: String? = nil
    var note: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionLabel(label)
                Spacer()
                if let note { Text(note).font(.system(size: 13, weight: .light)).foregroundStyle(Theme.muted) }
            }
            Text(title)
                .font(.system(size: 30, weight: .light))
                .tracking(-0.4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            if let detail {
                Text(detail)
                    .font(.system(size: 15, weight: .light))
                    .foregroundStyle(Theme.muted)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
