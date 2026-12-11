import Foundation

/// The driver's tax profile (DB `tax_profile`, backup `taxProfile`), Android `TaxSettings`.
/// `driverType` nil = inferred from the data; `allowNetFallback` nil = never decided
/// (then on when a paycheck in the year has no gross).
public struct TaxSettings: Equatable, Sendable {
    public var driverType: DriverType?
    public var filingStatus: FilingStatus
    public var allowNetFallback: Bool?
    public var quarterlyMode: QuarterlyMode
    /// Total federal tax (1040 line 22 + SE tax) in cents, keyed by the year it was owed for.
    public var priorYearTaxCentsByYear: [Int: Int64]
    /// True when that year's AGI was over $150,000 (safe harbor becomes 110%).
    public var priorYearHighAgiByYear: [Int: Bool]

    public init(
        driverType: DriverType? = nil,
        filingStatus: FilingStatus = .single,
        allowNetFallback: Bool? = nil,
        quarterlyMode: QuarterlyMode = .actualYtd,
        priorYearTaxCentsByYear: [Int: Int64] = [:],
        priorYearHighAgiByYear: [Int: Bool] = [:]
    ) {
        self.driverType = driverType
        self.filingStatus = filingStatus
        self.allowNetFallback = allowNetFallback
        self.quarterlyMode = quarterlyMode
        self.priorYearTaxCentsByYear = priorYearTaxCentsByYear
        self.priorYearHighAgiByYear = priorYearHighAgiByYear
    }

    /// Prior-year tax used for `taxYear`'s safe harbor (the year before it).
    public func priorYearTax(for taxYear: Int) -> Int64? { priorYearTaxCentsByYear[taxYear - 1] }

    public func priorYearHighAgi(for taxYear: Int) -> Bool { priorYearHighAgiByYear[taxYear - 1] == true }

    /// Stores (or clears, when `taxCents` is nil) the prior-year tax for `taxYear` under `taxYear - 1`.
    public func settingPriorYear(taxYear: Int, taxCents: Int64?, highAgi: Bool) -> TaxSettings {
        var next = self
        next.priorYearTaxCentsByYear[taxYear - 1] = taxCents
        next.priorYearHighAgiByYear[taxYear - 1] = highAgi
        return next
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
    /// 1040-ES plan; nil for company W-2 (summary only).
    public var plan: QuarterlyPlan?
    /// Payments recorded for `year`.
    public var payments: [TaxPayment]
    /// Paychecks counted in a different year here (cash basis) than on Salary.
    public var yearShifts: YearShifts
    /// Days added by hand on the per-diem calendar (export source "Manual").
    public var manualPerDiemDates: Set<String>

    public var summaryOnly: Bool { driverType == .companyW2 }

    public static func compute(
        records: FinanceRecords,
        loads: [LoadSummary],
        year: Int,
        profile: TaxSettings,
        payments: [TaxPayment] = [],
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
        let todayDate = FinanceDate.of(date: today, zone: calendar.timeZone)
        let mine = payments.filter { $0.taxYear == year }
        let plan: QuarterlyPlan? = result.summaryOnly ? nil : TaxQuarterlyPlanner.plan(
            taxYear: year,
            mode: profile.quarterlyMode,
            ytdTaxCents: result.totalEstimatedTaxCents,
            priorYearTaxCents: profile.priorYearTax(for: year),
            priorYearHighAgi: profile.priorYearHighAgi(for: year),
            payments: mine,
            today: todayDate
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
            nextDeadline: QuarterlyTaxDates.next(today: todayDate),
            plan: plan,
            payments: mine,
            yearShifts: TaxIncomeRules.yearShifts(records, year: year),
            manualPerDiemDates: overrides.included.filter { !auto.contains($0) }
        )
    }
}
