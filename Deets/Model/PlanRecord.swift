import Foundation
import SwiftData
import DeetsCore

/// The plan made at first launch (or rebuilt from Settings). The newest one is in effect.
/// The plan itself is stored as JSON so it can grow without schema changes; it syncs through iCloud.
@Model
final class PlanRecord {
    /// "steps", "rules" or "steady".
    var kindRaw: String = "steps"
    var planData: Data = Data()
    /// "You want to sleep better…", shown back to them on Today and in check-ins.
    var want: String = ""
    var answersData: Data = Data()
    var createdAt: Date = Date()

    init(plan: DrinkingPlan, want: String, answers: Answers) {
        self.planData = (try? JSONEncoder().encode(plan)) ?? Data()
        self.kindRaw = PlanRecord.kind(of: plan)
        self.want = want
        self.answersData = (try? JSONEncoder().encode(answers)) ?? Data()
        self.createdAt = .now
    }

    var plan: DrinkingPlan? { try? JSONDecoder().decode(DrinkingPlan.self, from: planData) }
    var answers: Answers { (try? JSONDecoder().decode(Answers.self, from: answersData)) ?? Answers() }

    func set(_ plan: DrinkingPlan) {
        planData = (try? JSONEncoder().encode(plan)) ?? Data()
        kindRaw = PlanRecord.kind(of: plan)
    }

    static func kind(of plan: DrinkingPlan) -> String {
        switch plan {
        case .steps: return "steps"
        case .rules: return "rules"
        case .steady: return "steady"
        }
    }
}

/// An answer to a rule the calendar can't show ("water between drinks"), from the bedtime check-in.
@Model
final class RuleCheck {
    var dayKey: String = ""
    var rule: String = ""
    /// 0 no, 1 mostly, 2 yes.
    var answer: Int = 0
    var updatedAt: Date = Date()

    init(day: Day, rule: String, answer: Int) {
        self.dayKey = day.key
        self.rule = rule
        self.answer = answer
        self.updatedAt = .now
    }
}

extension DrinkingPlan {
    var kindTitle: String {
        switch self {
        case .steps: return "Step by step"
        case .rules: return "Clear rules"
        case .steady: return "Maintain"
        }
    }
}

enum PlanRecordStore {
    /// The plan in effect: the newest record that decodes.
    static func current(_ records: [PlanRecord]) -> (record: PlanRecord, plan: DrinkingPlan)? {
        for r in records.sorted(by: { $0.createdAt > $1.createdAt }) {
            if let p = r.plan { return (r, p) }
        }
        return nil
    }

    @MainActor
    static func save(_ plan: DrinkingPlan, want: String, answers: Answers, context: ModelContext) {
        context.insert(PlanRecord(plan: plan, want: want, answers: answers))
        try? context.save()
    }

    /// The habit rules asked about at bedtime, from the plan in effect.
    static func checkInRules(_ plan: DrinkingPlan?) -> [HabitRule] {
        guard case .rules(let r) = plan else { return [] }
        return r.habits.filter { $0.tracking == .checkIn }
    }

    @MainActor
    static func record(_ answer: Int, rule: String, day: Day, existing: [RuleCheck], context: ModelContext) {
        if let c = existing.first(where: { $0.dayKey == day.key && $0.rule == rule }) {
            c.answer = answer
            c.updatedAt = .now
        } else {
            context.insert(RuleCheck(day: day, rule: rule, answer: answer))
        }
        try? context.save()
    }

    /// "9 of 12 nights": nights answered yes (mostly counts as half, rounded down) of nights answered.
    static func kept(_ rule: String, in checks: [RuleCheck]) -> (kept: Int, of: Int) {
        let mine = checks.filter { $0.rule == rule }
        let score = mine.reduce(0) { $0 + $1.answer }
        return (score / 2, mine.count)
    }
}

/// Days marked dry from Log a drink. Days with nothing logged count as dry either way; the mark
/// says they checked, and it shows on Today ("· Dry day"), in History and in check-ins ("Dry ✓").
///
/// A mark is a `RuleCheck` (rule `DryDayMarks.rule`, answer 2), so it syncs through iCloud without a
/// new record type. No habit rule can have that text, and habit counts only look at their own rule.
enum DryDayMarks {
    static let rule = "deets.dry-day"

    static func isMarked(_ day: Day, in checks: [RuleCheck]) -> Bool {
        checks.contains { $0.dayKey == day.key && $0.rule == rule && $0.answer > 0 }
    }

    @MainActor
    static func mark(_ day: Day, existing: [RuleCheck], context: ModelContext) {
        PlanRecordStore.record(2, rule: rule, day: day, existing: existing, context: context)
    }

    /// Takes every mark off the day (two devices can each have marked it).
    @MainActor
    static func unmark(_ day: Day, existing: [RuleCheck], context: ModelContext) {
        let marks = existing.filter { $0.dayKey == day.key && $0.rule == rule }
        guard !marks.isEmpty else { return }
        for m in marks { context.delete(m) }
        try? context.save()
    }
}
