import Foundation

/// Converts Other Expenses period summary and rows into a US Letter `PDFReportSpec`.
enum ExpensePDFMapper {

    static func spec(
        title: String,
        summary: ExpenseSummary,
        rows: [ExpenseRecordRules.CsvRow],
        generatedAt: Date = Date()
    ) -> PDFReportSpec {
        let sorted = rows.sorted { ($0.date, $0.createdAtMillis) < ($1.date, $1.createdAtMillis) }

        var kpis: [PDFKpi] = [
            PDFKpi(label: String(localized: "expense.hero.myCost"), value: ExpenseFormat.money(summary.myCostCents)),
            PDFKpi(
                label: String(localized: "share.pdf.expense.totalLogged"),
                value: ExpenseFormat.money(summary.totalLoggedCents),
                subtitle: String(localized: "share.pdf.entries \(summary.entryCount)")
            ),
        ]
        if summary.pendingCents > 0 {
            kpis.append(PDFKpi(
                label: ExpenseFormat.status(.pending),
                value: ExpenseFormat.money(summary.pendingCents)
            ))
        }
        if summary.reimbursedCents > 0 {
            kpis.append(PDFKpi(
                label: ExpenseFormat.status(.reimbursed),
                value: ExpenseFormat.money(summary.reimbursedCents)
            ))
        }

        let headers = [
            String(localized: "share.pdf.col.date"),
            String(localized: "share.pdf.col.category"),
            String(localized: "share.pdf.col.amount"),
            String(localized: "share.pdf.col.status"),
            String(localized: "share.pdf.col.loadRef"),
            String(localized: "share.pdf.col.note"),
        ]
        let tableRows = sorted.map { row -> [String] in
            let note = row.description
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
            return [
                row.date.iso,
                ExpenseFormat.label(row.category),
                ExpenseFormat.money(row.amountCents),
                ExpenseFormat.status(row.reimbStatus),
                row.loadRef?.isEmpty == false ? (row.loadRef ?? "—") : "—",
                note.isEmpty ? "—" : note,
            ]
        }
        let totalCents = sorted.reduce(Int64(0)) { $0 + $1.amountCents }
        let totalRow = [
            String(localized: "share.pdf.total"),
            String(sorted.count),
            ExpenseFormat.money(totalCents),
            "",
            "",
            "",
        ]

        return PDFReportSpec(
            title: String(localized: "share.pdf.expense.title"),
            subtitle: title,
            generatedAtText: DateUtils.mediumDate(generatedAt),
            kpiCards: kpis,
            sections: [
                .table(
                    title: nil,
                    headers: headers,
                    weights: [0.12, 0.16, 0.13, 0.14, 0.13, 0.32],
                    alignments: [.left, .left, .right, .left, .left, .left],
                    rows: tableRows,
                    totalRow: sorted.isEmpty ? nil : totalRow,
                    emptyMessage: String(localized: "share.pdf.empty")
                ),
            ],
            footerNote: String(localized: "share.pdf.footer.deviceOnly"),
            pageLabelFormat: String(localized: "share.pdf.pageOfFormat")
        )
    }

    static func pdfData(
        title: String,
        summary: ExpenseSummary,
        rows: [ExpenseRecordRules.CsvRow],
        generatedAt: Date = Date()
    ) -> Data {
        PDFEngine.render(spec(title: title, summary: summary, rows: rows, generatedAt: generatedAt))
    }
}
