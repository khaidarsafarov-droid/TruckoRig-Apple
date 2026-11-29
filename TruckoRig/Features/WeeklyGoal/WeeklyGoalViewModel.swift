import Foundation
import Observation

/// Week selection and goal editing for the goal tab.
@Observable
final class WeeklyGoalViewModel {

    /// `nil` means "the week we are in right now", so the screen follows the clock across midnight
    /// on Saturday instead of pinning to a stale week.
    private var selectedWeek: WeekRef?
    var isEditingGoal = false
    var goalDraft = ""
    var goalError: String?

    func week(in calendar: TruckingWeek, now: Date = Date()) -> WeekRef {
        selectedWeek ?? calendar.currentWeek(now: now)
    }

    func isCurrentWeek(in calendar: TruckingWeek, now: Date = Date()) -> Bool {
        week(in: calendar, now: now) == calendar.currentWeek(now: now)
    }

    func step(_ delta: Int, in calendar: TruckingWeek, now: Date = Date()) {
        let next = calendar.shift(week(in: calendar, now: now), by: delta)
        selectedWeek = next == calendar.currentWeek(now: now) ? nil : next
    }

    func resetToCurrentWeek() {
        selectedWeek = nil
    }

    /// Loads that settle in `week`.
    func loads(_ loads: [Load], in week: WeekRef) -> [Load] {
        loads.filter { $0.weekNumber == week.weekNumber && $0.year == week.year }
    }

    func progress(
        loads: [Load],
        target: Double,
        calendar: TruckingWeek,
        locale: Locale = AppLocale.locale,
        now: Date = Date()
    ) -> WeeklyGoalProgress {
        let week = week(in: calendar, now: now)
        let calculator = WeeklyGoalCalculator(week: calendar, locale: locale)
        return calculator.calculate(
            target: target,
            loads: self.loads(loads, in: week).map(\.summary),
            for: week,
            now: now
        )
    }

    /// Day rows for the goal card (Android #553, variant A).
    ///
    /// Each load's gross is spread evenly over its pickup…finish days, so a 4-day load no longer
    /// sits on the pickup day. Percent and met/missed use a stable goal ÷ 7 norm. `dailyNeeded`
    /// stays the remainder pace for the header. `reportedGross` is the header week total; the card
    /// shows a short note when the seven days add up to something else (loads crossing weeks).
    func dayPlan(
        loads: [Load],
        progress: WeeklyGoalProgress,
        calendar: TruckingWeek,
        now: Date = Date(),
        off: Set<Date> = []
    ) -> DayPlan {
        let ref = WeekRef(weekNumber: progress.weekNumber, year: progress.year)
        guard let start = calendar.startDate(of: ref) else { return DayPlan() }
        let buckets = WeekDayGross.centsBySqliteWeekday(
            loads: self.loads(loads, in: ref).map {
                AttributedLoad(pickup: $0.date, finish: $0.effectiveFinishDate, rate: $0.totalRate)
            },
            week: calendar,
            ref: ref
        )
        let booked = WeekDayGross.bookedDollars(buckets)
        let needed = GoalMoneyMath.dailyTarget(
            goal: progress.targetAmount,
            totalGross: booked,
            daysRemaining: progress.daysRemainingInWeek
        )
        let byDay = WeeklyDayAllocation.centsByDay(
            loads.map {
                DayAllocationLoad(
                    pickup: $0.date,
                    finish: $0.effectiveFinishDate,
                    rate: $0.totalRate,
                    isCancelled: $0.isCancelled
                )
            },
            calendar: calendar.calendar
        )
        let target = MoneyCents.fromDollars(progress.targetAmount)
        let cal = calendar.calendar
        let weekDays = Set((0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }.map(cal.startOfDay))
        let weekOff = off.intersection(weekDays)
        let workDays = 7 - weekOff.count
        let norm = WeeklyDayPlan.dailyNorm(target: target, workDays: workDays)
        let rows = WeeklyDayPlan.rows(
            weekStart: start,
            today: now,
            grossCentsByDay: byDay,
            dailyNorm: norm,
            target: target,
            calendar: calendar.calendar,
            off: weekOff
        )
        return DayPlan(
            rows: rows,
            dailyNeeded: needed,
            dailyNorm: norm.dollars,
            reportedGross: booked,
            workDays: workDays
        )
    }
}

/// What the goal card's day list shows.
struct DayPlan {
    var rows: [DayPlanRow] = []
    var dailyNeeded: Double = 0
    var dailyNorm: Double = 0
    var reportedGross: Double = 0
    /// 7 minus the days off / resets marked in this week (Android #575).
    var workDays = 7

    var daysGross: Double {
        MoneyCents(cents: rows.reduce(Int64(0)) { $0 + $1.gross.cents }).dollars
    }

    /// True when loads that cross a week boundary make the days differ from the week total.
    var needsReconcile: Bool {
        abs(daysGross - reportedGross) >= 0.01
    }
}
