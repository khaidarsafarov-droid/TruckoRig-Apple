import Foundation

/// Year, month, and maintenance cost per mile for the history tab.
public struct MaintenanceSpendSummary: Equatable, Sendable {
    public var yearTotal: Double
    public var monthTotal: Double
    public var yearMiles: Double
    public var monthMiles: Double
    public var yearPerMile: Double?
    public var monthPerMile: Double?

    public init(
        yearTotal: Double,
        monthTotal: Double,
        yearMiles: Double,
        monthMiles: Double,
        yearPerMile: Double?,
        monthPerMile: Double?
    ) {
        self.yearTotal = yearTotal
        self.monthTotal = monthTotal
        self.yearMiles = yearMiles
        self.monthMiles = monthMiles
        self.yearPerMile = yearPerMile
        self.monthPerMile = monthPerMile
    }
}

public enum MaintenanceSpend {
    public static func summary(
        entries: [MaintenanceArchiveEntry],
        loads: [MaintenanceMileage.LoadInput],
        today: Date,
        calendar: Calendar
    ) -> MaintenanceSpendSummary {
        let todayISO = MaintenanceMileage.isoDay(today, calendar: calendar)
        let year = String(todayISO.prefix(4))
        let month = String(todayISO.prefix(7))
        let yearTotal = dollars(entries.filter { $0.serviceDate.hasPrefix(year) })
        let monthTotal = dollars(entries.filter { $0.serviceDate.hasPrefix(month) })
        let yearMiles = miles(loads, prefix: year, calendar: calendar)
        let monthMiles = miles(loads, prefix: month, calendar: calendar)
        return MaintenanceSpendSummary(
            yearTotal: yearTotal,
            monthTotal: monthTotal,
            yearMiles: yearMiles,
            monthMiles: monthMiles,
            yearPerMile: perMile(yearTotal, yearMiles),
            monthPerMile: perMile(monthTotal, monthMiles)
        )
    }

    /// Sales tax and fees the line parser skipped, when the lines add up to less than the total.
    public static func uncountedFees(items: [ServiceReceiptLine], total: Double?) -> Double? {
        guard let total, total > 0, !items.isEmpty else { return nil }
        let lineCents = items.reduce(Int64(0)) { $0 + MoneyCents.fromDollars($1.amount).cents }
        let totalCents = MoneyCents.fromDollars(total).cents
        let gap = totalCents - lineCents
        guard gap >= 1 else { return nil }
        return MoneyCents(cents: gap).dollars
    }

    private static func dollars(_ entries: [MaintenanceArchiveEntry]) -> Double {
        entries.reduce(MoneyCents.zero) { $0 + $1.amount }.dollars
    }

    private static func perMile(_ dollars: Double, _ miles: Double) -> Double? {
        guard miles > 0 else { return nil }
        return dollars / miles
    }

    private static func miles(
        _ loads: [MaintenanceMileage.LoadInput],
        prefix: String,
        calendar: Calendar
    ) -> Double {
        var seen = Set<String>()
        var total: Int64 = 0
        for load in loads {
            let counted = MaintenanceMileage.milesAsLong(load.miles)
            if counted <= 0 { continue }
            guard let end = MaintenanceMileage.resolveEndDate(load, calendar: calendar) else { continue }
            if !end.hasPrefix(prefix) { continue }
            let key = load.tripId.isEmpty ? load.id : load.tripId
            if !seen.insert(key).inserted { continue }
            total += counted
        }
        return Double(total)
    }
}
