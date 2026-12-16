import Foundation
import UserNotifications

/// Thursday "still time to book" and Saturday "week result" reminders for the weekly goal.
///
/// Re-planned whenever the widget snapshot is republished (a load saved, week or language
/// changed). This never shows the permission prompt. It only schedules when the driver already
/// allowed notifications for another reminder.
@MainActor
enum GoalNudgeCenter {
    static let identifiers = ["truckorig.goalNudge.pace", "truckorig.goalNudge.result"]

    static func sync(
        target: Double,
        gross: Double,
        weekStart: Date,
        settings: AppSettings,
        premium: Bool,
        now: Date = Date()
    ) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        guard GoalPlanKeys.nudgesEnabled, !UITestLaunch.suppressesSystemPrompts else { return }
        let nudges = GoalNudgePlan.plan(
            target: target,
            gross: gross,
            now: now,
            weekStart: weekStart,
            calendar: settings.truckingWeek.calendar,
            includePace: premium,
            quiet: (settings.quietHoursEnabled, settings.quietStartMinutes, settings.quietEndMinutes)
        )
        guard !nudges.isEmpty else { return }
        Task {
            let status = await center.notificationSettings().authorizationStatus
            guard status == .authorized || status == .provisional || status == .ephemeral else { return }
            for nudge in nudges {
                try? await center.add(request(nudge, calendar: settings.truckingWeek.calendar))
            }
        }
    }

    private static func request(_ nudge: GoalNudge, calendar: Calendar) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        let money = Formatters.money(nudge.amount)
        switch nudge.kind {
        case .pace:
            content.title = String(localized: "goal.nudge.pace.title")
            content.body = String(localized: "goal.nudge.pace.body \(money)")
        case .weekMet:
            content.title = String(localized: "goal.nudge.met.title")
            content.body = String(localized: "goal.nudge.met.body \(money)")
        case .weekShort:
            content.title = String(localized: "goal.nudge.short.title")
            content.body = String(localized: "goal.nudge.short.body \(money)")
        }
        content.sound = .default
        content.threadIdentifier = "truckorig.goal"
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: nudge.fireAt)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        let id = nudge.kind == .pace ? identifiers[0] : identifiers[1]
        return UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    }
}
