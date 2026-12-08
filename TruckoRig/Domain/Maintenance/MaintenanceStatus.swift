import Foundation

/// How close a reminder is. Due stays red. Soon is the amber band before that.
public enum MaintenanceUrgency: String, Equatable, Sendable {
    case onTrack
    case soon
    case due
}

public enum MaintenanceStatus {
    /// About one to one and a half days of highway driving.
    public static let soonMiles: Double = 1_500
    /// A week of calendar lead time.
    public static let soonDays: Int64 = 7

    public static func urgency(for progress: MaintenanceProgress) -> MaintenanceUrgency {
        if progress.isDue { return .due }
        switch progress.task.reminderType {
        case .miles:
            if let left = progress.milesRemaining, left <= soonMiles { return .soon }
        case .date:
            if let days = progress.daysRemaining, days > 0, days <= soonDays { return .soon }
        }
        return .onTrack
    }
}
