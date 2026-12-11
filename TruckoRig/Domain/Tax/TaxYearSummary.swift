import Foundation

/// Driver's tax profile. `driverType` nil = never picked (inferred from the data);
/// `allowNetFallback` nil = never decided (on when a paycheck in the year lacks gross).
public struct TaxProfile: Equatable, Sendable {
    public var driverType: DriverType?
    public var filingStatus: FilingStatus
    public var allowNetFallback: Bool?

    public init(driverType: DriverType? = nil, filingStatus: FilingStatus = .single, allowNetFallback: Bool? = nil) {
        self.driverType = driverType
        self.filingStatus = filingStatus
        self.allowNetFallback = allowNetFallback
    }
}

/// Everything the Taxes screen shows for one year, computed the same way as Android
/// `TaxTrackerViewModel.compute`.
public struct TaxYearSummary: Equatable, Sendable {
    public var year: Int
    public var driverType: DriverType
    public var driverTypeInferred: Bool
    public var filingStatus: FilingStatus
    public var allowNetFallback: Bool
    public var income: TaxIncome
    public var deductions: TaxDeductions
    /// On-duty dates from loads before manual edits.
    public var autoPerDiemDates: Set<String>
    /// On-duty dates after manual edits (calendar dots and the deduction).
    public var perDiemDates: Set<String>
    public var perDiem: TaxEngine.PerDiemTotals
    public var result: TaxResult
    public var nextDeadline: QuarterlyDeadline

    public var summaryOnly: Bool { driverType == .companyW2 }

    public static func compute(
        records: FinanceRecords,
        loads: [LoadSummary],
        year: Int,
        profile: TaxProfile,
        overrides: PerDiemOverrideSnapshot,
        today: Date,
        calendar: Calendar
    ) -> TaxYearSummary {
        let driverType = profile.driverType
            ?? DriverType.inferred(hasLoads: !records.loads.isEmpty, hasPaychecks: !records.paychecks.isEmpty)
        let strict = TaxIncomeRules.income(records, year: year, driverType: driverType, allowNetFallback: false)
        let allowFallback = profile.allowNetFallback ?? (strict.missingGrossCount > 0)
        let income = TaxIncomeRules.income(records, year: year, driverType: driverType, allowNetFallback: allowFallback)
        let deductions = TaxIncomeRules.deductions(records, year: year)
        let auto = PerDiemCalculator.uniqueOnDutyDates(loads: loads, year: year, today: today, calendar: calendar)
        let dates = PerDiemDayOverrides.apply(autoDates: auto, snapshot: overrides)
            .filter { $0.hasPrefix(String(format: "%04d-", year)) }
        let perDiem = PerDiemCalculator.totals(dates)
        let result = TaxEngine.estimate(
            TaxInput(
                year: year,
                filingStatus: profile.filingStatus,
                driverType: driverType,
                incomeCents: income.incomeCents,
                fuelCents: deductions.fuelCents,
                maintenanceCents: deductions.maintenanceCents,
                otherExpensesCents: deductions.otherExpensesCents,
                perDiemCents: perDiem.deductibleCents
            )
        )
        return TaxYearSummary(
            year: year,
            driverType: driverType,
            driverTypeInferred: profile.driverType == nil,
            filingStatus: profile.filingStatus,
            allowNetFallback: allowFallback,
            income: income,
            deductions: deductions,
            autoPerDiemDates: auto,
            perDiemDates: dates,
            perDiem: perDiem,
            result: result,
            nextDeadline: QuarterlyTaxDates.next(today: FinanceDate.of(date: today, zone: calendar.timeZone))
        )
    }
}
