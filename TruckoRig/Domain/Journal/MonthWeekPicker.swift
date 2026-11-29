import Foundation

/// Month / week-of-month picker logic (mirrors Android `HomeMonthWeekPickerDialog`,
/// `HomeMonthPickerLogic` and `getWeeksInMonth`).
public enum MonthWeekPicker {

    /// Years kept reachable without journal history (Android `HISTORY_YEAR_RESERVE`).
    public static let historyYearReserve = 10

    /// Year stepper bounds: journal history, the initial year and today's year.
    public static func yearBounds(availableYears: [Int], todayYear: Int, initialYear: Int) -> ClosedRange<Int> {
        let historyMin = availableYears.min() ?? (todayYear - historyYearReserve)
        let historyMax = availableYears.max() ?? todayYear
        return min(historyMin, initialYear, todayYear)...max(historyMax, initialYear, todayYear)
    }

    /// Months that can be picked: future months of the current year are hidden.
    public static func months(year: Int, todayYear: Int, todayMonth: Int) -> [Int] {
        Array(1...(year == todayYear ? max(1, todayMonth) : 12))
    }

    /// Reporting weeks whose last day falls inside the month, oldest first.
    /// Same rule as Android, so a Sun–Sat week spanning two months is counted once.
    public static func weeks(year: Int, month: Int, week: TruckingWeek) -> [WeekRef] {
        let calendar = week.calendar
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let days = calendar.range(of: .day, in: .month, for: first)?.count else { return [] }
        var refs: [WeekRef] = []
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: first) else { continue }
            let ref = week.week(for: day)
            guard let end = week.endDate(of: ref), calendar.isDate(end, inSameDayAs: day) else { continue }
            refs.append(ref)
        }
        return refs
    }

    /// First day of each other month the listed weeks also cover, in order.
    public static func spillMonths(_ weeks: [WeekRef], year: Int, month: Int, week: TruckingWeek) -> [Date] {
        let calendar = week.calendar
        var seen: [Date] = []
        for ref in weeks {
            guard let start = week.startDate(of: ref) else { continue }
            for offset in 0..<7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
                let parts = calendar.dateComponents([.year, .month], from: day)
                guard parts.year != year || parts.month != month,
                      let monthStart = calendar.date(from: parts), !seen.contains(monthStart) else { continue }
                seen.append(monthStart)
            }
        }
        return seen
    }
}
