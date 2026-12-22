import Foundation

/// Converts selected Tax Tracker / Accountant sections into a US Letter `PDFReportSpec`.
/// Strictly omits any section the user unchecked.
enum TaxAccountantPDFMapper {

    static func spec(
        input: AccountantWorkbookInput,
        sections: Set<AccountantExportSection>,
        system: MeasurementSystem = .miles,
        generatedAt: Date = Date()
    ) -> PDFReportSpec {
        let resolved = AccountantExportSection.resolve(sections)
        let dieselTotalCents = input.diesel.reduce(Int64(0)) { $0 + $1.totalAmount.cents }
        let maintTotalCents = input.maintenance.reduce(Int64(0)) { $0 + $1.amount.cents }
        let deductibleExpensesCents = input.expenses
            .filter(\.isDeductible)
            .reduce(Int64(0)) { $0 + $1.amount.cents }
        let perDiemTotals = PerDiemCalculator.totals(input.perDiemDates)

        var kpis: [PDFKpi] = [
            PDFKpi(
                label: String(localized: "share.pdf.tax.grossIncome"),
                value: Formatters.moneyPrecise(input.grossIncome)
            ),
        ]
        if let estTax = input.estimatedTaxCents {
            kpis.append(PDFKpi(
                label: String(localized: "share.pdf.tax.estimatedTax"),
                value: AnalyticsFormat.money(estTax)
            ))
        }
        if resolved.contains(.perDiem) {
            kpis.append(PDFKpi(
                label: String(localized: "tax.send.perDiem"),
                value: AnalyticsFormat.money(perDiemTotals.deductibleCents),
                subtitle: String(localized: "share.pdf.tax.days \(perDiemTotals.days)")
            ))
        }
        let selectedDeductions =
            (resolved.contains(.diesel) ? dieselTotalCents : 0)
            + (resolved.contains(.maintenance) ? maintTotalCents : 0)
            + (resolved.contains(.expenses) ? deductibleExpensesCents : 0)
            + (resolved.contains(.perDiem) ? perDiemTotals.deductibleCents : 0)
        kpis.append(PDFKpi(
            label: String(localized: "share.pdf.tax.selectedDeductions"),
            value: AnalyticsFormat.money(selectedDeductions)
        ))

        var pdfSections: [PDFSection] = []
        pdfSections.append(.keyValues(
            title: String(localized: "share.pdf.tax.summary"),
            items: summaryItems(
                input: input,
                resolved: resolved,
                dieselCents: dieselTotalCents,
                maintCents: maintTotalCents,
                deductibleExpensesCents: deductibleExpensesCents,
                perDiem: perDiemTotals
            )
        ))

        if !input.payments.isEmpty {
            let payRows = input.payments.map { payment in
                [
                    "Q\(payment.quarter)",
                    payment.paidDate,
                    AnalyticsFormat.money(payment.amountCents),
                    payment.note.isEmpty ? "—" : payment.note,
                ]
            }
            let totalPaid = input.payments.reduce(Int64(0)) { $0 + $1.amountCents }
            pdfSections.append(.table(
                title: String(localized: "share.pdf.tax.payments"),
                headers: [
                    String(localized: "share.pdf.tax.quarter"),
                    String(localized: "share.pdf.col.date"),
                    String(localized: "share.pdf.col.amount"),
                    String(localized: "share.pdf.col.note"),
                ],
                weights: [0.14, 0.20, 0.22, 0.44],
                alignments: [.center, .left, .right, .left],
                rows: payRows,
                totalRow: [String(localized: "share.pdf.total"), "", AnalyticsFormat.money(totalPaid), ""]
            ))
        }

        if resolved.contains(.loads) {
            pdfSections.append(loadsSection(input.loads, system: system))
            if !input.paychecks.isEmpty {
                pdfSections.append(paychecksSection(input.paychecks))
            }
        }
        if resolved.contains(.diesel) {
            pdfSections.append(dieselSection(input.diesel, system: system))
        }
        if resolved.contains(.perDiem) {
            pdfSections.append(perDiemSection(input: input, totals: perDiemTotals))
        }
        if resolved.contains(.maintenance) {
            pdfSections.append(maintenanceSection(input.maintenance))
        }
        if resolved.contains(.expenses) {
            pdfSections.append(expensesSection(input.expenses))
        }

        return PDFReportSpec(
            title: String(localized: "share.pdf.tax.title \(input.year)"),
            subtitle: String(localized: "share.pdf.tax.subtitle"),
            generatedAtText: DateUtils.mediumDate(generatedAt),
            kpiCards: kpis,
            sections: pdfSections,
            footerNote: String(localized: "share.pdf.footer.deviceOnly"),
            pageLabelFormat: String(localized: "share.pdf.pageOfFormat")
        )
    }

    static func pdfData(
        input: AccountantWorkbookInput,
        sections: Set<AccountantExportSection>,
        system: MeasurementSystem = .miles,
        generatedAt: Date = Date()
    ) -> Data {
        PDFEngine.render(spec(input: input, sections: sections, system: system, generatedAt: generatedAt))
    }

