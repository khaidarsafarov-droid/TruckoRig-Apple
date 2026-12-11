import SwiftUI

/// Week | Month (default) | YTD | All on the Other expenses screen.
enum ExpensePeriod: String, CaseIterable, Identifiable {
    case week
    case month
    case ytd
    case all

    var id: String { rawValue }

    var kind: FinancePeriodKind {
        switch self {
        case .week: return .week
        case .month: return .month
        case .ytd: return .ytd
        case .all: return .all
        }
    }

    var label: LocalizedStringKey {
        switch self {
        case .week: return "expense.period.week"
        case .month: return "expense.period.month"
        case .ytd: return "expense.period.ytd"
        case .all: return "expense.period.all"
        }
    }
}

/// Labels, icons and money text shared by the list, the editor and the exports.
enum ExpenseFormat {

    static func label(_ category: ExpenseCategory) -> String {
        switch category {
        case .tolls: return String(localized: "expense.category.tolls")
        case .scales: return String(localized: "expense.category.scales")
        case .parking: return String(localized: "expense.category.parking")
        case .lumper: return String(localized: "expense.category.lumper")
        case .wash: return String(localized: "expense.category.wash")
        case .supplies: return String(localized: "expense.category.supplies")
        case .showers: return String(localized: "expense.category.showers")
        case .other: return String(localized: "expense.category.other")
        }
    }

    static func symbol(_ category: ExpenseCategory) -> String {
        switch category {
        case .tolls: return "road.lanes"
        case .scales: return "scalemass"
        case .parking: return "parkingsign.circle"
        case .lumper: return "shippingbox"
        case .wash: return "drop"
        case .supplies: return "cart"
        case .showers: return "shower"
        case .other: return "ellipsis.circle"
        }
    }

    static func status(_ status: ReimbursementStatus) -> String {
        switch status {
        case .none: return String(localized: "expense.status.none")
        case .pending: return String(localized: "expense.status.pending")
        case .reimbursed: return String(localized: "expense.status.reimbursed")
        }
    }

    static func statusTint(_ status: ReimbursementStatus) -> Color {
        switch status {
        case .none: return .forestTextSecondary
        case .pending: return .forestWarning
        case .reimbursed: return .forestSuccess
        }
    }

    static func money(_ cents: Int64) -> String {
        Formatters.moneyPrecise(Double(cents) / 100)
    }

    /// "Dec 7 – 13", "December 2026", "2026 YTD" (a past year is just "2025"), "All time".
    static func title(_ period: ExpensePeriod, window: FinanceWindow, today: FinanceDate) -> String {
        let locale = AppLocale.locale
        switch period {
        case .week:
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.setLocalizedDateFormatFromTemplate("MMMd")
            return formatter.string(from: window.start.noon()) + " – " + formatter.string(from: window.end.noon())
        case .month:
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.setLocalizedDateFormatFromTemplate("yMMMM")
            return formatter.string(from: window.start.noon())
        case .ytd:
            let year = String(window.start.year)
            return window.start.year < today.year ? year : String(localized: "expense.period.ytdTitle \(year)")
        case .all:
            return String(localized: "expense.period.allTitle")
        }
    }

    static func shortDate(_ date: FinanceDate) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppLocale.locale
        formatter.setLocalizedDateFormatFromTemplate("EEEMMMd")
        return formatter.string(from: date.noon())
    }
}
