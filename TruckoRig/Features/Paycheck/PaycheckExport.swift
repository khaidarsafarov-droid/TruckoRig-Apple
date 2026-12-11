import UIKit

enum PaycheckExportFormat {
    case csv
    case pdf
}

struct PaycheckExportFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// Accountant export of the selected period: a CSV, or a one-file PDF summary. Shared through the
/// system share sheet; nothing leaves the phone until the driver picks a destination.
enum PaycheckExport {

    static func write(
        _ items: [PaycheckFigures],
        format: PaycheckExportFormat,
        title: String,
        trucking: TruckingWeek
    ) throws -> PaycheckExportFile {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("paycheck-export", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let base = "TruckoRig-paychecks-" + safeName(title)
        switch format {
        case .csv:
            let url = directory.appendingPathComponent(base + ".csv")
            try Data(PaycheckLedger.csv(items, trucking: trucking).utf8).write(to: url, options: .atomic)
            return PaycheckExportFile(url: url)
        case .pdf:
            let url = directory.appendingPathComponent(base + ".pdf")
            try pdf(items, title: title, trucking: trucking).write(to: url, options: .atomic)
            return PaycheckExportFile(url: url)
        }
    }

    static func safeName(_ title: String) -> String {
        let allowed = CharacterSet.alphanumerics
        let pieces = title.unicodeScalars.map { allowed.contains($0) ? String($0) : "-" }.joined()
        let collapsed = pieces.split(separator: "-").joined(separator: "-")
        return collapsed.isEmpty ? "export" : collapsed
    }

    // MARK: - PDF

    private static let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    private static let margin: CGFloat = 40

    private static func pdf(_ items: [PaycheckFigures], title: String, trucking: TruckingWeek) -> Data {
        let rows = items.sorted { $0.week == $1.week ? $0.depositDate < $1.depositDate : $0.week < $1.week }
        let summary = PaycheckLedger.summary(rows)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        return renderer.pdfData { context in
            context.beginPage()
            var y = margin
            y = draw(String(localized: "paycheck.export.pdf.title"), at: y, font: .boldSystemFont(ofSize: 20))
            y = draw(title, at: y, font: .systemFont(ofSize: 13), color: .darkGray)
            y += 8
            let totals = [
                String(localized: "paycheck.export.pdf.net \(Formatters.moneyPrecise(summary.net))"),
                String(localized: "paycheck.export.pdf.gross \(Formatters.moneyPrecise(summary.gross))"),
                String(localized: "paycheck.export.pdf.deductions \(Formatters.moneyPrecise(summary.deductions))"),
                String(localized: "paycheck.export.pdf.count \(summary.count)"),
            ]
            for line in totals {
                y = draw(line, at: y, font: .systemFont(ofSize: 12))
            }
            if let perMile = summary.netPerMile {
                y = draw(Formatters.ratePerMile(perMile), at: y, font: .systemFont(ofSize: 12))
            }
            y += 12
            y = drawRow(headers, at: y, bold: true)
            for item in rows {
                if y > page.height - margin - 20 {
                    context.beginPage()
                    y = drawRow(headers, at: margin, bold: true)
                }
                y = drawRow(cells(item, trucking: trucking), at: y, bold: false)
            }
        }
    }

    private static var headers: [String] {
        [
            String(localized: "paycheck.export.col.week"),
            String(localized: "paycheck.date"),
            String(localized: "paycheck.company"),
            String(localized: "paycheck.gross"),
            String(localized: "paycheck.deductions"),
            String(localized: "paycheck.amount"),
            String(localized: "paycheck.miles"),
        ]
    }

    private static let columns: [CGFloat] = [0, 120, 200, 300, 370, 440, 505]

    private static func cells(_ item: PaycheckFigures, trucking: TruckingWeek) -> [String] {
        [
            PaycheckFormat.weekRange(item.week, trucking: trucking),
            DateUtils.mediumDate(item.depositDate),
            item.company ?? "",
            item.gross.map(Formatters.moneyPrecise) ?? "—",
            PaycheckLedger.effectiveDeductions(item).map(Formatters.moneyPrecise) ?? "—",
            Formatters.moneyPrecise(item.net),
            item.miles.map { Formatters.miles($0) } ?? "—",
        ]
    }

    private static func draw(_ text: String, at y: CGFloat, font: UIFont, color: UIColor = .black) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let rect = CGRect(x: margin, y: y, width: page.width - margin * 2, height: font.lineHeight * 2)
        (text as NSString).draw(in: rect, withAttributes: attributes)
        return y + font.lineHeight + 4
    }

    private static func drawRow(_ values: [String], at y: CGFloat, bold: Bool) -> CGFloat {
        let font: UIFont = bold ? .boldSystemFont(ofSize: 9) : .systemFont(ofSize: 9)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
        for (index, value) in values.enumerated() where index < columns.count {
            let left = margin + columns[index]
            let right = index + 1 < columns.count ? margin + columns[index + 1] : page.width - margin
            let rect = CGRect(x: left, y: y, width: right - left - 4, height: font.lineHeight + 2)
            (value as NSString).draw(in: rect, withAttributes: attributes)
        }
        return y + font.lineHeight + 6
    }
}
