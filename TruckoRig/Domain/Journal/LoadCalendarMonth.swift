import Foundation

/// Month grid for the journal "Load calendar" (mirrors Android `LoadCalendarWithDots`).
public struct LoadCalendarMonth: Equatable, Sendable {

    public struct Cell: Equatable, Sendable {
        /// Start of the day.
        public let date: Date
        public let day: Int
        public let inMonth: Bool
    }

    public let year: Int
    public let month: Int
    /// Rows of seven days, starting on the calendar's `firstWeekday`.
    public let weeks: [[Cell]]

    public init?(year: Int, month: Int, calendar: Calendar) {
        guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let days = calendar.range(of: .day, in: .month, for: first)?.count else { return nil }
        self.year = year
        self.month = month
        let offset = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let rows = Int((Double(offset + days) / 7).rounded(.up))
        var weeks: [[Cell]] = []
        for row in 0..<rows {
            var week: [Cell] = []
            for column in 0..<7 {
                let shift = row * 7 + column - offset
                guard let date = calendar.date(byAdding: .day, value: shift, to: first) else { continue }
                let parts = calendar.dateComponents([.year, .month, .day], from: date)
                week.append(Cell(
                    date: calendar.startOfDay(for: date),
                    day: parts.day ?? 0,
                    inMonth: parts.month == month && parts.year == year
                ))
            }
            weeks.append(week)
        }
        self.weeks = weeks
    }

    /// First day of each neighbouring month whose days fill the first or last row, in order
    /// (Android "Also includes days from …").
    public func spillMonths(calendar: Calendar) -> [Date] {
        var seen: [Date] = []
        for cell in weeks.joined() where !cell.inMonth {
            let parts = calendar.dateComponents([.year, .month], from: cell.date)
            guard let start = calendar.date(from: parts), !seen.contains(start) else { continue }
            seen.append(start)
        }
        return seen
    }

    /// The month `delta` months away, as (year, month).
    public static func shifted(year: Int, month: Int, by delta: Int) -> (year: Int, month: Int) {
        let index = year * 12 + (month - 1) + delta
        return (index / 12, index % 12 + 1)
    }

    /// Days that have a load: every day from pickup through finish, like the journal day filter.
    public static func daysWithLoads(_ spans: [(start: Date, end: Date?)], calendar: Calendar) -> Set<Date> {
        var days = Set<Date>()
        for span in spans {
            for day in JournalPeriodFilter.activeDays(from: span.start, through: span.end, calendar: calendar) {
                days.insert(day)
            }
        }
        return days
    }
}
