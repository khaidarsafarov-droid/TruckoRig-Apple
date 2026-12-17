import Foundation
import UserNotifications

/// Local notification at the first pickup. Android uses an alarm clock; iOS uses UserNotifications.
enum PickupAlarmCenter {
    static let categoryID = "pickup.alarm"
    static let snoozeAction = "pickup.alarm.snooze"
    static let snoozeInterval: TimeInterval = 15 * 60
    static let pickupKey = "pickupAt"
    static let zoneKey = "pickupZone"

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
        let zone = pickupZone(of: load)
        Task {
            guard await authorized(center) else { return }
            await registerCategory()
            let content = UNMutableNotificationContent()
            content.title = String(localized: "load.alarm.pickup.title")
            // The text and Snooze name the pickup itself, not the chosen alarm time (which is earlier).
            content.body = bodyText(tripId: load.tripId, pickup: chosen.pickup, zoneAbbreviation: zone)
            content.sound = .default
            content.categoryIdentifier = categoryID
            content.userInfo = [
                "loadID": load.id.uuidString,
                "tripId": load.tripId,
                pickupKey: chosen.pickup.timeIntervalSince1970,
                zoneKey: zone ?? "",
            ]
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

    /// "Snooze 15 min" (7.19): ring again in 15 minutes, only while the pickup is more than 15 minutes away.
    static func snooze(identifier: String, userInfo: [AnyHashable: Any], now: Date = Date()) {
        guard identifier.hasPrefix("pickup-"),
              let pickupSeconds = userInfo[pickupKey] as? Double
        else { return }
        let pickup = Date(timeIntervalSince1970: pickupSeconds)
        guard pickup.timeIntervalSince(now) > snoozeInterval else { return }
        if UITestLaunch.suppressesSystemPrompts { return }
        let tripId = userInfo["tripId"] as? String ?? ""
        let zone = (userInfo[zoneKey] as? String).flatMap { $0.isEmpty ? nil : $0 }
        // Keep the chosen alarm in step, so a later edit or document attach re-arms the snoozed time.
        if let loadID = identifier.split(separator: "-", maxSplits: 1).last.flatMap({ UUID(uuidString: String($0)) }),
           let chosen = PickupAlarmStore.get(loadID: loadID) {
            PickupAlarmStore.put(
                PickupAlarmStore.Entry(triggerAt: now.addingTimeInterval(snoozeInterval), pickup: chosen.pickup),
                loadID: loadID
            )
        }
        Task {
            let center = UNUserNotificationCenter.current()
            guard await authorized(center) else { return }
            let content = UNMutableNotificationContent()
            content.title = String(localized: "load.alarm.pickup.title")
            content.body = bodyText(tripId: tripId, pickup: pickup, zoneAbbreviation: zone)
            content.sound = .default
            content.categoryIdentifier = categoryID
            content.userInfo = userInfo
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: snoozeInterval, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
    }

    static func registerCategory() async {
        let snooze = UNNotificationAction(
            identifier: snoozeAction,
            title: String(localized: "load.alarm.snooze15"),
            options: []
        )
        let category = UNNotificationCategory(
            identifier: categoryID,
            actions: [snooze],
            intentIdentifiers: [],
            options: []
        )
        let center = UNUserNotificationCenter.current()
        let existing = await center.notificationCategories()
        center.setNotificationCategories(existing.union([category]))
    }

    /// The abbreviation printed on the earliest pickup stop, if any.
    static func pickupZone(of load: Load) -> String? {
        let pickups = (load.stops ?? []).filter { $0.type == .pickup }
        let first = pickups.min { ($0.scheduledTime ?? .distantFuture) < ($1.scheduledTime ?? .distantFuture) }
        let zone = first?.timezone?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return zone.isEmpty ? nil : zone
    }

    /// Android "Load X — starts <time zone>" (7.18). When the pickup's printed zone differs from the
    /// phone's, the phone's local time follows in brackets: "8:00 AM EST (7:00 AM local)".
    static func bodyText(
        tripId: String,
        pickup: Date,
        zoneAbbreviation: String?,
        deviceZone: TimeZone = .current
    ) -> String {
        let label = pickupLabel(pickup, zoneAbbreviation: zoneAbbreviation, deviceZone: deviceZone)
        let trip = tripId.trimmingCharacters(in: .whitespacesAndNewlines)
        if trip.isEmpty { return String(localized: "load.alarm.pickup.bodyNoTrip \(label)") }
        return String(localized: "load.alarm.pickup.bodyStart \(trip) \(label)")
    }

    static func pickupLabel(_ pickup: Date, zoneAbbreviation: String?, deviceZone: TimeZone = .current) -> String {
        let printed = zoneAbbreviation.flatMap { RelayTimeParser().timeZone(forAbbreviation: $0) }
        let zone = printed ?? deviceZone
        let zoneName = zoneAbbreviation?.uppercased() ?? zone.abbreviation(for: pickup) ?? ""
        let pickupText = (clock(pickup, in: zone) + " " + zoneName).trimmingCharacters(in: .whitespaces)
        guard let printed, printed.secondsFromGMT(for: pickup) != deviceZone.secondsFromGMT(for: pickup) else {
            return pickupText
        }
        let local = clock(pickup, in: deviceZone) + " " + String(localized: "load.alarm.local")
        return pickupText + " (" + local + ")"
    }

    private static func clock(_ date: Date, in zone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = zone
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        return formatter.string(from: date)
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
