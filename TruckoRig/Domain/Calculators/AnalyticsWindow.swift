import Foundation

/// Rolling window or a year → month → week drill-down (Android `AnalyticsFilter`).
public enum AnalyticsPreset: String, Equatable, Sendable {
    case last12Weeks = "LAST_12_WEEKS"
    case last6Months = "LAST_6_MONTHS"
    case allTime = "ALL_TIME"
}

public struct AnalyticsSelection: Equatable, Sendable {
    public var preset: AnalyticsPreset?
    public var year: Int?
    public var month: Int?
    public var weekNumber: Int?
    public var weekYear: Int?

    public static let yearCount = 5
    public static let `default` = AnalyticsSelection(preset: .last12Weeks)

    public init(
        preset: AnalyticsPreset? = nil,
        year: Int? = nil,
        month: Int? = nil,
        weekNumber: Int? = nil,
        weekYear: Int? = nil
    ) {
        self.preset = preset
        self.year = year
        self.month = month
        self.weekNumber = weekNumber
        self.weekYear = weekYear
    }

    public var isCalendar: Bool { year != nil }

    public func selectPreset(_ period: AnalyticsPreset) -> AnalyticsSelection {
        AnalyticsSelection(preset: period)
    }

    public func selectYear(_ selectedYear: Int) -> AnalyticsSelection {
        if year == selectedYear && month == nil { return self }
        return AnalyticsSelection(year: selectedYear)
    }

    public func selectMonth(_ selectedMonth: Int) -> AnalyticsSelection {
        guard let year else { return self }
        if month == selectedMonth && weekNumber == nil {
            return AnalyticsSelection(year: year)
        }
        return AnalyticsSelection(year: year, month: selectedMonth)
    }

    public func selectWeek(_ selectedWeek: Int, _ selectedWeekYear: Int) -> AnalyticsSelection {
        guard let year, let month else { return self }
        if weekNumber == selectedWeek && weekYear == selectedWeekYear {
            return AnalyticsSelection(year: year, month: month)
        }
        return AnalyticsSelection(
            year: year,
            month: month,
            weekNumber: selectedWeek,
            weekYear: selectedWeekYear
        )
    }

    public var exportKey: String {
        if let weekNumber, let weekYear {
            return "Y\(year.map(String.init) ?? "")_M\(month.map(String.init) ?? "")_W\(weekNumber)_\(weekYear)"
        }
        if let month, let year { return "Y\(year)_M\(month)" }
        if let year { return "Y\(year)" }
        return (preset ?? .last12Weeks).rawValue
    }
}

/// Inclusive ISO dates. An empty string means that side is open.
public struct AnalyticsDateBounds: Equatable, Sendable {
    public var minDate: String
    public var maxDate: String

    public init(minDate: String, maxDate: String) {
        self.minDate = minDate
        self.maxDate = maxDate
    }
}

/// Tiles above the charts (Android `AnalyticsSummary`).
public struct AnalyticsSummary: Equatable, Sendable {
    public var totalLoads: Int
    public var totalGross: Double
    public var totalMiles: Double
    public var avgRpm: Double
    public var avgPerLoad: Double
    public var bestWeek: WeeklyPoint?

    public init(
        totalLoads: Int,
        totalGross: Double,
        totalMiles: Double,
        avgRpm: Double,
        avgPerLoad: Double,
        bestWeek: WeeklyPoint?
    ) {
        self.totalLoads = totalLoads
        self.totalGross = totalGross
        self.totalMiles = totalMiles
        self.avgRpm = avgRpm
        self.avgPerLoad = avgPerLoad
        self.bestWeek = bestWeek
    }
}

/// Year, month and trucking-week choices, plus the date window they describe.
public enum AnalyticsWindow {
    public static func years(now: Date, calendar: TruckingWeek) -> [Int] {
        let current = calendar.calendar.component(.year, from: now)
        return (0..<AnalyticsSelection.yearCount).map { current - $0 }
    }

