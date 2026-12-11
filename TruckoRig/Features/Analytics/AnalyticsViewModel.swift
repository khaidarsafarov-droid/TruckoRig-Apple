import Foundation
import Observation

/// «Мои цифры» (My numbers): Week | 12 Wks (default) | Month | Quarter | YTD | All with a stepper.
/// Windows, buckets and every figure come from `FinanceMetrics` (Android parity vectors).
@Observable
final class AnalyticsViewModel {
    var kind: FinancePeriodKind = .twelveWeeks
    var anchor: FinanceDate = FinanceDate.of(date: Date())
    var step = 0

    static let periods: [FinancePeriodKind] = [.week, .twelveWeeks, .month, .quarter, .ytd, .all]

    func select(_ kind: FinancePeriodKind, today: FinanceDate) {
        self.kind = kind
        anchor = today
        step = 0
    }

    /// The stepper's year picker: a past year lands on its last day, the current year on today.
    func jump(toYear year: Int, today: FinanceDate) {
        anchor = year < today.year ? (FinanceDate(year: year, month: 12, day: 31) ?? today) : today
        step = 0
    }

    func page(_ records: FinanceRecords, weekStart: FinanceWeekStart) -> MyNumbersPage {
        MyNumbersPage.build(records, kind: kind, anchor: anchor, step: step, weekStart: weekStart)
    }

    /// Next is allowed only while the window ends before today.
    func canGoForward(_ page: MyNumbersPage, today: FinanceDate) -> Bool {
        kind != .all && page.window.end < today
    }

    /// File-name slug for the export, e.g. `12wk_2026-09-21`.
    func exportSlug(_ page: MyNumbersPage) -> String {
        kind == .all ? "all" : "\(kind.rawValue)_\(page.window.start.iso)"
    }
}

/// Labels for periods and chart buckets on My numbers.
enum AnalyticsFormat {

    static func label(_ kind: FinancePeriodKind) -> String {
        switch kind {
        case .week: return String(localized: "analytics.period.week")
        case .twelveWeeks: return String(localized: "analytics.period.12")
        case .month: return String(localized: "analytics.period.month")
        case .quarter: return String(localized: "analytics.period.quarter")
        case .ytd: return String(localized: "analytics.period.ytd")
        case .all: return String(localized: "analytics.period.all")
        }
    }

    static func title(_ kind: FinancePeriodKind, window: FinanceWindow, today: FinanceDate) -> String {
        switch kind {
        case .week: return ExpenseFormat.title(.week, window: window, today: today)
        case .month: return ExpenseFormat.title(.month, window: window, today: today)
        case .ytd: return ExpenseFormat.title(.ytd, window: window, today: today)
        case .all: return String(localized: "analytics.period.all")
        case .quarter:
            let quarter = (window.start.month - 1) / 3 + 1
            return "Q\(quarter) \(window.start.year)"
        case .twelveWeeks:
            return string(window.start, "MMMd") + " – " + string(window.end, "MMMd")
        }
    }

    /// Day buckets for Week ("Mon 7"), months for All ("Dec 26"), else the week start ("Dec 7").
    static func bucketLabel(_ bucket: FinanceBucket, kind: FinancePeriodKind) -> String {
        switch kind {
        case .week: return string(bucket.from, "EEEd")
        case .all: return string(bucket.from, "MMMyy")
        default: return string(bucket.from, "MMMd")
        }
    }

    static func string(_ date: FinanceDate, _ template: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLocale.locale
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date.noon())
    }

    static func money(_ cents: Int64) -> String {
        USMoneyFormat.currency(Double(cents) / 100)
    }

    static func perMile(_ cents: Int64?, system: MeasurementSystem) -> String {
        guard let cents else { return "—" }
        return USMoneyFormat.rpmPerMile(Double(cents) / 100, system: system)
    }

    /// "+18.9%" / "−4.0%".
    static func delta(_ tenths: Int64) -> String {
        let sign = tenths > 0 ? "+" : (tenths < 0 ? "−" : "")
        let magnitude = tenths.magnitude
        return "\(sign)\(magnitude / 10).\(magnitude % 10)%"
    }

    /// Short weekday name for an ISO weekday (1 = Monday).
    static func weekday(_ iso: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = AppLocale.locale
        let symbols = calendar.shortWeekdaySymbols
        return symbols[iso % 7]
    }
}
