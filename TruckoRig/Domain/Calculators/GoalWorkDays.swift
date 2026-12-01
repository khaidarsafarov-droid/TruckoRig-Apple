import Foundation

/// Work-day aware header numbers (Gemini Goal review, P2: HOS / 34h reset; Android #575).
/// Days the driver marks off do not count toward the schedule or the needed-per-day amount.
public enum GoalWorkDays {
    public static func weekDates(start: Date, calendar: Calendar) -> [Date] {
        let first = calendar.startOfDay(for: start)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
    }

    /// Work days in the week (at least one, so nothing divides by zero).
    public static func workDays(start: Date, off: Set<Date>, calendar: Calendar) -> Int {
        max(1, weekDates(start: start, calendar: calendar).filter { !off.contains($0) }.count)
    }

    /// Work days from today through the week end, today included.
    public static func workDaysLeft(start: Date, today: Date, off: Set<Date>, calendar: Calendar) -> Int {
        let day = calendar.startOfDay(for: today)
        return weekDates(start: start, calendar: calendar).filter { $0 >= day && !off.contains($0) }.count
    }

    /// Same progress with the schedule and needed-per-day on work days only.
    /// Unchanged when nothing is marked off, so the default math stays as before.
    public static func adjust(
        _ progress: WeeklyGoalProgress,
        start: Date,
        today: Date,
        off: Set<Date>,
        calendar: Calendar
    ) -> WeeklyGoalProgress {
        let dates = weekDates(start: start, calendar: calendar)
        let inWeek = off.filter { dates.contains($0) }
        guard !inWeek.isEmpty, progress.targetAmount > 0 else { return progress }
        let day = calendar.startOfDay(for: today)
        let total = workDays(start: start, off: inWeek, calendar: calendar)
        let elapsed = dates.filter { $0 <= day && !inWeek.contains($0) }.count
        let left = workDaysLeft(start: start, today: today, off: inWeek, calendar: calendar)
        var out = progress
        out.daysRemainingInWeek = left
        out.expectedGrossByNow = GoalMoneyMath.roundMoney(progress.targetAmount * Double(elapsed) / Double(total))
        if progress.dailyTargetNeeded > 0 {
            out.dailyTargetNeeded = GoalMoneyMath.roundMoney(progress.remainingAmount / Double(max(1, left)))
        }
        return out
    }
}

/// "What load do I need?" (Android `LoadNeed`).
public struct LoadNeed: Equatable, Sendable {
    public var remaining: Double
    public var workDaysLeft: Int
    public var ratePerMile: Double
    /// Loaded miles that close the week at `ratePerMile`, rounded up to 10.
    public var milesOneLoad: Int
    /// Gross per load when the rest is split over two loads.
    public var perLoadIfTwo: Double
}

/// P2 tools: load helper, broker offer check, streak and week-over-week change.
public enum GoalPlanTools {
    public static let defaultRatePerMile = 2.50
    static let milesRounding = 10.0

    public static func loadNeed(remaining: Double, workDaysLeft: Int, ratePerMile: Double) -> LoadNeed? {
        guard remaining > 0, ratePerMile > 0 else { return nil }
        let miles = Int((remaining / ratePerMile / milesRounding).rounded(.up) * milesRounding)
        return LoadNeed(
            remaining: remaining,
            workDaysLeft: workDaysLeft,
            ratePerMile: ratePerMile,
            milesOneLoad: miles,
            perLoadIfTwo: GoalMoneyMath.roundMoney(remaining / 2)
        )
    }

    /// What is left after a broker offer; zero when it closes the week.
    public static func leftAfterOffer(remaining: Double, offer: Double) -> Double {
        max(0, remaining - offer)
    }

    /// Consecutive met weeks, newest first, stopping at the first miss.
    public static func streak(metNewestFirst: [Bool]) -> Int {
        metNewestFirst.prefix { $0 }.count
    }

    /// Percent change of `current` against `previous`; nil without a previous week.
    public static func changePercent(current: Double, previous: Double) -> Int? {
        guard previous > 0 else { return nil }
        return Int(((current - previous) / previous * 100).rounded())
    }
}
