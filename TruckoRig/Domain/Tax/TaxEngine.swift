import Foundation

/// How the driver is paid (backup key `driverType`).
public enum DriverType: String, CaseIterable, Sendable, Codable {
    /// 1099 leased-on / settlement driver: income = paycheck gross.
    case ownerOperatorLeased = "owner_operator_leased"
    /// Own authority / broker-direct: income = load gross minus penalties by delivery date.
    case ownerOperatorAuthority = "owner_operator_authority"
    /// Company W-2 driver: summary only, no Schedule C / SE tax estimate.
    case companyW2 = "company_w2"

    public init?(key raw: String?) {
        guard let raw, let value = DriverType(rawValue: raw.trimmingCharacters(in: .whitespaces).lowercased()) else {
            return nil
        }
        self = value
    }

    public var key: String { rawValue }

    /// Default when the driver never picked one: loads but no paychecks = own authority.
    public static func inferred(hasLoads: Bool, hasPaychecks: Bool) -> DriverType {
        hasLoads && !hasPaychecks ? .ownerOperatorAuthority : .ownerOperatorLeased
    }
}

/// Yearly inputs, integer cents. `perDiemCents` is the deductible (80%) amount.
public struct TaxInput: Equatable, Sendable {
    public var year: Int
    public var filingStatus: FilingStatus
    public var driverType: DriverType
    public var incomeCents: Int64
    public var fuelCents: Int64
    public var maintenanceCents: Int64
    public var otherExpensesCents: Int64
    public var perDiemCents: Int64

    public init(
        year: Int,
        filingStatus: FilingStatus = .single,
        driverType: DriverType = .ownerOperatorLeased,
        incomeCents: Int64,
        fuelCents: Int64 = 0,
        maintenanceCents: Int64 = 0,
        otherExpensesCents: Int64 = 0,
        perDiemCents: Int64 = 0
    ) {
        self.year = year
        self.filingStatus = filingStatus
        self.driverType = driverType
        self.incomeCents = incomeCents
        self.fuelCents = fuelCents
        self.maintenanceCents = maintenanceCents
        self.otherExpensesCents = otherExpensesCents
        self.perDiemCents = perDiemCents
    }
}

/// Every IRS line item rounded half-up to the cent; `totalEstimatedTaxCents` = `seTaxCents` + `federalIncomeTaxCents`.
public struct TaxResult: Equatable, Sendable {
    public var tableYear: Int
    /// True when the year is newer than the latest bundled table (banner "Using 2026 IRS rates ...").
    public var usesLatestTable: Bool
    /// Company W-2: only the paycheck summary is shown; every tax line is 0.
    public var summaryOnly: Bool
    public var deductionsCents: Int64
    public var scheduleCProfitCents: Int64
    public var seEarningsCents: Int64
    public var oasdiCents: Int64
    public var medicareCents: Int64
    public var addlMedicareCents: Int64
    /// OASDI + Medicare + Additional Medicare.
    public var seTaxCents: Int64
    public var halfSeDeductionCents: Int64
    public var standardDeductionCents: Int64
    public var taxableIncomeCents: Int64
    public var federalIncomeTaxCents: Int64
    public var totalEstimatedTaxCents: Int64
}

/// Shared federal estimate (Schedule C + Schedule SE + 1040 brackets), identical to Android `TaxEngine`
/// and checked by `tax_engine_vectors_v1.json`. Not included: QBI, credits, state tax, other income.
public enum TaxEngine {
    private static let basisPoints: Int64 = 10_000
    private static let seShareBp: Int64 = 9_235
    private static let oasdiBp: Int64 = 1_240
    private static let medicareBp: Int64 = 290
    private static let addlMedicareBp: Int64 = 90
    private static let seMinEarningsCents: Int64 = 40_000

    /// round(a × num / den) half-up, for a ≥ 0.
    public static func mulHalfUp(_ value: Int64, _ num: Int64, _ den: Int64) -> Int64 {
        (value * num + den / 2) / den
    }

