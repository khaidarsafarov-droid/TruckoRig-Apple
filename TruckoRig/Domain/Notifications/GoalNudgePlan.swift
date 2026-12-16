import Foundation

/// One weekly-goal reminder. Port of Android `GoalNudgePlanner`.
public struct GoalNudge: Equatable, Sendable {
    public enum Kind: String, Sendable {
        /// Thursday afternoon: how much is left while there is still time to book.
        case pace
        /// Saturday evening: the week is closed.
        case weekMet
        /// Saturday evening: the week came in short.
        case weekShort
    }

    public var kind: Kind
    public var fireAt: Date
    /// Gross still missing (pace / weekShort) or over the goal (weekMet).
    public var amount: Double
}

/// Picks the Thursday and Saturday reminders for the current trucking week.
///
/// iOS has no WorkManager, so the app re-plans every time the week's loads change and hands the
/// result to `UNUserNotificationCenter`. Each body only depends on booked gross, so a reminder
/// scheduled earlier stays true until the next load is saved, which re-plans it anyway.
public enum GoalNudgePlan {
    public static let thursday = 5
    public static let saturday = 7
    public static let paceHour = 15
    public static let resultHour = 18

    public static func plan(
        target: Double,
        gross: Double,
        now: Date,
        weekStart: Date,
        calendar: Calendar,
        includePace: Bool = true,
        quiet: (enabled: Bool, start: Int, end: Int) = (
            false, QuietHours.defaultStartMinutes, QuietHours.defaultEndMinutes
        )
    ) -> [GoalNudge] {
        guard target > 0,
              let weekEnd = calendar.date(byAdding: .day, value: 7, to: calendar.startOfDay(for: weekStart))
        else { return [] }
        let remaining = max(0, target - gross)
        let slot = { (weekday: Int, hour: Int) in
            fireDate(weekday: weekday, hour: hour, now: now, before: weekEnd, calendar: calendar, quiet: quiet)
        }
        var nudges: [GoalNudge] = []
        if includePace, remaining > 0, let when = slot(thursday, paceHour) {
            nudges.append(GoalNudge(kind: .pace, fireAt: when, amount: remaining))
        }
        if let when = slot(saturday, resultHour) {
            let met = remaining == 0
            nudges.append(GoalNudge(
                kind: met ? .weekMet : .weekShort,
                fireAt: when,
                amount: met ? gross - target : remaining
            ))
        }
        return nudges
    }

    private static func fireDate(
        weekday: Int,
        hour: Int,
        now: Date,
        before weekEnd: Date,
        calendar: Calendar,
        quiet: (enabled: Bool, start: Int, end: Int)
    ) -> Date? {
        var match = DateComponents()
        match.weekday = weekday
        match.hour = hour
        match.minute = 0
        guard let raw = calendar.nextDate(after: now, matching: match, matchingPolicy: .nextTime),
              raw < weekEnd,
              let adjusted = QuietHours.adjustedFireDate(
                  raw, startMinutes: quiet.start, endMinutes: quiet.end, enabled: quiet.enabled, calendar: calendar
              ),
              adjusted < weekEnd
        else { return nil }
        return adjusted
    }
}