    private static func summaryItems(
        input: AccountantWorkbookInput,
        resolved: Set<AccountantExportSection>,
        dieselCents: Int64,
        maintCents: Int64,
        deductibleExpensesCents: Int64,
        perDiem: TaxEngine.PerDiemTotals
    ) -> [PDFKeyValue] {
        var items: [PDFKeyValue] = [
            PDFKeyValue(
                label: String(localized: "share.pdf.tax.grossIncome"),
                value: Formatters.moneyPrecise(input.grossIncome)
            ),
        ]
        if resolved.contains(.loads) {
            let loadsSum = input.loads.reduce(Int64(0)) { $0 + $1.rate.cents }
            items.append(PDFKeyValue(
                label: String(localized: "tax.send.loads"),
                value: "\(input.loads.count) · \(AnalyticsFormat.money(loadsSum))"
            ))
        }
        if resolved.contains(.diesel) {
            items.append(PDFKeyValue(
                label: String(localized: "tax.send.diesel"),
                value: AnalyticsFormat.money(dieselCents)
            ))
        }
        if resolved.contains(.perDiem) {
            items.append(PDFKeyValue(
                label: String(localized: "tax.send.perDiem"),
                value: "\(perDiem.days) · \(AnalyticsFormat.money(perDiem.deductibleCents))"
            ))
        }
        if resolved.contains(.maintenance) {
            items.append(PDFKeyValue(
                label: String(localized: "tax.send.maintenance"),
                value: AnalyticsFormat.money(maintCents)
            ))
        }
        if resolved.contains(.expenses) {
            items.append(PDFKeyValue(
                label: String(localized: "tax.send.expenses"),
                value: AnalyticsFormat.money(deductibleExpensesCents)
            ))
        }
        return items
    }

    private static func loadsSection(_ loads: [AccountantWorkbookLoad], system: MeasurementSystem) -> PDFSection {
        let rows = loads.map { row in
            [
                row.date,
                row.tripId,
                row.route.isEmpty ? "—" : row.route,
                Formatters.miles(row.miles, system: system),
                AnalyticsFormat.money(row.rate.cents),
                String(row.onDutyDays),
            ]
        }
        let totalMiles = loads.reduce(0.0) { $0 + $1.miles }
        let totalRate = loads.reduce(Int64(0)) { $0 + $1.rate.cents }
        let totalDays = loads.reduce(0) { $0 + $1.onDutyDays }
        return .table(
            title: String(localized: "tax.send.loads"),
            headers: [
                String(localized: "share.pdf.col.date"),
                String(localized: "share.pdf.col.tripId"),
                String(localized: "share.pdf.col.route"),
                String(localized: "share.pdf.col.distance"),
                String(localized: "share.pdf.col.rate"),
                String(localized: "share.pdf.tax.onDuty"),
            ],
            weights: [0.13, 0.15, 0.34, 0.13, 0.15, 0.10],
            alignments: [.left, .left, .left, .right, .right, .right],
            rows: rows,
            totalRow: rows.isEmpty ? nil : [
                String(localized: "share.pdf.total"),
                String(loads.count),
                "",
                Formatters.miles(totalMiles, system: system),
                AnalyticsFormat.money(totalRate),
                String(totalDays),
            ],
            emptyMessage: String(localized: "share.pdf.empty")
        )
    }

    private static func paychecksSection(_ paychecks: [AccountantWorkbookPaycheck]) -> PDFSection {
        let rows = paychecks.map { row in
            [
                row.taxDate,
                row.weekEndDate,
                row.grossCents.map(AnalyticsFormat.money) ?? "—",
                AnalyticsFormat.money(row.netCents),
            ]
        }
        let totalGross = paychecks.reduce(Int64(0)) { $0 + $1.positiveGross }
        let totalNet = paychecks.reduce(Int64(0)) { $0 + $1.netCents }
        return .table(
            title: String(localized: "paycheck.export.pdf.title"),
            headers: [
                String(localized: "share.pdf.col.date"),
                String(localized: "paycheck.export.col.week"),
                String(localized: "paycheck.gross"),
                String(localized: "paycheck.amount"),
            ],
            weights: [0.25, 0.25, 0.25, 0.25],
            alignments: [.left, .left, .right, .right],
            rows: rows,
            totalRow: [
                String(localized: "share.pdf.total"),
                String(paychecks.count),
                AnalyticsFormat.money(totalGross),
                AnalyticsFormat.money(totalNet),
            ]
        )
    }