    public static func estimate(_ input: TaxInput) -> TaxResult {
        let table = TaxTables.table(for: input.year, status: input.filingStatus)
        let latest = input.year > TaxTables.latestYear
        let deductions = input.fuelCents + input.maintenanceCents + input.otherExpensesCents
        if input.driverType == .companyW2 {
            return TaxResult(
                tableYear: table.year, usesLatestTable: latest, summaryOnly: true,
                deductionsCents: 0, scheduleCProfitCents: 0, seEarningsCents: 0, oasdiCents: 0,
                medicareCents: 0, addlMedicareCents: 0, seTaxCents: 0, halfSeDeductionCents: 0,
                standardDeductionCents: table.standardDeductionCents, taxableIncomeCents: 0,
                federalIncomeTaxCents: 0, totalEstimatedTaxCents: 0
            )
        }
        let profit = max(0, input.incomeCents - deductions - input.perDiemCents)
        let seEarnings = mulHalfUp(profit, seShareBp, basisPoints)
        let seApplies = seEarnings >= seMinEarningsCents
        let oasdi = seApplies ? mulHalfUp(min(seEarnings, table.oasdiWageBaseCents), oasdiBp, basisPoints) : 0
        let medicare = seApplies ? mulHalfUp(seEarnings, medicareBp, basisPoints) : 0
        let base = oasdi + medicare
        // Half of OASDI + Medicare only; the 0.9% Additional Medicare is never deductible.
        let halfSe = mulHalfUp(base, 1, 2)
        let addl = seApplies
            ? mulHalfUp(max(0, seEarnings - table.addlMedicareThresholdCents), addlMedicareBp, basisPoints)
            : 0
        let taxable = max(0, profit - halfSe - table.standardDeductionCents)
        let federal = bracketTaxCents(taxable, brackets: table.brackets)
        let seTax = base + addl
        return TaxResult(
            tableYear: table.year, usesLatestTable: latest, summaryOnly: false,
            deductionsCents: deductions, scheduleCProfitCents: profit, seEarningsCents: seEarnings,
            oasdiCents: oasdi, medicareCents: medicare, addlMedicareCents: addl, seTaxCents: seTax,
            halfSeDeductionCents: halfSe, standardDeductionCents: table.standardDeductionCents,
            taxableIncomeCents: taxable, federalIncomeTaxCents: federal, totalEstimatedTaxCents: seTax + federal
        )
    }

    /// Progressive brackets: Σ portion × rate, rounded half-up once at the end.
    public static func bracketTaxCents(_ taxableCents: Int64, brackets: [TaxBracket]) -> Int64 {
        var acc: Int64 = 0
        var lower: Int64 = 0
        for bracket in brackets {
            if taxableCents <= lower { break }
            let upper = bracket.upToCents ?? Int64.max
            acc += (min(taxableCents, upper) - lower) * bracket.rateBp
            lower = upper
        }
        return mulHalfUp(acc, 1, basisPoints)
    }

    // MARK: - Per diem

    /// IRS special transportation M&IE rate went from $69 to $80 on this date (Notice 2024-68).
    public static let perDiemRateChange = FinanceDate(dayNumber: 19_997) // 2024-10-01
    public static let perDiemOldCents: Int64 = 6_900
    public static let perDiemCurrentCents: Int64 = 8_000
    private static let perDiemDeductibleBp: Int64 = 8_000

    /// Full daily rate for `date`.
    public static func perDiemRateCents(_ date: FinanceDate) -> Int64 {
        date < perDiemRateChange ? perDiemOldCents : perDiemCurrentCents
    }

    /// DOT hours-of-service drivers deduct 80%: $55.20 before Oct 1 2024, $64.00 after.
    public static func perDiemDeductibleCents(_ date: FinanceDate) -> Int64 {
        mulHalfUp(perDiemRateCents(date), perDiemDeductibleBp, basisPoints)
    }

    public struct PerDiemTotals: Equatable, Sendable {
        public var days: Int
        public var fullCents: Int64
        public var deductibleCents: Int64
    }

    public static func perDiemTotals<S: Sequence>(_ dates: S) -> PerDiemTotals where S.Element == FinanceDate {
        let unique = Set(dates)
        return PerDiemTotals(
            days: unique.count,
            fullCents: unique.reduce(0) { $0 + perDiemRateCents($1) },
            deductibleCents: unique.reduce(0) { $0 + perDiemDeductibleCents($1) }
        )
    }

    /// One load's on-duty interval (pickup through its own finish).
    public struct DutyInterval: Equatable, Sendable {
        public var start: FinanceDate
        public var end: FinanceDate

        public init(start: FinanceDate, end: FinanceDate) {
            self.start = start
            self.end = end
        }
    }

    /// On-duty days of `year`: each interval from pickup through min(own finish, next pickup), never
    /// after `today`, every calendar day once, then clipped to Jan 1–Dec 31. Intervals come from all
    /// loads that overlap the year, never from the reporting week-year.
    public static func perDiemDays(_ intervals: [DutyInterval], year: Int, today: FinanceDate) -> Set<FinanceDate> {
        // Stable sort by start, like Kotlin `sortedBy`.
        let ordered = intervals.enumerated()
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map(\.element)
        guard let first = FinanceDate(year: year, month: 1, day: 1),
              let last = FinanceDate(year: year, month: 12, day: 31) else { return [] }
        var out = Set<FinanceDate>()
        for (index, interval) in ordered.enumerated() {
            if interval.start > today { continue }
            let own = interval.end < interval.start ? interval.start : interval.end
            let next = index + 1 < ordered.count ? ordered[index + 1].start : nil
            let finish: FinanceDate
            if let next, next > interval.start, next < own {
                finish = next
            } else {
                finish = own
            }
            let stop = min(finish, today, last)
            var day = max(interval.start, first)
            while day <= stop {
                out.insert(day)
                day = day.adding(days: 1)
            }
        }
        return out
    }
}
