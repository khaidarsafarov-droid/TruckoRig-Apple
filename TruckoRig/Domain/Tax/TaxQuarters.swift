import Foundation

/// Next estimated-tax due date (Form 1040-ES), counted in calendar days; due day itself = 0.
public struct QuarterlyDeadline: Equatable, Sendable {
    public var taxYear: Int
    public var quarter: Int
    public var date: FinanceDate
    public var daysUntil: Int
}

/// 1040-ES due dates, same rule as Android `QuarterlyTaxDates`: Q1 Apr 15, Q2 Jun 15, Q3 Sep 15,
/// Q4 Jan 15 of the next year. A date on a weekend or a federal holiday (MLK Day, DC Emancipation
/// Day observed, Juneteenth observed, Labor Day) moves to the next business day. Pure date math.
public enum QuarterlyTaxDates {
    public static func nominal(taxYear: Int, quarter: Int) -> FinanceDate {
        let parts: (Int, Int, Int)
        switch quarter {
        case 1: parts = (taxYear, 4, 15)
        case 2: parts = (taxYear, 6, 15)
        case 3: parts = (taxYear, 9, 15)
        default: parts = (taxYear + 1, 1, 15)
        }
        return FinanceDate(year: parts.0, month: parts.1, day: parts.2) ?? FinanceDate(dayNumber: 0)
    }

    public static func dueDate(taxYear: Int, quarter: Int) -> FinanceDate {
        businessDayOnOrAfter(nominal(taxYear: taxYear, quarter: quarter))
    }

    public static func next(today: FinanceDate) -> QuarterlyDeadline {
        var candidates: [(Int, Int, FinanceDate)] = []
        for year in [today.year - 1, today.year] {
            for quarter in 1...4 {
                candidates.append((year, quarter, dueDate(taxYear: year, quarter: quarter)))
            }
        }
        let hit = candidates.sorted { $0.2 < $1.2 }.first { $0.2 >= today } ?? candidates[candidates.count - 1]
        return QuarterlyDeadline(
            taxYear: hit.0,
            quarter: hit.1,
            date: hit.2,
            daysUntil: hit.2.dayNumber - today.dayNumber
        )
    }

    public static func businessDayOnOrAfter(_ date: FinanceDate) -> FinanceDate {
        var day = date
        while day.isoWeekday >= 6 || isFederalHoliday(day) {
            day = day.adding(days: 1)
        }
        return day
    }

    private static func observed(_ day: FinanceDate) -> FinanceDate {
        switch day.isoWeekday {
        case 6: return day.adding(days: -1)
        case 7: return day.adding(days: 1)
        default: return day
        }
    }

    /// `nth` Monday of `month` in `year`.
    private static func monday(_ nth: Int, month: Int, year: Int) -> FinanceDate {
        let first = FinanceDate(year: year, month: month, day: 1) ?? FinanceDate(dayNumber: 0)
        let offset = (8 - first.isoWeekday) % 7
        return first.adding(days: offset + (nth - 1) * 7)
    }

    public static func isFederalHoliday(_ day: FinanceDate) -> Bool {
        let year = day.year
        let mlk = monday(3, month: 1, year: year)
        let labor = monday(1, month: 9, year: year)
        let emancipation = observed(FinanceDate(year: year, month: 4, day: 16) ?? day)
        let juneteenth = observed(FinanceDate(year: year, month: 6, day: 19) ?? day)
        return day == mlk || day == labor || day == emancipation || day == juneteenth
    }
}