    public static func months(year: Int, now: Date, calendar: TruckingWeek) -> [Int] {
        let todayYear = calendar.calendar.component(.year, from: now)
        let todayMonth = calendar.calendar.component(.month, from: now)
        let last: Int
        if year > todayYear {
            last = 0
        } else if year == todayYear {
            last = todayMonth
        } else {
            last = 12
        }
        guard last > 0 else { return [] }
        return Array(1...last)
    }

    /// Weeks whose last day falls in the month, and whose first day is not after today.
    public static func weeks(
        year: Int,
        month: Int,
        now: Date,
        calendar: TruckingWeek
    ) -> [WeekRef] {
        let owned = weeksEnding(inMonth: month, year: year, calendar: calendar)
        let today = calendar.calendar.startOfDay(for: now)
        return owned.filter { ref in
            guard let start = calendar.startDate(of: ref) else { return false }
            return start <= today
        }
    }

    public static func dateBounds(
        _ selection: AnalyticsSelection,
        now: Date,
        calendar: TruckingWeek
    ) -> AnalyticsDateBounds {
        if let weekNumber = selection.weekNumber, let weekYear = selection.weekYear {
            let ref = WeekRef(weekNumber: weekNumber, year: weekYear)
            return bounds(of: [ref], calendar: calendar) ?? AnalyticsDateBounds(minDate: "", maxDate: "")
        }
        if let month = selection.month, let year = selection.year {
            let slots = weeks(year: year, month: month, now: now, calendar: calendar)
            return bounds(of: slots, calendar: calendar)
                ?? monthBounds(month: month, year: year, calendar: calendar)
        }
        if let year = selection.year {
            let slots = months(year: year, now: now, calendar: calendar)
                .flatMap { weeks(year: year, month: $0, now: now, calendar: calendar) }
            return bounds(of: slots, calendar: calendar)
                ?? AnalyticsDateBounds(minDate: "\(year)-01-01", maxDate: "\(year)-12-31")
        }
        switch selection.preset ?? .last12Weeks {
        case .last12Weeks:
            let slots = recentWeeks(12, now: now, calendar: calendar)
            let start = slots.first.flatMap { calendar.startDate(of: $0) }
            return AnalyticsDateBounds(minDate: start.map { iso($0, calendar) } ?? "", maxDate: "")
        case .last6Months:
            let start = calendar.calendar.date(byAdding: .month, value: -6, to: now) ?? now
            return AnalyticsDateBounds(minDate: iso(start, calendar), maxDate: "")
        case .allTime:
            return AnalyticsDateBounds(minDate: "", maxDate: "")
        }
    }

    /// `nil` means every week the journal has (all time).
    public static func weekSlots(
        _ selection: AnalyticsSelection,
        now: Date,
        calendar: TruckingWeek
    ) -> [WeekRef]? {
        if let weekNumber = selection.weekNumber, let weekYear = selection.weekYear {
            return [WeekRef(weekNumber: weekNumber, year: weekYear)]
        }
        if let month = selection.month, let year = selection.year {
            return weeks(year: year, month: month, now: now, calendar: calendar)
        }
        if let year = selection.year {
            return months(year: year, now: now, calendar: calendar)
                .flatMap { weeks(year: year, month: $0, now: now, calendar: calendar) }
        }
        switch selection.preset ?? .last12Weeks {
        case .last12Weeks: return recentWeeks(12, now: now, calendar: calendar)
        case .last6Months: return recentWeeks(26, now: now, calendar: calendar)
        case .allTime: return nil
        }
    }

    public static func summary(loads: [LoadSummary], weeks: [WeeklyPoint]) -> AnalyticsSummary {
        let totals = LoadTotals.of(loads)
        let gross = totals.totalRate
        let miles = totals.totalMiles
        let count = totals.loadCount
        let best = weeks.max { $0.gross < $1.gross }
        return AnalyticsSummary(
            totalLoads: count,
            totalGross: gross,
            totalMiles: miles,
            avgRpm: miles > 0 ? gross / miles : 0,
            avgPerLoad: count > 0 ? gross / Double(count) : 0,
            bestWeek: best
        )
    }

