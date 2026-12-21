import Foundation

/// Converts paycheck period figures into a US Letter `PDFReportSpec`.
enum PaycheckPDFMapper {

    static func spec(
        _ items: [PaycheckFigures],
        title: String,
        trucking: TruckingWeek,
        system: MeasurementSystem = .miles,
        generatedAt: Date = Date()
    ) -> PDFReportSpec {
        let rows = items.sorted {
            $0.week == $1.week ? $0.depositDate < $1.depositDate : $0.week < $1.week
        }
        let summary = PaycheckLedger.summary(rows)

        let kpis: [PDFKpi] = [
            PDFKpi(label: String(localized: "paycheck.amount"), value: Formatters.moneyPrecise(summary.net)),
            PDFKpi(label: String(localized: "paycheck.gross"), value: Formatters.moneyPrecise(summary.gross)),
            PDFKpi(
                label: String(localized: "paycheck.deductions"),
                value: Formatters.moneyPrecise(summary.deductions)
            ),
            PDFKpi(
                label: String(localized: "share.pdf.paycheck.count"),
                value: String(summary.count),
                subtitle: summary.netPerMile.map { Formatters.ratePerMile($0, system: system) }
            ),
        ]

        let headers = [
            String(localized: "paycheck.export.col.week"),
            String(localized: "paycheck.date"),
            String(localized: "paycheck.company"),
            String(localized: "paycheck.gross"),
            String(localized: "paycheck.deductions"),
            String(localized: "paycheck.amount"),
            String(localized: "paycheck.miles"),
        ]
        let tableRows = rows.map { item in
            [
                PaycheckFormat.weekRange(item.week, trucking: trucking),
                DateUtils.mediumDate(item.depositDate),
                item.company ?? "—",
                item.gross.map(Formatters.moneyPrecise) ?? "—",
                PaycheckLedger.effectiveDeductions(item).map(Formatters.moneyPrecise) ?? "—",
                Formatters.moneyPrecise(item.net),
                item.miles.map { Formatters.miles($0, system: system) } ?? "—",
            ]
        }
        let totalMiles = rows.compactMap(\.miles).reduce(0, +)
        let totalRow = [
            String(localized: "share.pdf.total"),
            "",
            String(rows.count),
            Formatters.moneyPrecise(summary.gross),
            Formatters.moneyPrecise(summary.deductions),
            Formatters.moneyPrecise(summary.net),
            totalMiles > 0 ? Formatters.miles(totalMiles, system: system) : "—",
        ]

        return PDFReportSpec(
            title: String(localized: "paycheck.export.pdf.title"),
            subtitle: title,
            generatedAtText: DateUtils.mediumDate(generatedAt),
            kpiCards: kpis,
            sections: [
                .table(
                    title: nil,
                    headers: headers,
                    weights: [0.19, 0.14, 0.18, 0.12, 0.12, 0.13, 0.12],
                    alignments: [.left, .left, .left, .right, .right, .right, .right],
                    rows: tableRows,
                    totalRow: rows.isEmpty ? nil : totalRow,
                    emptyMessage: String(localized: "share.pdf.empty")
                ),
            ],
            footerNote: String(localized: "share.pdf.footer.deviceOnly"),
            pageLabelFormat: String(localized: "share.pdf.pageOfFormat")
        )
    }

    static func pdfData(
        _ items: [PaycheckFigures],
        title: String,
        trucking: TruckingWeek,
        system: MeasurementSystem = .miles,
        generatedAt: Date = Date()
    ) -> Data {
        PDFEngine.render(spec(
            items,
            title: title,
            trucking: trucking,
            system: system,
            generatedAt: generatedAt
        ))
    }
}
