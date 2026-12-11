import Foundation

/// Where the year's tax income came from.
public struct TaxIncome: Equatable, Sendable {
    public var incomeCents: Int64
    public var driverType: DriverType
    public var paycheckCount = 0
    public var paychecksGrossCents: Int64 = 0
    public var paychecksNetCents: Int64 = 0
    /// Paychecks in the year with no gross (or gross 0).
    public var missingGrossCount = 0
    public var missingGrossNetCents: Int64 = 0
    /// True when `missingGrossNetCents` was added to income (the driver allowed the net fallback).
    public var netFallbackUsed = false
    public var loadGrossCents: Int64 = 0
    public var loadPenaltiesCents: Int64 = 0

    public init(incomeCents: Int64, driverType: DriverType) {
        self.incomeCents = incomeCents
        self.driverType = driverType
    }
}

/// Paychecks that land in a different year on Taxes (cash basis) than on Salary.
public struct YearShifts: Equatable, Sendable {
    public var movedInCount: Int
    public var movedInCents: Int64
    public var movedOutCount: Int
    public var movedOutCents: Int64

    public init(movedInCount: Int = 0, movedInCents: Int64 = 0, movedOutCount: Int = 0, movedOutCents: Int64 = 0) {
        self.movedInCount = movedInCount
        self.movedInCents = movedInCents
        self.movedOutCount = movedOutCount
        self.movedOutCents = movedOutCents
    }

    public var isEmpty: Bool { movedInCount == 0 && movedOutCount == 0 }
}

/// Deductions of a tax year, from `FinanceMetrics` (fuel fillDate, maintenance serviceDate, expenses status none).
public struct TaxDeductions: Equatable, Sendable {
    public var fuelCents: Int64
    public var maintenanceCents: Int64
    public var otherExpensesCents: Int64

    public init(fuelCents: Int64, maintenanceCents: Int64, otherExpensesCents: Int64) {
        self.fuelCents = fuelCents
        self.maintenanceCents = maintenanceCents
        self.otherExpensesCents = otherExpensesCents
    }

    public var totalCents: Int64 { fuelCents + maintenanceCents + otherExpensesCents }
}

/// Income and deduction rules shared with Android `TaxIncomeRules`.
public enum TaxIncomeRules {
    /// Cash basis: deposit date, else settlement date, else work-week end (`FinancePaycheck.taxDate`).
    public static func paycheckTaxDate(_ paycheck: FinancePaycheck) -> FinanceDate { paycheck.taxDate }

    /// Paychecks whose tax year differs from their Salary (week-end) year, seen from `year`:
    /// moved out = Salary puts them in `year`, Taxes in another year; moved in = the reverse.
    public static func yearShifts(_ records: FinanceRecords, year: Int) -> YearShifts {
        let out = records.paychecks.filter { $0.weekEndDate.year == year && $0.taxDate.year != year }
        let moved = records.paychecks.filter { $0.weekEndDate.year != year && $0.taxDate.year == year }
        return YearShifts(
            movedInCount: moved.count,
            movedInCents: moved.reduce(0) { $0 + incomeBasisCents($1) },
            movedOutCount: out.count,
            movedOutCents: out.reduce(0) { $0 + incomeBasisCents($1) }
        )
    }

    private static func incomeBasisCents(_ paycheck: FinancePaycheck) -> Int64 {
        if let gross = paycheck.grossCents, gross > 0 { return gross }
        return paycheck.netCents
    }

    public static func yearWindow(_ year: Int) -> FinanceWindow {
        let first = FinanceDate(year: year, month: 1, day: 1) ?? FinanceDate(dayNumber: 0)
        let last = FinanceDate(year: year, month: 12, day: 31) ?? first
        return FinanceWindow(start: first, end: last)
    }

    public static func deductions(_ records: FinanceRecords, year: Int) -> TaxDeductions {
        let totals = FinanceMetrics.taxDeductions(records, year: year)
        return TaxDeductions(
            fuelCents: totals.dieselCents,
            maintenanceCents: totals.maintenanceCents,
            otherExpensesCents: totals.miscCents
        )
    }

    /// Leased / W-2: paychecks dated in `year`; a paycheck without gross is never silently replaced
    /// by its net unless `allowNetFallback`. Own authority: load gross minus penalties by delivery date.
    public static func income(
        _ records: FinanceRecords,
        year: Int,
        driverType: DriverType,
        allowNetFallback: Bool
    ) -> TaxIncome {
        let checks = records.paychecks.filter { paycheckTaxDate($0).year == year }
        let withGross = checks.filter { ($0.grossCents ?? 0) > 0 }
        let missing = checks.filter { ($0.grossCents ?? 0) <= 0 }
        let grossSum = withGross.reduce(Int64(0)) { $0 + ($1.grossCents ?? 0) }
        let missingNet = missing.reduce(Int64(0)) { $0 + $1.netCents }
        var result = TaxIncome(incomeCents: 0, driverType: driverType)
        result.paycheckCount = checks.count
        result.paychecksGrossCents = grossSum
        result.paychecksNetCents = checks.reduce(0) { $0 + $1.netCents }
        result.missingGrossCount = missing.count
        result.missingGrossNetCents = missingNet
        switch driverType {
        case .ownerOperatorAuthority:
            let totals = FinanceMetrics.totals(records, yearWindow(year))
            result.incomeCents = totals.grossCents - totals.penaltiesCents
            result.loadGrossCents = totals.grossCents
            result.loadPenaltiesCents = totals.penaltiesCents
            result.missingGrossCount = 0
            result.missingGrossNetCents = 0
        case .ownerOperatorLeased, .companyW2:
            let fallback = allowNetFallback && !missing.isEmpty
            result.incomeCents = grossSum + (fallback ? missingNet : 0)
            result.netFallbackUsed = fallback
        }
        return result
    }
}
