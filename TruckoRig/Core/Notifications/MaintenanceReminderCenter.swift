import Foundation
import UserNotifications

/// Hands Android's 24-hour reminder plan to `UNUserNotificationCenter`.
///
/// There is no WorkManager on iOS. The first evaluation anchors `lastRun` and schedules a
/// notification for 24 hours later. A fire time inside quiet hours moves to the exclusive end
/// of that window, including a window that crosses midnight. `start == end` quiets every hour
/// and is not scheduled. `notifiedAt` and the missing-week key are recorded when the request is
/// accepted by the system, so a closed app still delivers it once.
@MainActor
enum MaintenanceReminderCenter {

    static func sync(_ appState: AppState, now: Date = Date()) async {
        let smartRequest = request(appState, now: now)
        let decision = SmartNotificationEngine.evaluate(smartRequest)
        let center = UNUserNotificationCenter.current()
        // A last-week reminder already handed to the system stays pending until the driver logs the
        // week (or turns the reminder off), so reopening the app does not cancel it (GB-138 7.3).
        center.removePendingNotificationRequests(
            withIdentifiers: SmartNotificationEngine.cancelIdentifiers(decision: decision, request: smartRequest)
        )
        guard !decision.notifications.isEmpty else {
            if let last = decision.lastRunAt {
                appState.settings.smartNotificationLastRun = last
            }
            // Maintenance alerts are planned on their own and must not depend on last-week
            // reminders being due (GB-138 7.2).
            await MaintenanceAlertPoster.post(appState, now: now)
            return
        }
        guard await authorized(center) else { return }

        let calendar = appState.settings.truckingWeek.calendar
        for note in decision.notifications {
            let content = UNMutableNotificationContent()
            content.title = note.title
            content.body = note.body
            content.sound = .default
            content.threadIdentifier = note.channel
            let request = UNNotificationRequest(
                identifier: note.identifier,
                content: content,
                trigger: trigger(for: note.fireAt, now: now, calendar: calendar)
            )
            do {
                try await center.add(request)
            } catch {
                AppLog.persistence.error("Could not schedule a reminder")
                return
            }
        }
        if let last = decision.lastRunAt {
            appState.settings.smartNotificationLastRun = last
        }
        if decision.recordMissingWeek {
            let previous = appState.settings.truckingWeek.previousWeek(now: now)
            appState.settings.missingNotifiedWeek = "\(previous.year)-W\(previous.weekNumber)"
        }
        if !decision.markNotifiedIDs.isEmpty {
            markNotified(decision.markNotifiedIDs, in: appState, now: now)
        }
        await MaintenanceAlertPoster.post(appState, now: now)
    }

    static func decide(_ appState: AppState, now: Date = Date()) -> SmartNotificationDecision {
        SmartNotificationEngine.evaluate(request(appState, now: now))
    }

    static func request(_ appState: AppState, now: Date = Date()) -> SmartNotificationRequest {
        let settings = appState.settings
        let week = settings.truckingWeek
        let previous = week.previousWeek(now: now)
        let dieselWeek = settings.dieselWeek
        let weekKey = "\(previous.year)-W\(previous.weekNumber)"
        return SmartNotificationRequest(
            now: now,
            calendar: week.calendar,
            lastRunAt: settings.smartNotificationLastRun,
            quietEnabled: settings.quietHoursEnabled,
            quietStartMinutes: settings.quietStartMinutes,
            quietEndMinutes: settings.quietEndMinutes,
            allowMissingWeek: settings.notifyMissingWeek,
            allowMaintenance: settings.notifyMaintenance,
            // A week marked "Off duty" on the paycheck screen needs no reminder either.
            hasPaycheckForLastWeek: appState.catalog.paychecks.contains {
                $0.weekNumber == previous.weekNumber && $0.year == previous.year
            } || settings.paycheckOffDutyWeeks.contains(PaycheckOffDuty.key(for: previous, trucking: week) ?? ""),
            // Diesel has its own week start (GB-138 7.15), like Android.
            dieselEntriesLastWeek: dieselCount(
                in: dieselWeek.previousWeek(now: now),
                week: dieselWeek,
                fills: appState.catalog.diesel
            ),
            alreadyNotifiedMissingWeek: settings.missingNotifiedWeek == weekKey,
            missingWeekNumber: previous.weekNumber,
            maintenanceDue: [],
            russian: prefersRussian(settings.language),
            french: prefersFrench(settings.language)
        )
    }

