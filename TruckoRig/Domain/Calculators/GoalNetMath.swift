import Foundation

/// Header basis: gross, or gross minus this week's diesel (Android `GoalViewMode`).
public enum GoalViewMode: String, Sendable, CaseIterable {
    case gross
    case afterDiesel
}

/// Weekly breakeven mark on the header.
public struct GoalBreakeven: Equatable, Sendable {
    /// Amount on the current basis that covers fixed truck costs (and diesel in gross mode).
    public var threshold: Double
    public var reached: Bool
    /// Still needed to reach `threshold`; zero once reached.
    public var left: Double
}

/// "After diesel" view and weekly breakeven (Gemini Goal review, larger idea #1; Android #574).
/// The goal amount stays as entered; only the earned side changes basis.
public enum GoalNetMath {
    public static func afterDiesel(_ progress: WeeklyGoalProgress, weekDiesel: Double) -> WeeklyGoalProgress {
        var out = progress
        let net = progress.currentGross - max(0, weekDiesel)
        let target = progress.targetAmount
        let met = target > 0 && net >= target
        // Zero gross-basis pace means a past week, unless the gross goal was already met.
        let livePace = progress.dailyTargetNeeded > 0 || progress.paceStatus == .goalMet
        out.currentGross = net
        out.progressPercent = target > 0 ? max(0, net / target * 100) : 0
        out.remainingAmount = max(0, target - net)
        if livePace {
            out.dailyTargetNeeded = GoalMoneyMath.dailyTarget(
                goal: target,
                totalGross: net,
                daysRemaining: progress.daysRemainingInWeek
            )
        }
        if met {
            out.paceStatus = .goalMet
        } else if progress.paceStatus == .goalMet {
            out.paceStatus = .behind
        }
        return out
    }

    /// Nil without fixed costs. Gross mode: fixed + diesel must be covered by gross.
    /// After-diesel mode: fixed costs must be covered by gross − diesel.
    public static func breakeven(
        earned: Double,
        fixedCosts: Double,
        weekDiesel: Double,
        mode: GoalViewMode
    ) -> GoalBreakeven? {
        guard fixedCosts > 0 else { return nil }
        let threshold = mode == .gross ? fixedCosts + max(0, weekDiesel) : fixedCosts
        return GoalBreakeven(threshold: threshold, reached: earned >= threshold, left: max(0, threshold - earned))
    }
}