    private static func dieselSection(_ diesel: [AccountantWorkbookDiesel], system: MeasurementSystem) -> PDFSection {
        let rows = diesel.map { fill in
            let period = "\(fill.weekStartDate) – \(fill.weekEndDate)"
            let vol = fill.gallons.map { Formatters.gallons($0, system: system) } ?? "—"
            let price = (fill.discountPricePerGallon ?? fill.pricePerGallon)
                .map { Formatters.unitPrice($0, system: system) } ?? "—"
            return [
                "W\(fill.weekNumber)",
                period,
                fill.location.isEmpty ? "—" : fill.location,
                vol,
                price,
                AnalyticsFormat.money(fill.totalAmount.cents),
            ]
        }
        let totalVol = diesel.compactMap(\.gallons).reduce(0, +)
        let totalAmt = diesel.reduce(Int64(0)) { $0 + $1.totalAmount.cents }
        return .table(
            title: String(localized: "tax.send.diesel"),
            headers: [
                String(localized: "analytics.share.column.week"),
                String(localized: "share.pdf.col.period"),
                String(localized: "share.pdf.col.location"),
                String(localized: "share.pdf.col.volume"),
                String(localized: "share.pdf.col.price"),
                String(localized: "share.pdf.col.amount"),
            ],
            weights: [0.09, 0.24, 0.25, 0.14, 0.13, 0.15],
            alignments: [.center, .left, .left, .right, .right, .right],
            rows: rows,
            totalRow: rows.isEmpty ? nil : [
                String(localized: "share.pdf.total"),
                String(diesel.count),
                "",
                totalVol > 0 ? Formatters.gallons(totalVol, system: system) : "—",
                "",
                AnalyticsFormat.money(totalAmt),
            ],
            emptyMessage: String(localized: "share.pdf.empty")
        )
    }

    private static func perDiemSection(
        input: AccountantWorkbookInput,
        totals: TaxEngine.PerDiemTotals
    ) -> PDFSection {
        let sortedDates = input.perDiemDates.sorted()
        let rows = sortedDates.map { iso -> [String] in
            let source = input.manualPerDiemDates.contains(iso)
                ? String(localized: "share.pdf.tax.sourceManual")
                : String(localized: "share.pdf.tax.sourceLoad")
            let deductible = PerDiemCalculator.deductibleCents(iso)
            return [iso, source, AnalyticsFormat.money(deductible)]
        }
        return .table(
            title: String(localized: "tax.send.perDiem"),
            headers: [
                String(localized: "share.pdf.col.date"),
                String(localized: "share.pdf.tax.source"),
                String(localized: "share.pdf.tax.deductible"),
            ],
            weights: [0.34, 0.36, 0.30],
            alignments: [.left, .left, .right],
            rows: rows,
            totalRow: rows.isEmpty ? nil : [
                String(localized: "share.pdf.total"),
                String(localized: "share.pdf.tax.days \(totals.days)"),
                AnalyticsFormat.money(totals.deductibleCents),
            ],
            emptyMessage: String(localized: "share.pdf.empty")
        )
    }

    private static func maintenanceSection(_ items: [AccountantWorkbookMaintenance]) -> PDFSection {
        let rows = items.map { item in
            [
                item.serviceDate,
                item.serviceName.isEmpty ? "—" : item.serviceName,
                item.description.isEmpty ? "—" : item.description,
                AnalyticsFormat.money(item.amount.cents),
            ]
        }
        let total = items.reduce(Int64(0)) { $0 + $1.amount.cents }
        return .table(
            title: String(localized: "tax.send.maintenance"),
            headers: [
                String(localized: "share.pdf.col.date"),
                String(localized: "share.pdf.col.service"),
                String(localized: "share.pdf.col.note"),
                String(localized: "share.pdf.col.amount"),
            ],
            weights: [0.16, 0.28, 0.38, 0.18],
            alignments: [.left, .left, .left, .right],
            rows: rows,
            totalRow: rows.isEmpty ? nil : [
                String(localized: "share.pdf.total"),
                String(items.count),
                "",
                AnalyticsFormat.money(total),
            ],
            emptyMessage: String(localized: "share.pdf.empty")
        )
    }

    private static func expensesSection(_ items: [AccountantWorkbookExpense]) -> PDFSection {
        let rows = items.map { item -> [String] in
            let status = ReimbursementStatus(raw: item.status)
            let deductibleText = item.isDeductible
                ? String(localized: "share.pdf.yes")
                : String(localized: "share.pdf.no")
            return [
                item.date,
                item.description.isEmpty ? "—" : item.description,
                ExpenseFormat.status(status),
                deductibleText,
                AnalyticsFormat.money(item.amount.cents),
            ]
        }
        let deductibleTotal = items.filter(\.isDeductible).reduce(Int64(0)) { $0 + $1.amount.cents }
        return .table(
            title: String(localized: "tax.send.expenses"),
            headers: [
                String(localized: "share.pdf.col.date"),
                String(localized: "share.pdf.col.note"),
                String(localized: "share.pdf.col.status"),
                String(localized: "share.pdf.tax.deductible"),
                String(localized: "share.pdf.col.amount"),
            ],
            weights: [0.15, 0.39, 0.16, 0.14, 0.16],
            alignments: [.left, .left, .left, .center, .right],
            rows: rows,
            totalRow: rows.isEmpty ? nil : [
                String(localized: "share.pdf.total"),
                String(items.count),
                "",
                String(localized: "share.pdf.tax.deductible"),
                AnalyticsFormat.money(deductibleTotal),
            ],
            emptyMessage: String(localized: "share.pdf.empty")
        )
    }
}
