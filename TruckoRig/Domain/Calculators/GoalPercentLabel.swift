import Foundation

/// Caption percent for the weekly goal (Android `WeeklyGoalCalculator.displayPercentLabel`).
///
/// Half-up, then at most 99 while the goal is not reached, so $14,999 of $15,000 paints as 99%
/// and never as 100%. Once the goal is reached, 100% and anything above it stay visible.
public enum GoalPercentLabel {
    public static let scale = 100.0
    public static let capBelowGoal = 99

    public static func display(rawPercent: Double) -> Int {
        guard rawPercent > 0 else { return 0 }
        let rounded = Int(rawPercent.rounded())
        let nonNegative = max(0, rounded)
        if rawPercent < scale {
            return min(nonNegative, capBelowGoal)
        }
        return nonNegative
    }

    /// `current` and `goal` are the same unit (dollars or cents). Zero when there is no goal
    /// or nothing earned yet.
    public static func display(current: Double, goal: Double) -> Int {
        guard goal > 0, current > 0 else { return 0 }
        return display(rawPercent: current / goal * scale)
    }
}
