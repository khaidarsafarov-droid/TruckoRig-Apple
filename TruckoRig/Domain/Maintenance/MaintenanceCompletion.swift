import Foundation

/// Shared "Done" rules for the screen and the notification action.
///
/// A repeating reminder stays on the same row and moves to the next cycle. A one-time
/// reminder closes. This is `MaintenanceReminderPlanner.afterDone`, including the odometer
/// in the fingerprint so a same-day calibration clears the fired cycle.
public enum MaintenanceCompletion {

    public struct Outcome: Equatable, Sendable {
        public var task: MaintenanceTask
        /// True when the reminder rolled forward instead of closing.
        public var rolledForward: Bool

        public init(task: MaintenanceTask, rolledForward: Bool) {
            self.task = task
            self.rolledForward = rolledForward
        }
    }

    public static func isRecurring(_ task: MaintenanceTask) -> Bool {
        switch task.reminderType {
        case .miles:
            return (task.intervalMiles ?? 0) > 0
        case .date:
            return (task.repeatIntervalDays ?? 0) > 0
        case .milesOrDate:
            return (task.intervalMiles ?? 0) > 0 || (task.repeatIntervalDays ?? 0) > 0
        }
    }

    /// Definition fingerprint. `odometerAtStart` is included so editing the base reading
    /// drops snooze and the "already fired" stamp.
    public static func fingerprint(_ task: MaintenanceTask) -> String {
        [
            task.reminderType.rawValue,
            String(task.startDate.prefix(10)),
            String((task.dueDate ?? "").prefix(10)),
            task.intervalMiles.map(plainNumber) ?? "",
            task.odometerAtStart.map(plainNumber) ?? "",
            task.repeatIntervalDays.map(String.init) ?? "",
            task.isCompleted ? "true" : "false",
        ].joined(separator: "|")
    }

    public static func afterDone(
        task: MaintenanceTask,
        estimatedOdometer: Double?,
        todayISO: String,
        nowMillis: Int64,
        calendar: Calendar
    ) -> Outcome {
        if task.isCompleted {
            return Outcome(task: task, rolledForward: false)
        }
        let today = String(todayISO.prefix(10))
        if !isRecurring(task) {
            var completed = task
            completed.isCompleted = true
            completed.completedAt = nowMillis
            if completed.notifiedAt == nil { completed.notifiedAt = nowMillis }
            completed.updatedAt = nowMillis
            return Outcome(task: completed, rolledForward: false)
        }
        switch task.reminderType {
        case .miles:
            let fallback = (task.odometerAtStart ?? 0) + (task.intervalMiles ?? 0)
            var rolled = task
            rolled.startDate = today
            rolled.odometerAtStart = estimatedOdometer ?? fallback
            rolled.notifiedAt = nil
            rolled.isCompleted = false
            rolled.completedAt = nil
            rolled.updatedAt = nowMillis
            return Outcome(task: rolled, rolledForward: true)
        case .date:
            let due = String((task.dueDate ?? today).prefix(10))
            var rolled = task
            rolled.startDate = today
            rolled.dueDate = nextDueISO(
                currentDue: due,
                intervalDays: task.repeatIntervalDays ?? 1,
                todayISO: today,
                calendar: calendar
            )
            rolled.notifiedAt = nil
            rolled.isCompleted = false
            rolled.completedAt = nil
            rolled.updatedAt = nowMillis
            return Outcome(task: rolled, rolledForward: true)
        case .milesOrDate:
            var rolled = task
            rolled.startDate = today
            rolled.notifiedAt = nil
            rolled.isCompleted = false
            rolled.completedAt = nil
            rolled.updatedAt = nowMillis
            if (task.intervalMiles ?? 0) > 0 {
                let fallback = (task.odometerAtStart ?? 0) + (task.intervalMiles ?? 0)
                rolled.odometerAtStart = estimatedOdometer ?? fallback
            }
            if (task.repeatIntervalDays ?? 0) > 0 {
                let due = String((task.dueDate ?? today).prefix(10))
                rolled.dueDate = nextDueISO(
                    currentDue: due,
                    intervalDays: task.repeatIntervalDays ?? 1,
                    todayISO: today,
                    calendar: calendar
                )
            } else {
                rolled.dueDate = nil
            }
            return Outcome(task: rolled, rolledForward: true)
        }
    }

    /// The next due day strictly after `today`. Missed cycles are skipped.
    public static func nextDueISO(
        currentDue: String,
        intervalDays: Int,
        todayISO: String,
        calendar: Calendar
    ) -> String {
        let step = max(1, intervalDays)
        guard var cursor = MaintenanceMileage.parseDay(String(currentDue.prefix(10)), calendar: calendar) else {
            return String(todayISO.prefix(10))
        }
        let today = MaintenanceMileage.parseDay(String(todayISO.prefix(10)), calendar: calendar)
        cursor = calendar.date(byAdding: .day, value: step, to: cursor) ?? cursor
        if let today {
            var guardrail = 0
            while cursor <= today && guardrail < 20_000 {
                cursor = calendar.date(byAdding: .day, value: step, to: cursor) ?? cursor
                guardrail += 1
            }
        }
        return MaintenanceMileage.isoDay(cursor, calendar: calendar)
    }

    /// Day span of a date reminder saved before `repeatIntervalDays` existed.
    /// A same-day due date stays one-time.
    public static func inferredRepeatDays(start: String, due: String?, calendar: Calendar) -> Int? {
        guard let due,
              let startDay = MaintenanceMileage.parseDay(String(start.prefix(10)), calendar: calendar),
              let dueDay = MaintenanceMileage.parseDay(String(due.prefix(10)), calendar: calendar)
        else { return nil }
        let days = calendar.dateComponents([.day], from: startDay, to: dueDay).day ?? 0
        return days > 0 ? days : nil
    }

    /// Keeps the row id. A changed fingerprint clears the notified stamp.
    public static func applyingEdit(existing: MaintenanceTask, validated: MaintenanceTask) -> MaintenanceTask {
        var next = validated
        next.id = existing.id
        next.createdAt = existing.createdAt
        next.isCompleted = existing.isCompleted
        next.completedAt = existing.completedAt
        if fingerprint(existing) == fingerprint(next) {
            next.notifiedAt = existing.notifiedAt
        } else {
            next.notifiedAt = nil
        }
        return next
    }

    private static func plainNumber(_ value: Double) -> String {
        if value == value.rounded(.toNearestOrAwayFromZero) {
            return String(Int64(value.rounded(.toNearestOrAwayFromZero)))
        }
        return String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}
