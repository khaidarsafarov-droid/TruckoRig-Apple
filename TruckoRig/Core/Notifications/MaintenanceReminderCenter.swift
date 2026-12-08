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
        let decision = decide(appState, now: now)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: decision.cancelIdentifiers)
        guard !decision.notifications.isEmpty else {
            if let last = decision.lastRunAt {
                appState.settings.smartNotificationLastRun = last
            }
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
        let settings = appState.settings
        let week = settings.truckingWeek
        let previous = week.previousWeek(now: now)
        let weekKey = "\(previous.year)-W\(previous.weekNumber)"
        return SmartNotificationEngine.evaluate(SmartNotificationRequest(
            now: now,
            calendar: week.calendar,
            lastRunAt: settings.smartNotificationLastRun,
            quietEnabled: settings.quietHoursEnabled,
            quietStartHour: settings.quietStartHour,
            quietEndHour: settings.quietEndHour,
            allowMissingWeek: settings.notifyMissingWeek,
            allowMaintenance: settings.notifyMaintenance,
            hasPaycheckForLastWeek: appState.catalog.paychecks.contains {
                $0.weekNumber == previous.weekNumber && $0.year == previous.year
            },
            dieselEntriesLastWeek: dieselCount(in: previous, week: week, fills: appState.catalog.diesel),
            alreadyNotifiedMissingWeek: settings.missingNotifiedWeek == weekKey,
            missingWeekNumber: previous.weekNumber,
            maintenanceDue: [],
            russian: prefersRussian(settings.language),
            french: prefersFrench(settings.language)
        ))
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
            task.notifiedAt = millis
            task.updatedAt = millis
            do {
                try appState.persistence.database.save(task)
            } catch {
                appState.noteJournalFailure(error)
            }
        }
        appState.reloadJournal(.maintenance)
    }

    /// Drops the "already alerted" stamp when a mileage interval is no longer due.
    static func clearNotified(_ ids: [String], in appState: AppState, now: Date = Date()) {
        guard !ids.isEmpty else { return }
        let millis = Int64(now.timeIntervalSince1970 * 1000)
        for id in ids {
            guard var task = appState.catalog.maintenance.first(where: { $0.id == id }) else { continue }
            task.notifiedAt = nil
            task.updatedAt = millis
            do {
                try appState.persistence.database.save(task)
            } catch {
                appState.noteJournalFailure(error)
            }
        }
        appState.reloadJournal(.maintenance)
    }

    /// Screen Done and the notification action. Repeating reminders roll forward in place.
    ///
    /// `confirmedOdometer` is the reading the driver just accepted. The notification action
    /// leaves it nil and uses the journal estimate, which is the same roll the screen uses
    /// when the driver keeps the suggested number.
    static func complete(
        _ task: MaintenanceTask,
        in appState: AppState,
        now: Date = Date(),
        confirmedOdometer: Double? = nil
    ) {
        let week = appState.settings.truckingWeek
        let loads = appState.catalog.loads.map { load in
            MaintenanceMileage.LoadInput(
                tripId: load.tripId,
                id: load.id.uuidString,
                miles: load.totalMiles,
                date: MaintenanceMileage.isoDay(load.date, calendar: week.calendar),
                actualFinishDate: load.actualFinishDate.map {
                    MaintenanceMileage.isoDay($0, calendar: week.calendar)
                },
                lastDeliveryAt: load.lastDeliveryAt
            )
        }
        let odometer = try? appState.persistence.database.truckOdometer()
        let progress = MaintenanceMileage.progress(
            task: task,
            loads: loads,
            today: now,
            week: week,
            untrackedMiles: TruckOdometerCalibration.untrackedMiles(
                taskStart: task.startDate,
                state: odometer,
                calendar: week.calendar
            )
        )
        var outcome = MaintenanceCompletion.afterDone(
            task: task,
            estimatedOdometer: confirmedOdometer ?? progress.estimatedOdometer,
            todayISO: MaintenanceMileage.isoDay(now, calendar: week.calendar),
            nowMillis: Int64(now.timeIntervalSince1970 * 1000),
            calendar: week.calendar
        )
        if let confirmedOdometer {
            outcome.task.odometerAtStart = confirmedOdometer
        }
        MaintenanceSnoozeStore.clear(task.id)
        let repository = appState.financeRepository()
        do {
            try repository.addTask(outcome.task)
            if let confirmedOdometer {
                let raw = appState.catalog.maintenance
                    .filter { !$0.isCompleted && $0.id != task.id && $0.reminderType == .miles }
                    .map { item in
                        let progress = MaintenanceMileage.progress(
                            task: item,
                            loads: loads,
                            today: now,
                            week: week
                        )
                        return progress.estimatedOdometer ?? 0
                    }
                let calibrated = TruckOdometerCalibration.calibrate(
                    dashMiles: confirmedOdometer,
                    appEstimates: raw + [confirmedOdometer],
                    nowMillis: Int64(now.timeIntervalSince1970 * 1000)
                )
                try repository.save(calibrated)
            }
        } catch {
            appState.noteJournalFailure(error)
        }
    }

    /// Saves a new or edited reminder. An edited definition clears snooze and the notified stamp.
    static func save(_ task: MaintenanceTask, previous: MaintenanceTask?, in appState: AppState) throws {
        var stored = task
        if let previous {
            stored = MaintenanceCompletion.applyingEdit(existing: previous, validated: task)
            if MaintenanceCompletion.fingerprint(previous) != MaintenanceCompletion.fingerprint(stored) {
                MaintenanceSnoozeStore.clear(stored.id)
            }
        }
        try appState.financeRepository().addTask(stored)
    }

    /// Delivers the same alert again in one hour. Quiet hours still shift the fire time.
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
            complete(task, in: appState)
            return
        }
        if action == MaintenanceAlertPoster.snoozeAction {
            snooze(taskID: taskID, in: appState)
            return
        }
        markNotified([taskID], in: appState)
    }
}
