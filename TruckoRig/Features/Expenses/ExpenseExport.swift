import Foundation

/// Other expenses share: the free text summary, and the Premium CSV / receipts ZIP.
enum ExpenseExport {

    static func csvRows(_ expenses: [MiscExpense], loadRefs: [UUID: String]) -> [ExpenseRecordRules.CsvRow] {
        expenses.map { expense in
            ExpenseRecordRules.CsvRow(
                date: expense.financeDate,
                createdAtMillis: Int64((expense.createdAt.timeIntervalSince1970 * 1000).rounded()),
                category: expense.category,
                description: expense.expenseDescription,
                amountCents: expense.amountCents,
                reimbStatus: expense.reimbStatus,
                loadRef: expense.loadId.flatMap { loadRefs[$0] },
                receiptFileName: expense.receiptFileName
            )
        }
    }

    /// Text summary for the period (free): totals by status, then one line per entry.
    static func summaryText(
        title: String,
        summary: ExpenseSummary,
        rows: [ExpenseRecordRules.CsvRow]
    ) -> String {
        var lines = [
            String(localized: "expense.share.summaryTitle \(title)"),
            String(localized: "expense.hero.myCost") + ": " + ExpenseFormat.money(summary.myCostCents),
        ]
        if summary.pendingCents > 0 {
            lines.append(ExpenseFormat.status(.pending) + ": " + ExpenseFormat.money(summary.pendingCents))
        }
        if summary.reimbursedCents > 0 {
            lines.append(ExpenseFormat.status(.reimbursed) + ": " + ExpenseFormat.money(summary.reimbursedCents))
        }
        lines.append(String(
            localized: "expense.hero.total \(ExpenseFormat.money(summary.totalLoggedCents)) \(summary.entryCount)"
        ))
        lines.append("")
        let sorted = rows.sorted { ($0.date, $0.createdAtMillis) < ($1.date, $1.createdAtMillis) }
        for row in sorted {
            var parts = [
                row.date.iso,
                ExpenseFormat.label(row.category),
                ExpenseFormat.money(row.amountCents),
                ExpenseFormat.status(row.reimbStatus),
            ]
            if let ref = row.loadRef, !ref.isEmpty { parts.append(ref) }
            let note = row.description.trimmingCharacters(in: .whitespacesAndNewlines)
            if !note.isEmpty { parts.append(note.replacingOccurrences(of: "\n", with: " ")) }
            lines.append(parts.joined(separator: " · "))
        }
        return lines.joined(separator: "\n")
    }

    /// Writes a formatted US Letter PDF report to temporary preview storage. Call off main thread.
    static func writePDF(
        title: String,
        summary: ExpenseSummary,
        rows: [ExpenseRecordRules.CsvRow],
        fileName: String
    ) throws -> URL {
        let data = ExpensePDFMapper.pdfData(title: title, summary: summary, rows: rows)
        return try PDFShareFiles.write(data: data, fileName: fileName)
    }

    /// Writes the CSV (UTF-8 BOM, CRLF) to a temporary file. Call off the main thread.
    static func writeCSV(rows: [ExpenseRecordRules.CsvRow], fileName: String) throws -> URL {
        let url = try exportDirectory().appendingPathComponent(fileName)
        try ExpenseRecordRules.csvData(rows).write(to: url, options: .atomic)
        return url
    }

    /// CSV + `receipts/<date>_<category>_<cents>_<n>.jpg` for the receipts on this device.
    static func writeZIP(
        rows: [ExpenseRecordRules.CsvRow],
        receiptURLs: [Int: URL],
        csvName: String
    ) throws -> URL {
        var receipts: [ExpenseExportArchive.Receipt] = []
        for (index, row) in rows.enumerated() {
            guard let url = receiptURLs[index], let data = try? Data(contentsOf: url) else { continue }
            receipts.append(ExpenseExportArchive.Receipt(row: row, data: data))
        }
        let zipName = (csvName as NSString).deletingPathExtension + ".zip"
        let url = try exportDirectory().appendingPathComponent(zipName)
        try ExpenseExportArchive.zip(csvName: csvName, rows: rows, receipts: receipts).write(to: url, options: .atomic)
        return url
    }

    private static func exportDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("expense-export", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
