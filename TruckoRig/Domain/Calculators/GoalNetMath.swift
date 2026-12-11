import Foundation

/// Header basis (Android `GoalViewMode`): gross, gross minus this week's diesel, or the week's
/// Est. Operating Net ("After all costs"). An unknown saved value reads as gross.
public enum GoalViewMode: String, Sendable, CaseIterable {
    case gross
    case afterDiesel
    case afterAllCosts

    public init(saved: String?) {
        self = saved.flatMap(GoalViewMode.init(rawValue:)) ?? .gross
    }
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
        withEarned(progress, earned: progress.currentGross - max(0, weekDiesel))
    }

    /// "After all costs": the earned side is the week's Est. Operating Net (FinanceMetrics).
    public static func afterAllCosts(_ progress: WeeklyGoalProgress, weekNet: Double) -> WeeklyGoalProgress {
        withEarned(progress, earned: weekNet)
    }

    /// Re-bases the header on `earned`. The goal amount stays as entered.
    public static func withEarned(_ progress: WeeklyGoalProgress, earned: Double) -> WeeklyGoalProgress {
        var out = progress
        let net = earned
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
    /// After-diesel and after-all-costs modes: fixed costs must be covered by the earned side.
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