    public static func weekChipLabel(_ ref: WeekRef, calendar: TruckingWeek, locale: Locale) -> String {
        guard let start = calendar.startDate(of: ref), let end = calendar.endDate(of: ref) else {
            return "W\(ref.weekNumber)"
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar.calendar
        formatter.timeZone = calendar.calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("dMMM")
        let left = formatter.string(from: start)
            .replacingOccurrences(of: ".", with: "")
            .lowercased(with: locale)
        let right = formatter.string(from: end)
            .replacingOccurrences(of: ".", with: "")
            .lowercased(with: locale)
        return "\(left) — \(right)"
    }

    public static func recentWeeks(_ count: Int, now: Date, calendar: TruckingWeek) -> [WeekRef] {
        let safe = max(1, count)
        let current = calendar.currentWeek(now: now)
        let oldest = calendar.shift(current, by: -(safe - 1))
        return (0..<safe).map { calendar.shift(oldest, by: $0) }
    }

    /// A week belongs to the month that contains its last day.
    public static func weeksEnding(inMonth month: Int, year: Int, calendar: TruckingWeek) -> [WeekRef] {
        guard let start = day(year: year, month: month, day: 1, calendar: calendar),
              let dayRange = calendar.calendar.range(of: .day, in: .month, for: start)
        else { return [] }
        guard let end = day(year: year, month: month, day: dayRange.count, calendar: calendar) else {
            return []
        }
        return weeksEnding(from: start, through: end, calendar: calendar)
    }

    static func weeksEnding(from start: Date, through end: Date, calendar: TruckingWeek) -> [WeekRef] {
        let cal = calendar.calendar
        guard start <= end else { return [] }
        let lastWeekday = calendar.weekStart.lastCalendarWeekday
        let weekday = cal.component(.weekday, from: start)
        let daysUntilEnd = (lastWeekday - weekday + 7) % 7
        guard var cursor = cal.date(byAdding: .day, value: daysUntilEnd, to: start) else { return [] }
        var result: [WeekRef] = []
        while cursor <= end {
            result.append(calendar.week(for: cursor))
            guard let next = cal.date(byAdding: .day, value: 7, to: cursor) else { break }
            cursor = next
        }
        return result
    }

    public static func iso(_ date: Date, _ calendar: TruckingWeek) -> String {
        let cal = calendar.calendar
        let year = cal.component(.year, from: date)
        let month = cal.component(.month, from: date)
        let day = cal.component(.day, from: date)
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func date(from iso: String, calendar: TruckingWeek) -> Date? {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return day(year: parts[0], month: parts[1], day: parts[2], calendar: calendar)
    }

    private static func bounds(of weeks: [WeekRef], calendar: TruckingWeek) -> AnalyticsDateBounds? {
        guard let first = weeks.first, let last = weeks.last,
              let start = calendar.startDate(of: first),
              let end = calendar.endDate(of: last)
        else { return nil }
        return AnalyticsDateBounds(minDate: iso(start, calendar), maxDate: iso(end, calendar))
    }

    private static func monthBounds(month: Int, year: Int, calendar: TruckingWeek) -> AnalyticsDateBounds {
        let start = iso(day(year: year, month: month, day: 1, calendar: calendar) ?? Date(), calendar)
        let endDay = day(year: year, month: month, day: 1, calendar: calendar)
            .flatMap { calendar.calendar.range(of: .day, in: .month, for: $0)?.count } ?? 28
        let end = iso(day(year: year, month: month, day: endDay, calendar: calendar) ?? Date(), calendar)
        return AnalyticsDateBounds(minDate: start, maxDate: end)
    }

    private static func day(year: Int, month: Int, day: Int, calendar: TruckingWeek) -> Date? {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        return calendar.calendar.date(from: components).map { calendar.calendar.startOfDay(for: $0) }
    }
}
