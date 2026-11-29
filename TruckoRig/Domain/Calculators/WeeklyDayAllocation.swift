import Foundation

/// One load for the day plan: pickup, finish and gross. TONU loads only occupy the pickup day.
public struct DayAllocationLoad: Equatable, Sendable {
    public var pickup: Date
    public var finish: Date?
    public var rate: Double
    public var isCancelled: Bool

    public init(pickup: Date, finish: Date?, rate: Double, isCancelled: Bool = false) {
        self.pickup = pickup
        self.finish = finish
        self.rate = rate
        self.isCancelled = isCancelled
    }
}

/// Splits a load's gross evenly across calendar days from pickup through finish.
///
/// Port of Android `WeeklyDayAllocation` (#553). Used by the weekly-goal day plan only; the
/// header and widget still file a whole load into its reporting week.
public enum WeeklyDayAllocation {

    /// Same cap as Android `getLoadDateRange`.
    public static let maxLoadRangeDays = 62

    /// Inclusive start-of-day dates the load is active.
    public static func activeDays(_ load: DayAllocationLoad, calendar: Calendar) -> [Date] {
        let start = calendar.startOfDay(for: load.pickup)
        var last = start
        if !load.isCancelled, let finish = load.finish {
            let end = max(start, calendar.startOfDay(for: finish))
            let cap = calendar.date(byAdding: .day, value: maxLoadRangeDays - 1, to: start) ?? start
            last = min(end, cap)
        }
        var days: [Date] = []
        var day = start
        while day <= last, days.count < maxLoadRangeDays {
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = calendar.startOfDay(for: next)
        }
        return days
    }

    /// Overlapping loads add their shares on the same day. Each load's shares sum to its gross.
    public static func centsByDay(_ loads: [DayAllocationLoad], calendar: Calendar) -> [Date: Int64] {
        var totals: [Date: Int64] = [:]
        for load in loads {
            let days = activeDays(load, calendar: calendar)
            for (day, cents) in splitCents(MoneyCents.fromDollars(load.rate).cents, days: days) {
                totals[day, default: 0] += cents
            }
        }
        return totals
    }

    /// The first `remainder` days get one extra cent so the shares sum exactly to `totalCents`.
    public static func splitCents(_ totalCents: Int64, days: [Date]) -> [Date: Int64] {
        guard !days.isEmpty else { return [:] }
        let count = Int64(days.count)
        let base = totalCents / count
        let remainder = totalCents % count
        var result: [Date: Int64] = [:]
        for (index, day) in days.enumerated() {
            result[day] = Int64(index) < remainder ? base + 1 : base
        }
        return result
    }
}

public extension WeeklyDayPlan {

    /// Stable daily amount: goal ÷ 7 (or ÷ work days when days off are marked), half-up.
    /// Percent, the ring and met/missed use this.
    static func dailyNorm(target: MoneyCents, workDays: Int = 7) -> MoneyCents {
        let days = Int64(max(1, min(7, workDays)))
        return MoneyCents(cents: (target.cents * 2 + days) / (2 * days))
    }

    /// Seven rows keyed by calendar day (each load spread over pickup…finish).
    ///
    /// Empty future days get a `needed` share of what is left of the goal, so the card sums to it.
    static func rows(
        weekStart: Date,
        today: Date,
        grossCentsByDay: [Date: Int64],
        dailyNorm: MoneyCents,
        target: MoneyCents,
        calendar: Calendar,
        off: Set<Date> = []
    ) -> [DayPlanRow] {
        let start = calendar.startOfDay(for: weekStart)
        let todayDay = calendar.startOfDay(for: today)
        let dates = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
            .map { calendar.startOfDay(for: $0) }
        let grosses = dates.map { MoneyCents(cents: grossCentsByDay[$0] ?? 0) }
        let weekGross = grosses.reduce(Int64(0)) { $0 + $1.cents }
        let fill = max(0, target.cents - weekGross)
        // Days off / 34h resets get no fill-in; the rest of the goal goes to open work days.
        let uncovered = zip(dates, grosses)
            .filter { $0.0 > todayDay && $0.1.cents == 0 && !off.contains($0.0) }
            .map(\.0)
        let needed = WeeklyDayAllocation.splitCents(fill, days: uncovered)
        return zip(dates, grosses).map { date, gross in
            let status: DayPlanRow.Status
            if date < todayDay {
                // A rested day is not a miss.
                let rested = off.contains(date) && gross.cents == 0
                status = rested || gross.cents >= max(1, dailyNorm.cents) ? .pastMet : .pastMissed
            } else if date > todayDay {
                status = gross.cents > 0 ? .futureBooked : .future
            } else {
                status = .today
            }
            let weekday = calendar.component(.weekday, from: date)
            var row = DayPlanRow(
                date: date,
                sqliteWeekday: (weekday - 1 + 7) % 7,
                gross: gross,
                status: status,
                planPercent: percentOf(gross, needed: dailyNorm),
                planFraction: dailyNorm.cents > 0
                    ? min(1, max(0, Double(gross.cents) / Double(dailyNorm.cents)))
                    : (gross.cents > 0 ? 1 : 0)
            )
            row.needed = MoneyCents(cents: needed[date] ?? 0)
            return row
        }
    }
}
