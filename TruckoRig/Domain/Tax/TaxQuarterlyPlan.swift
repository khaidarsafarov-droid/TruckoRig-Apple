import Foundation

/// How the yearly target for 1040-ES payments is set; storage key is `key` (Android `QuarterlyMode`).
public enum QuarterlyMode: String, CaseIterable, Sendable {
    /// Target = this year's estimate from the data so far.
    case actualYtd = "actual_ytd"
    /// Target = last year's total tax (110% when last year's AGI was over $150,000).
    case safeHarbor = "safe_harbor"

    public var key: String { rawValue }

    /// Unknown or missing keys fall back to `actualYtd`.
    public init(key: String?) {
        let raw = key?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        self = QuarterlyMode(rawValue: raw) ?? .actualYtd
    }
}

/// One recorded 1040-ES payment. `paidDate` is `yyyy-MM-dd`.
public struct TaxPayment: Equatable, Sendable, Identifiable {
    public var id: String
    public var taxYear: Int
    public var quarter: Int
    public var amountCents: Int64
    public var paidDate: String
    public var confirmationNote: String

    public init(
        id: String,
        taxYear: Int,
        quarter: Int,
        amountCents: Int64,
        paidDate: String,
        confirmationNote: String = ""
    ) {
        self.id = id
        self.taxYear = taxYear
        self.quarter = quarter
        self.amountCents = amountCents
        self.paidDate = paidDate
        self.confirmationNote = confirmationNote
    }

    /// Android `BackupTaxPayment.isValid`.
    public var isValid: Bool {
        !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (1...4).contains(quarter) && taxYear > 0 && paidDate.count == 10
    }
}

/// Raw values match Android `QuarterStatus.name` (the vectors compare them).
public enum QuarterStatus: String, Sendable {
    case paid = "PAID"
    case due = "DUE"
    case pastDue = "PAST_DUE"
    case upcoming = "UPCOMING"
    case notRequired = "NOT_REQUIRED"
}

public struct QuarterPlan: Equatable, Sendable {
    public var quarter: Int
    public var dueDate: FinanceDate
    /// Equal share of the target: cum(q) − cum(q−1).
    public var installmentCents: Int64
    /// Payments recorded for this quarter.
    public var paidCents: Int64
    /// Catch-up still owed by this due date: max(0, cum(q) − paid in quarters 1...q).
    public var owedCents: Int64
    public var status: QuarterStatus
}

public struct QuarterlyPlan: Equatable, Sendable {
    public var taxYear: Int
    public var mode: QuarterlyMode
    public var targetCents: Int64
    public var paidCents: Int64
    public var remainingCents: Int64
    /// Target under $1,000: no underpayment penalty, so no payment is required.
    public var notRequired: Bool
    /// Safe harbor chosen but last year's tax was never entered.
    public var missingPriorYear: Bool
    public var quarters: [QuarterPlan]

    /// The quarter the card leads with: the first DUE or PAST_DUE one.
    public var focus: QuarterPlan? {
        quarters.first { $0.status == .pastDue } ?? quarters.first { $0.status == .due }
    }
}

/// Shared with Android `TaxQuarterlyPlanner`; cases in `tax_engine_vectors_v1.json` (op `quarterlyPlan`).
public enum TaxQuarterlyPlanner {
    public static let noPaymentThresholdCents: Int64 = 100_000

    public static func target(
        mode: QuarterlyMode,
        ytdTaxCents: Int64,
        priorYearTaxCents: Int64?,
        priorYearHighAgi: Bool
    ) -> Int64 {
        switch mode {
        case .actualYtd:
            return max(0, ytdTaxCents)
        case .safeHarbor:
            return TaxEngine.mulHalfUp(max(0, priorYearTaxCents ?? 0), priorYearHighAgi ? 110 : 100, 100)
        }
    }

    public static func plan(
        taxYear: Int,
        mode: QuarterlyMode,
        ytdTaxCents: Int64,
        priorYearTaxCents: Int64?,
        priorYearHighAgi: Bool,
        payments: [TaxPayment],
        today: FinanceDate
    ) -> QuarterlyPlan {
        let target = target(
            mode: mode,
            ytdTaxCents: ytdTaxCents,
            priorYearTaxCents: priorYearTaxCents,
            priorYearHighAgi: priorYearHighAgi
        )
        let mine = payments.filter { $0.taxYear == taxYear && (1...4).contains($0.quarter) }
        let paid = mine.reduce(Int64(0)) { $0 + $1.amountCents }
        let notRequired = target < noPaymentThresholdCents
        let cum = (0...4).map { TaxEngine.mulHalfUp(target, Int64($0), 4) }
        let due = (1...4).map { QuarterlyTaxDates.dueDate(taxYear: taxYear, quarter: $0) }
        let nextOpen = (1...4).first { !(due[$0 - 1] < today) }
        let quarters = (1...4).map { quarter -> QuarterPlan in
            let paidQ = mine.filter { $0.quarter == quarter }.reduce(Int64(0)) { $0 + $1.amountCents }
            let paidThrough = mine.filter { $0.quarter <= quarter }.reduce(Int64(0)) { $0 + $1.amountCents }
            let owed = max(0, cum[quarter] - paidThrough)
            let status: QuarterStatus
            if notRequired {
                status = .notRequired
            } else if owed == 0 {
                status = .paid
            } else if due[quarter - 1] < today {
                status = .pastDue
            } else if quarter == nextOpen {
                status = .due
            } else {
                status = .upcoming
            }
            return QuarterPlan(
                quarter: quarter,
                dueDate: due[quarter - 1],
                installmentCents: cum[quarter] - cum[quarter - 1],
                paidCents: paidQ,
                owedCents: notRequired ? 0 : owed,
                status: status
            )
        }
        return QuarterlyPlan(
            taxYear: taxYear,
            mode: mode,
            targetCents: target,
            paidCents: paid,
            remainingCents: max(0, target - paid),
            notRequired: notRequired,
            missingPriorYear: mode == .safeHarbor && priorYearTaxCents == nil,
            quarters: quarters
        )
    }
}
