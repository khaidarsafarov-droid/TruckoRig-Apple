import Foundation
import UserNotifications

/// Local notification at the first pickup. Android uses an alarm clock; iOS uses UserNotifications.
enum PickupAlarmCenter {
    static func identifier(for loadID: UUID) -> String {
        "pickup-\(loadID.uuidString)"
    }

    static func schedule(for load: Load) {
        let center = UNUserNotificationCenter.current()
        let identifier = identifier(for: load.id)
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        // Only an alarm the driver chose after saving the load (area 1 parity 10), and only while
        // that time is still ahead and the load is not cancelled. Saving never sets one silently.
        guard !load.isCancelled,
              let chosen = PickupAlarmStore.get(loadID: load.id),
              chosen.triggerAt.timeIntervalSinceNow > 1
        else { return }
        let when = chosen.triggerAt
        if UITestLaunch.suppressesSystemPrompts { return }
        Task {
            guard await authorized(center) else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "load.alarm.pickup.title")
            content.body = String(localized: "load.alarm.pickup.body \(load.tripId)")
            content.sound = .default
            // Time Sensitive needs the paid capability; the sideload build falls back to active.
            #if SIDELOAD
            content.interruptionLevel = .active
            #else
            content.interruptionLevel = .timeSensitive
            #endif
            // An absolute interval keeps the instant fixed when the phone changes time zone on the road.
            let interval = when.timeIntervalSinceNow
            guard interval > 1 else { return }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
    }

    /// Arms the alarm the driver picked in the offer dialog.
    static func choose(for load: Load, triggerAt: Date, pickup: Date) {
        PickupAlarmStore.put(PickupAlarmStore.Entry(triggerAt: triggerAt, pickup: pickup), loadID: load.id)
        schedule(for: load)
    }

    static func cancel(loadID: UUID) {
        PickupAlarmStore.remove(loadID: loadID)
        UNUserNotificationCenter.current().removePendingNotificationRequests(
            withIdentifiers: [identifier(for: loadID)]
        )
    }

    private static func authorized(_ center: UNUserNotificationCenter) async -> Bool {
        if UITestLaunch.suppressesSystemPrompts { return false }
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        default:
            return false
        }
    }
}
