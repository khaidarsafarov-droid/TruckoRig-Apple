import Foundation

/// One paycheck row of the Paychecks sheet (Android `AccountantWorkbookBuilder.PaycheckRow`).
public struct AccountantWorkbookPaycheck: Equatable, Sendable {
    public var weekEndDate: String
    public var depositDate: String?
    public var settlementDate: String?
    public var taxDate: String
    public var grossCents: Int64?
    public var netCents: Int64

    public init(
        weekEndDate: String,
        depositDate: String?,
        settlementDate: String?,
        taxDate: String,
        grossCents: Int64?,
        netCents: Int64
    ) {
        self.weekEndDate = weekEndDate
        self.depositDate = depositDate
        self.settlementDate = settlementDate
        self.taxDate = taxDate
        self.grossCents = grossCents
        self.netCents = netCents
    }

    /// Paychecks whose tax date (deposit, else settlement, else week end) falls in `year`.
    public static func rows(_ paychecks: [FinancePaycheck], year: Int) -> [AccountantWorkbookPaycheck] {
        paychecks.filter { $0.taxDate.year == year }.map { paycheck in
            AccountantWorkbookPaycheck(
                weekEndDate: paycheck.weekEndDate.iso,
                depositDate: paycheck.depositDate?.iso,
                settlementDate: paycheck.settlementDate?.iso,
                taxDate: paycheck.taxDate.iso,
                grossCents: paycheck.grossCents,
                netCents: paycheck.netCents
            )
        }
    }

    var positiveGross: Int64 { (grossCents ?? 0) > 0 ? (grossCents ?? 0) : 0 }
}

/// One recorded 1040-ES payment on the Summary sheet.
public struct AccountantWorkbookPayment: Equatable, Sendable {
    public var quarter: Int
    public var paidDate: String
    public var amountCents: Int64
    public var note: String

    public init(quarter: Int, paidDate: String, amountCents: Int64, note: String) {
        self.quarter = quarter
        self.paidDate = paidDate
        self.amountCents = amountCents
        self.note = note
    }
}

/// Captions for the tax parts of the workbook (Android `strings_tax_quarterly.xml` workbook_*).
public struct AccountantWorkbookTaxCopy: Equatable, Sendable {
    public var paychecksSheet: String
    public var paychecksHeader: [String]
    public var paycheckCount: String
    public var paycheckGrossTotal: String
    public var estimatedTax: String
    public var paymentsHeader: String
    public var paymentsColumns: [String]
    public var paymentsTotal: String
    public var reconciliation: String
    public var source: String
    public var sourceLoad: String
    public var sourceManual: String
    public var perDiemDeductibleColumn: String
    public var perDiemFull: String
    public var perDiemDeductible: String

    public static func resolve(_ language: AccountantWorkbookLanguage) -> AccountantWorkbookTaxCopy {
        switch language {
        case .russian: return .russian
        case .english: return .english
        case .french: return .french
        case .spanish: return .spanish
        }
    }

    public static let english = AccountantWorkbookTaxCopy(
        paychecksSheet: "Paychecks",
        paychecksHeader: [
            "Week end", "Deposit date", "Settlement date",
            "Tax date", "Gross, USD", "Net, USD",
        ],
        paycheckCount: "Paychecks",
        paycheckGrossTotal: "Paycheck gross total, USD",
        estimatedTax: "Estimated tax for the year, USD",
        paymentsHeader: "Quarterly payments (1040-ES)",
        paymentsColumns: ["Quarter", "Paid on", "Amount, USD", "Confirmation"],
        paymentsTotal: "Total paid, USD",
        reconciliation: "Reconciliation with Salary",
        source: "Source",
        sourceLoad: "Load",
        sourceManual: "Manual",
        perDiemDeductibleColumn: "Deductible (80%), USD",
        perDiemFull: "Per diem 100%, USD",
        perDiemDeductible: "Per diem deductible (80%), USD"
    )

    public static let russian = AccountantWorkbookTaxCopy(
        paychecksSheet: "Зарплата",
        paychecksHeader: [
            "Конец недели", "Дата поступления", "Дата расчёта",
            "Дата для налогов", "Гросс, USD", "На руки, USD",
        ],
        paycheckCount: "Зарплат",
        paycheckGrossTotal: "Гросс зарплат всего, USD",
        estimatedTax: "Оценка налога за год, USD",
        paymentsHeader: "Квартальные платежи (1040-ES)",
        paymentsColumns: ["Квартал", "Дата оплаты", "Сумма, USD", "Подтверждение"],
        paymentsTotal: "Оплачено всего, USD",
        reconciliation: "Сверка с «Зарплатой»",
        source: "Источник",
        sourceLoad: "Груз",
        sourceManual: "Вручную",
        perDiemDeductibleColumn: "К вычету (80%), USD",
        perDiemFull: "Суточные 100%, USD",
        perDiemDeductible: "Суточные к вычету (80%), USD"
    )

