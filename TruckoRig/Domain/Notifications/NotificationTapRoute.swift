import Foundation

/// Where a tap on one of our local notifications should land.
///
/// Matches Android `NotificationTapRouter`: a missing-week paycheck reminder opens the paycheck
/// editor, a missing-week diesel reminder opens the diesel editor, and a pickup alarm opens the
/// load. Opening a screen never writes data; unknown identifiers do nothing.
public enum NotificationTapRoute: Equatable, Sendable {
    case trial
    case maintenance(taskID: String)
    case addPaycheck
    case addDiesel
    case load(UUID)

    public static let trialPrefix = "truckorig.trial."
    public static let maintenancePrefix = "maint."
    public static let pickupPrefix = "pickup-"

    public static func route(for identifier: String) -> NotificationTapRoute? {
        if identifier.hasPrefix(trialPrefix) { return .trial }
        if identifier.hasPrefix(maintenancePrefix) {
            let taskID = String(identifier.dropFirst(maintenancePrefix.count))
            return taskID.isEmpty ? nil : .maintenance(taskID: taskID)
        }
        if identifier.hasPrefix(pickupPrefix) {
            let raw = String(identifier.dropFirst(pickupPrefix.count))
            return UUID(uuidString: raw).map(NotificationTapRoute.load)
        }
        switch identifier {
        case SmartNotificationCopy.paycheckIdentifier: return .addPaycheck
        case SmartNotificationCopy.dieselIdentifier: return .addDiesel
        default: return nil
        }
    }
}
