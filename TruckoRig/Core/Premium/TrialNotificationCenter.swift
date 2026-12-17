import Foundation
import UserNotifications

enum TrialNotificationPermission: Equatable {
    case authorized
    case denied
    case notDetermined
}

/// One local notification per purchase, built with `UNCalendarNotificationTrigger`.
@MainActor
protocol TrialNotificationCenter: AnyObject {
    func authorization() async -> TrialNotificationPermission
    func requestAuthorization() async -> Bool
    func add(
        id: String,
        title: String,
        body: String,
        actionTitle: String,
        components: DateComponents
    ) async throws
    func remove(identifiers: [String])
}

enum TrialNotificationTrigger {
    /// Fires once, on the calendar components StoreKit's trial end minus the two-day lead.
    static func calendar(matching components: DateComponents) -> UNCalendarNotificationTrigger {
        UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
    }
}

enum PremiumReminder {
    static let categoryID = "truckorig.trial"

    static func notificationID(purchaseID: String) -> String {
        "truckorig.trial.\(purchaseID)"
    }
}

@MainActor
final class SystemTrialNotificationCenter: TrialNotificationCenter {
    private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    func authorization() async -> TrialNotificationPermission {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return .authorized
        case .denied:
            return .denied
        case .notDetermined:
            return .notDetermined
        @unknown default:
            return .denied
        }
    }

    func requestAuthorization() async -> Bool {
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        return granted
    }

    func add(
        id: String,
        title: String,
        body: String,
        actionTitle: String,
        components: DateComponents
    ) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = PremiumReminder.categoryID
        let action = UNNotificationAction(
            identifier: "manage",
            title: actionTitle,
            options: [.foreground]
        )
        let category = UNNotificationCategory(
            identifier: PremiumReminder.categoryID,
            actions: [action],
            intentIdentifiers: [],
            options: []
        )
        let existing = await center.notificationCategories()
        center.setNotificationCategories(existing.union([category]))
        let trigger = TrialNotificationTrigger.calendar(matching: components)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        try await center.add(request)
    }

    func remove(identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }
}

/// Routes taps on our local notifications: the trial reminder opens subscription management,
/// maintenance alerts run their action, and paycheck / diesel reminders and pickup alarms open
/// the matching screen.
final class TrialNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: () -> Void = {}
    var onMaintenance: (String, String) -> Void = { _, _ in }
    var onRoute: (NotificationTapRoute) -> Void = { _ in }
    var onGoal: () -> Void = {}

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let id = notification.request.identifier
        if id.hasPrefix("maint.") {
            let taskID = String(id.dropFirst("maint.".count))
            onMaintenance(UNNotificationDefaultActionIdentifier, taskID)
        }
        return [.banner, .sound, .badge, .list]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let id = response.notification.request.identifier
        if id.hasPrefix("truckorig.goalNudge.") {
            guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
            onGoal()
            return
        }
        if response.actionIdentifier == PickupAlarmCenter.snoozeAction {
            PickupAlarmCenter.snooze(identifier: id, userInfo: response.notification.request.content.userInfo)
            return
        }
        guard let route = NotificationTapRoute.route(for: id) else { return }
        switch route {
        case .trial:
            onOpen()
        case .maintenance(let taskID):
            onMaintenance(response.actionIdentifier, taskID)
        case .addPaycheck, .addDiesel, .load:
            // Dismissing the notification is not a tap: only the default action opens a screen.
            guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
            onRoute(route)
        }
    }
}
