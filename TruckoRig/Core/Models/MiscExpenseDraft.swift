import Foundation

/// What the Add/Edit sheet saves. Money is cents and the date a business date.
struct MiscExpenseDraft: Equatable {
    var amountCents: Int64
    var description: String
    var date: FinanceDate
    var category: ExpenseCategory
    var reimbStatus: ReimbursementStatus
    var loadId: UUID?
    var receiptFileName: String?
}