    public static let spanish = AccountantWorkbookTaxCopy(
        paychecksSheet: "Pagos",
        paychecksHeader: [
            "Fin de semana", "Fecha de depósito", "Fecha de liquidación",
            "Fecha fiscal", "Bruto, USD", "Neto, USD",
        ],
        paycheckCount: "Pagos",
        paycheckGrossTotal: "Bruto total de pagos, USD",
        estimatedTax: "Impuesto estimado del año, USD",
        paymentsHeader: "Pagos trimestrales (1040-ES)",
        paymentsColumns: ["Trimestre", "Pagado el", "Monto, USD", "Confirmación"],
        paymentsTotal: "Total pagado, USD",
        reconciliation: "Conciliación con Salario",
        source: "Origen",
        sourceLoad: "Carga",
        sourceManual: "Manual",
        perDiemDeductibleColumn: "Deducible (80%), USD",
        perDiemFull: "Viáticos 100%, USD",
        perDiemDeductible: "Viáticos deducibles (80%), USD"
    )

    public static let french = AccountantWorkbookTaxCopy(
        paychecksSheet: "Paies",
        paychecksHeader: [
            "Fin de semaine", "Date de dépôt", "Date de règlement",
            "Date fiscale", "Brut, USD", "Net, USD",
        ],
        paycheckCount: "Paies",
        paycheckGrossTotal: "Brut total des paies, USD",
        estimatedTax: "Impôt estimé de l'année, USD",
        paymentsHeader: "Acomptes trimestriels (1040-ES)",
        paymentsColumns: ["Trimestre", "Payé le", "Montant, USD", "Confirmation"],
        paymentsTotal: "Total payé, USD",
        reconciliation: "Rapprochement avec Salaire",
        source: "Source",
        sourceLoad: "Chargement",
        sourceManual: "Manuel",
        perDiemDeductibleColumn: "Déductible (80 %), USD",
        perDiemFull: "Indemnités 100 %, USD",
        perDiemDeductible: "Indemnités déductibles (80 %), USD"
    )
}

/// Paychecks sheet and the tax rows of the Summary sheet (Android `AccountantWorkbookTaxSheets`).
enum AccountantWorkbookTaxSheets {
    static func paychecksSheet(
        _ input: AccountantWorkbookInput,
        copy: AccountantWorkbookCopy,
        tax: AccountantWorkbookTaxCopy
    ) -> XlsxSheet {
        let header = tax.paychecksHeader.map { XlsxCell.text($0) }
        let body = input.paychecks
            .sorted { ($0.taxDate, $0.weekEndDate) < ($1.taxDate, $1.weekEndDate) }
            .map { paycheck -> [XlsxCell] in
                [
                    date(paycheck.weekEndDate),
                    date(paycheck.depositDate),
                    date(paycheck.settlementDate),
                    date(paycheck.taxDate),
                    paycheck.positiveGross > 0 ? money(paycheck.positiveGross) : .blank,
                    money(paycheck.netCents),
                ]
            }
        let total: [XlsxCell] = [
            .text(copy.total), .blank, .blank, .blank,
            money(input.paychecks.reduce(0) { $0 + $1.positiveGross }),
            money(input.paychecks.reduce(0) { $0 + $1.netCents }),
        ]
        return XlsxSheet(name: tax.paychecksSheet, rows: [header] + body + [total], headerRow: true)
    }

    static func summaryRows(_ input: AccountantWorkbookInput, tax: AccountantWorkbookTaxCopy) -> [[XlsxCell]] {
        var rows: [[XlsxCell]] = []
        if !input.paychecks.isEmpty {
            rows.append([.text(tax.paycheckCount), .number(raw: String(input.paychecks.count), format: .integer)])
            rows.append([.text(tax.paycheckGrossTotal), money(input.paychecks.reduce(0) { $0 + $1.positiveGross })])
        }
        if let estimated = input.estimatedTaxCents {
            rows.append([.text(tax.estimatedTax), money(estimated)])
        }
        if !input.payments.isEmpty {
            rows.append([.blank, .blank])
            rows.append([.text(tax.paymentsHeader), .blank])
            rows.append(tax.paymentsColumns.map { XlsxCell.text($0) })
            for payment in input.payments.sorted(by: { ($0.quarter, $0.paidDate) < ($1.quarter, $1.paidDate) }) {
                rows.append([
                    .text("Q\(payment.quarter)"),
                    date(payment.paidDate),
                    money(payment.amountCents),
                    .text(payment.note),
                ])
            }
            rows.append([.text(tax.paymentsTotal), .blank, money(input.payments.reduce(0) { $0 + $1.amountCents })])
        }
        if let note = input.reconciliationNote, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rows.append([.blank, .blank])
            rows.append([.text(tax.reconciliation), .text(note)])
        }
        return rows
    }

    private static func date(_ iso: String?) -> XlsxCell {
        guard let iso, !iso.isEmpty else { return .blank }
        return XlsxCell.date(iso: iso)
    }

    private static func money(_ cents: Int64) -> XlsxCell {
        .number(raw: MoneyCents(cents: cents).formatPlain(), format: .money)
    }
}