    /// iOS diesel rows have no week number, so the purchase date is tested against the same
    /// reporting week as paychecks.
    static func dieselCount(in weekRef: WeekRef, week: TruckingWeek, fills: [Diesel]) -> Int {
        guard let start = week.startDate(of: weekRef), let end = week.endDate(of: weekRef) else { return 0 }
        let endExclusive = week.calendar.date(byAdding: .day, value: 1, to: end) ?? end
        return fills.filter { $0.date >= start && $0.date < endExclusive }.count
    }

    static func prefersRussian(_ language: AppLanguage) -> Bool {
        switch language {
        case .russian: return true
        case .english, .french, .spanish: return false
        case .system:
            return Locale.preferredLanguages.first?.hasPrefix("ru") == true
        }
    }

    static func prefersFrench(_ language: AppLanguage) -> Bool {
        switch language {
        case .french: return true
        case .russian, .english, .spanish: return false
        case .system:
            return Locale.preferredLanguages.first?.hasPrefix("fr") == true
        }
    }

    private static func authorized(_ center: UNUserNotificationCenter) async -> Bool {
        // Unit-test and UI-test launches must not be covered by the notification prompt.
        if UITestLaunch.suppressesSystemPrompts { return false }
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        default:
            return false
        }
    }

    private static func trigger(for fireAt: Date, now: Date, calendar: Calendar) -> UNNotificationTrigger? {
        if fireAt.timeIntervalSince(now) <= 1 { return nil }
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireAt)
        return UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
    }

    /// Records that a maintenance alert was handed to the system.
    static func markNotified(_ ids: [String], in appState: AppState, now: Date = Date()) {
        let millis = Int64(now.timeIntervalSince1970 * 1000)
        for id in ids {
            guard var task = appState.catalog.maintenance.first(where: { $0.id == id }) else { continue }
            // An alert-sent marker is bookkeeping, not an edit: updatedAt and the journal stamp stay,
            // so it does not count as a journal change (GB-138 5.4).
            task.notifiedAt = millis
            do {
                try appState.persistence.database.bookkeeping { try appState.persistence.database.save(task) }
            } catch {
                appState.noteJournalFailure(error)
            }
        }
        appState.reloadJournal(.maintenance)
    }

    /// Drops the "already alerted" stamp when a mileage interval is no longer due.
    static func clearNotified(_ ids: [String], in appState: AppState, now: Date = Date()) {
        guard !ids.isEmpty else { return }
        _ = now
        for id in ids {
            guard var task = appState.catalog.maintenance.first(where: { $0.id == id }) else { continue }
            task.notifiedAt = nil
            do {
                try appState.persistence.database.bookkeeping { try appState.persistence.database.save(task) }
            } catch {
                appState.noteJournalFailure(error)
            }
        }
        appState.reloadJournal(.maintenance)
    }

    /// The notification's Snooze: delivers the same alert again tomorrow. Quiet hours still shift the
    /// fire time. (The card's ⋯ Snooze moves the target instead, see `MaintenanceSnooze`.)
    static func snooze(taskID: String, in appState: AppState, now: Date = Date()) {
        guard var task = appState.catalog.maintenance.first(where: { $0.id == taskID }) else { return }
        let millis = Int64(now.timeIntervalSince1970 * 1000)
        task.notifiedAt = nil
        task.updatedAt = millis
        do {
            try appState.persistence.database.save(task)
        } catch {
            appState.noteJournalFailure(error)
        }
        MaintenanceSnoozeStore.set(now.addingTimeInterval(MaintenanceReminderSchedule.snoozeInterval), for: taskID)
        appState.reloadJournal(.maintenance)
    }

    static func handle(action: String, taskID: String, in appState: AppState) {
        if appState.catalog.maintenance.contains(where: { $0.id == taskID }) == false {
            appState.catalog.reloadNow(.maintenance, from: appState.persistence.database)
        }
        guard let task = appState.catalog.maintenance.first(where: { $0.id == taskID }) else { return }
        if action == MaintenanceAlertPoster.doneAction {
            // "Done" opens the app on the short service form: odometer, cost, photos.
            appState.openMaintenance(doneTaskID: task.id)
            return
        }
        if action == MaintenanceAlertPoster.snoozeAction {
            snooze(taskID: taskID, in: appState)
            // The Snooze button runs in the background: plan tomorrow's alert now instead of
            // waiting for the next app launch (GB-138 7.5).
            Task { await MaintenanceAlertPoster.post(appState) }
            return
        }
        markNotified([taskID], in: appState)
        if action == UNNotificationDefaultActionIdentifier {
            // A plain tap opens the maintenance list (GB-138 7.5).
            appState.openMaintenance(doneTaskID: nil)
        }
    }
}
