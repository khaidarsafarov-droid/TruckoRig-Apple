import Foundation
import Observation

/// A driver expense that is not diesel, a paycheck, maintenance or a load penalty.
///
/// Tolls, scales, parking, lumper, wash, supplies and showers live here. Money is whole cents and
/// the business date is a local `yyyy-MM-dd` string, so neither drifts with float math or a zone
/// change. `createdAt` is set once; edits only move `updatedAt`.
@Observable
final class MiscExpense: Identifiable {
    var id: UUID
    var amountCents: Int64
    var expenseDescription: String
    /// Local `yyyy-MM-dd`. Never recomputed from an instant.
    var dateISO: String
    var category: ExpenseCategory
    var reimbStatus: ReimbursementStatus
    /// The linked load's id, when the driver attached one.
    var loadId: UUID?
    /// Bare file name in the receipts folder (`MediaStore`). Never a path.
    var receiptFileName: String?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        amountCents: Int64,
        expenseDescription: String,
        dateISO: String,
        category: ExpenseCategory = .other,
        reimbStatus: ReimbursementStatus = .none,
        loadId: UUID? = nil,
        receiptFileName: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.amountCents = amountCents
        self.expenseDescription = expenseDescription
        self.dateISO = FinanceDate(iso: dateISO)?.iso ?? FinanceDate.of(date: createdAt).iso
        self.category = category
        self.reimbStatus = reimbStatus
        self.loadId = loadId
        self.receiptFileName = ExpenseRecordRules.receiptName(receiptFileName)
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Legacy shape (Double dollars, a picker `Date`). Converts once, at creation.
    convenience init(
        id: UUID = UUID(),
        amount: Double,
        expenseDescription: String,
        date: Date = Date(),
        receiptFileName: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.init(
            id: id,
            amountCents: FinanceMetrics.cents(fromDollars: amount),
            expenseDescription: expenseDescription,
            dateISO: FinanceDate.of(date: date).iso,
            receiptFileName: receiptFileName,
            createdAt: updatedAt,
            updatedAt: updatedAt
        )
    }

    var amount: Double { Double(amountCents) / 100 }

    var financeDate: FinanceDate { FinanceDate(iso: dateISO) ?? FinanceDate.of(date: createdAt) }

    /// Noon of the business date in the device zone, for pickers and display only.
    var date: Date { financeDate.noon() }

    var isOutOfPocket: Bool { reimbStatus.isOutOfPocket }
}

/// One manual per-diem day. `included` forces the day on; otherwise the day is forced off.
struct PerDiemOverride: Identifiable, Equatable {
    var isoDate: String
    var included: Bool

    var id: String { isoDate }
}
