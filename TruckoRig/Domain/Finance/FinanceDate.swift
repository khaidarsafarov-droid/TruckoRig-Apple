import Foundation

/// A business date: local `yyyy-MM-dd`, no time and no zone.
///
/// Stored dates are data, not instants, so every period and year filter compares these values
/// directly. Day arithmetic uses the proleptic Gregorian day number, so no `Calendar` or
/// `TimeZone` can move a record to another day.
public struct FinanceDate: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month),
              (1...Self.daysIn(month: month, year: year)).contains(day) else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    private init(unchecked year: Int, _ month: Int, _ day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Strict `yyyy-MM-dd` (exactly 10 characters, a real calendar day).
    public init?(iso raw: String) {
        let chars = Array(raw.utf8)
        guard chars.count == 10, chars[4] == 45, chars[7] == 45 else { return nil }
        func number(_ range: Range<Int>) -> Int? {
            var value = 0
            for index in range {
                let char = chars[index]
                guard char >= 48 && char <= 57 else { return nil }
                value = value * 10 + Int(char - 48)
            }
            return value
        }
        guard let year = number(0..<4), let month = number(5..<7), let day = number(8..<10) else { return nil }
        self.init(year: year, month: month, day: day)
    }

    public var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public var description: String { iso }

    /// Days since 1970-01-01.
    public var dayNumber: Int {
        let adjustedYear = month <= 2 ? year - 1 : year
        let era = (adjustedYear >= 0 ? adjustedYear : adjustedYear - 399) / 400
        let yearOfEra = adjustedYear - era * 400
        let shiftedMonth = month > 2 ? month - 3 : month + 9
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    public init(dayNumber: Int) {
        let shifted = dayNumber + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        self.init(unchecked: year, month, day)
    }

    public func adding(days: Int) -> FinanceDate { FinanceDate(dayNumber: dayNumber + days) }

    /// First day of the month `months` after this date's month.
    public func firstOfMonth(adding months: Int = 0) -> FinanceDate {
        let index = month - 1 + months
        let yearShift = index >= 0 ? index / 12 : (index - 11) / 12
        let newMonth = index - yearShift * 12 + 1
        return FinanceDate(unchecked: year + yearShift, newMonth, 1)
    }

    public var lastOfMonth: FinanceDate {
        FinanceDate(unchecked: year, month, Self.daysIn(month: month, year: year))
    }

    /// ISO weekday: Monday = 1 ... Sunday = 7.
    public var isoWeekday: Int {
        // 1970-01-01 was a Thursday (4).
        let value = (dayNumber % 7 + 7) % 7
        return (value + 3) % 7 + 1
    }

    public static func < (lhs: FinanceDate, rhs: FinanceDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    public static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2:
            let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            return leap ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    /// Calendar date of an instant in `zone` (the device zone at the moment of conversion).
    public static func of(epochMillis: Int64, zone: TimeZone) -> FinanceDate {
        of(date: Date(timeIntervalSince1970: Double(epochMillis) / 1000), zone: zone)
    }

    public static func of(date: Date, zone: TimeZone = .current) -> FinanceDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return FinanceDate(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
            ?? FinanceDate(unchecked: 1970, 1, 1)
    }

    /// Noon on this day in `zone`. UI pickers bind to a `Date`; noon never crosses a day on DST.
    public func noon(in zone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = 12
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: Double(dayNumber) * 86_400 + 43_200)
    }
}

/// The loads week-start setting, by name (`MONDAY` ... `SUNDAY`), matching Android `DayOfWeek`.
public enum FinanceWeekStart: String, CaseIterable, Sendable {
    case monday = "MONDAY"
    case tuesday = "TUESDAY"
    case wednesday = "WEDNESDAY"
    case thursday = "THURSDAY"
    case friday = "FRIDAY"
    case saturday = "SATURDAY"
    case sunday = "SUNDAY"

    /// ISO weekday: Monday = 1 ... Sunday = 7.
    public var isoWeekday: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }

    /// `Calendar` weekday: Sunday = 1 ... Saturday = 7.
    public init(calendarWeekday: Int) {
        let iso = calendarWeekday == 1 ? 7 : max(1, min(7, calendarWeekday - 1))
        self = Self.allCases[iso - 1]
    }

    public func weekStart(of date: FinanceDate) -> FinanceDate {
        date.adding(days: -((date.isoWeekday - isoWeekday + 7) % 7))
    }
}
