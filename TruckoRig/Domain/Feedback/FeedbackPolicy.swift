import Foundation

/// App events that give sound or haptic feedback (mirrors Android `FeedbackManager`).
public enum FeedbackEvent: Sendable, CaseIterable {
    case loadAdded
    case goalReached
    case swipeAction
    case navSelect
    case deleteGesture
}

public enum FeedbackSound: Equatable, Sendable {
    case loadAdded
    case goalReached
}

public enum FeedbackHaptic: Equatable, Sendable {
    case tick
    case confirm
    case goalReached
}

/// Which sound and haptic an event plays, given the two Settings switches.
public enum FeedbackPolicy {

    public static func sound(for event: FeedbackEvent, soundEnabled: Bool) -> FeedbackSound? {
        guard soundEnabled else { return nil }
        switch event {
        case .loadAdded: return .loadAdded
        case .goalReached: return .goalReached
        case .swipeAction, .navSelect, .deleteGesture: return nil
        }
    }

    public static func haptic(for event: FeedbackEvent, vibrationEnabled: Bool) -> FeedbackHaptic? {
        guard vibrationEnabled else { return nil }
        switch event {
        case .loadAdded, .swipeAction, .navSelect: return .tick
        case .deleteGesture: return .confirm
        case .goalReached: return .goalReached
        }
    }

    /// One celebration per week and goal amount (Android `GoalCelebrationStore`).
    public static func celebrationKey(weekNumber: Int, year: Int, goalAmount: Double) -> String {
        "goal_celebrated_\(year)_\(weekNumber)_\(Int((goalAmount * 100).rounded()))"
    }
}
