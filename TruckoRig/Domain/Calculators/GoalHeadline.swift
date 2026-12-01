import Foundation

/// Header verdict next to the "% of goal" caption (Android `GoalVerdictKind`).
public enum GoalVerdictKind: String, Sendable {
    case none
    case met
    case ahead
    case behind
    case onPace
}

public struct GoalVerdict: Equatable, Sendable {
    public var kind: GoalVerdictKind
    /// Dollars ahead, behind or over the goal; zero for `none` and `onPace`.
    public var amount: Double

    public init(kind: GoalVerdictKind, amount: Double = 0) {
        self.kind = kind
        self.amount = amount
    }
}

/// Pure numbers for the goal header (Gemini Goal review, P1; Android `GoalHeadline`): the verdict
/// against the schedule marker, the surplus over the goal and the average pace once it is met.
public enum GoalHeadline {
    /// Within this band the header says "right on pace" instead of ±$12.
    static let onPaceBand: Double = 50

    public static func verdict(_ progress: WeeklyGoalProgress) -> GoalVerdict {
        let diff = progress.currentGross - progress.expectedGrossByNow
        if progress.targetAmount <= 0 { return GoalVerdict(kind: .none) }
        if progress.currentGross >= progress.targetAmount { return GoalVerdict(kind: .met, amount: overGoal(progress)) }
        if abs(diff) < onPaceBand { return GoalVerdict(kind: .onPace) }
        return diff > 0 ? GoalVerdict(kind: .ahead, amount: diff) : GoalVerdict(kind: .behind, amount: -diff)
    }

    public static func isGoalMet(_ progress: WeeklyGoalProgress) -> Bool {
        progress.targetAmount > 0 && progress.currentGross >= progress.targetAmount
    }

    /// Never negative.
    public static func overGoal(_ progress: WeeklyGoalProgress) -> Double {
        max(0, progress.currentGross - progress.targetAmount)
    }

    /// Week gross ÷ calendar days so far (at least one).
    public static func averagePerDay(_ progress: WeeklyGoalProgress) -> Double {
        progress.currentGross / Double(max(1, progress.daysActiveCalendar))
    }

    /// Gross per loaded mile, or nil without miles.
    public static func ratePerMile(gross: Double, miles: Double) -> Double? {
        miles > 0 ? gross / miles : nil
    }

    /// `$12K`, `$12.5K`, `$13,250` for odd amounts.
    public static func compactGoal(_ amount: Double) -> String {
        let whole = Int(amount.rounded())
        if whole % 1_000 == 0 { return "$\(whole / 1_000)K" }
        if whole % 100 == 0 { return "$\(whole / 1_000).\((whole % 1_000) / 100)K" }
        return USMoneyFormat.currency(Double(whole))
    }
}
