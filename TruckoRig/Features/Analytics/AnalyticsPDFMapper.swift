import Foundation

/// Converts My Numbers / Analytics state into a multi-section `PDFReportSpec`.
enum AnalyticsPDFMapper {

    static func spec(
        page: MyNumbersPage,
        summary: AnalyticsSummary,
        finance: PeriodFinance,
        weeks: [WeeklyPoint],
        routes: [AnalyticsReportRoute],
        days: [AnalyticsReportDay],
        labels: AnalyticsExportLabels,
        netLabels: MyNumbersExportLines.Labels,
        system: MeasurementSystem,
        generatedAt: Date = Date()
    ) -> PDFReportSpec {
        let totals = page.totals
        let kpis = page.kpis
        let dist: (Double) -> String = { shown in
            "\(USMoneyFormat.number(shown)) \(system.distanceSymbol)"
        }

        var metadata: [PDFKeyValue] = []
        let owner = labels.ownerName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !owner.isEmpty {
            metadata.append(PDFKeyValue(label: labels.ownerLabel, value: owner))
        }
        metadata.append(PDFKeyValue(
            label: String(localized: "share.pdf.meta.units"),
            value: system == .kilometers
                ? String(localized: "share.pdf.units.metric")
                : String(localized: "share.pdf.units.imperial")
        ))

        let netValue = totals.hasCostRecords
            ? AnalyticsFormat.money(totals.estOperatingNetCents)
            : netLabels.noCosts
        let netSub = page.deltaTenthsPercent.map { AnalyticsFormat.delta($0) }
        let kpiCards: [PDFKpi] = [
            PDFKpi(label: netLabels.net, value: netValue, subtitle: netSub),
            PDFKpi(label: labels.totalGross, value: USMoneyFormat.currency(summary.totalGross)),
            PDFKpi(
                label: String(localized: "share.pdf.analytics.costs"),
                value: AnalyticsFormat.money(totals.operatingCostsCents)
            ),
            PDFKpi(
                label: labels.avgRpm,
                value: USMoneyFormat.rpmPerMile(summary.avgRpm, system: system)
            ),
        ]

        var sections: [PDFSection] = []
        sections.append(.keyValues(
            title: netLabels.section,
            items: netItems(totals: totals, kpis: kpis, labels: netLabels, system: system)
        ))
        sections.append(.keyValues(
            title: labels.summarySection,
            items: summaryItems(summary: summary, labels: labels, system: system, distance: dist)
        ))
        sections.append(.keyValues(
            title: labels.financeSection,
            items: financeItems(finance: finance, labels: labels)
        ))

        if !weeks.isEmpty {
            let weekRows = weeks.map { point in
                [
                    point.label,
                    String(point.week.year),
                    USMoneyFormat.currency(point.gross),
                    dist(point.miles),
                    String(point.loadCount),
                ]
            }
            sections.append(.table(
                title: labels.weeklySection,
                headers: [
                    labels.weekColumn,
                    labels.yearColumn,
                    labels.amountColumn,
                    labels.milesColumn,
                    labels.loadsColumn,
                ],
                weights: [0.24, 0.14, 0.24, 0.24, 0.14],
                alignments: [.left, .center, .right, .right, .right],
                rows: weekRows
            ))
        }

        if !routes.isEmpty {
            let routeRows = routes.map { route in
                [
                    route.label,
                    String(route.loadCount),
                    dist(route.miles),
                    USMoneyFormat.currency(route.gross),
                    USMoneyFormat.rpmPerMile(route.rpm, system: system),
                ]
            }
            sections.append(.table(
                title: labels.routesSection,
                headers: [
                    labels.routeColumn,
                    labels.loadsColumn,
                    labels.milesColumn,
                    labels.amountColumn,
                    labels.rpmColumn,
                ],
                weights: [0.36, 0.10, 0.18, 0.18, 0.18],
                alignments: [.left, .right, .right, .right, .right],
                rows: routeRows
            ))
        }

        let activeDays = days.filter { $0.loadCount > 0 || $0.gross > 0 }
        if !activeDays.isEmpty {
            let dayRows = activeDays.map { day in
                [day.label, String(day.loadCount), USMoneyFormat.currency(day.gross)]
            }
            sections.append(.table(
                title: labels.dailySection,
                headers: [labels.dayColumn, labels.loadsColumn, labels.amountColumn],
                weights: [0.44, 0.22, 0.34],
                alignments: [.left, .right, .right],
                rows: dayRows
            ))
        }

        return PDFReportSpec(
            title: labels.title,
            subtitle: labels.periodLine,
            brand: labels.appName,
            generatedAtText: DateUtils.mediumDate(generatedAt),
            metadata: metadata,
            kpiCards: kpiCards,
            sections: sections,
            footerNote: String(localized: "share.pdf.footer.deviceOnly"),
            pageLabelFormat: String(localized: "share.pdf.pageOfFormat")
        )
    }

    static func pdfData(
        page: MyNumbersPage,
        summary: AnalyticsSummary,
        finance: PeriodFinance,
        weeks: [WeeklyPoint],
        routes: [AnalyticsReportRoute],
        days: [AnalyticsReportDay],
        labels: AnalyticsExportLabels,
        netLabels: MyNumbersExportLines.Labels,
        system: MeasurementSystem,
        generatedAt: Date = Date()
    ) -> Data {
        PDFEngine.render(spec(
            page: page,
            summary: summary,
            finance: finance,
            weeks: weeks,
            routes: routes,
            days: days,
            labels: labels,
            netLabels: netLabels,
            system: system,
            generatedAt: generatedAt
        ))
    }

    private static func netItems(
        totals: FinanceTotals,
        kpis: FinanceKpis,
        labels: MyNumbersExportLines.Labels,
        system: MeasurementSystem
    ) -> [PDFKeyValue] {
        var items: [PDFKeyValue] = [
            PDFKeyValue(label: labels.gross, value: AnalyticsFormat.money(totals.grossCents)),
            PDFKeyValue(label: labels.fuel, value: AnalyticsFormat.money(totals.fuelCents)),
            PDFKeyValue(label: labels.other, value: AnalyticsFormat.money(totals.otherExpensesCents)),
            PDFKeyValue(label: labels.maintenance, value: AnalyticsFormat.money(totals.maintenanceCents)),
            PDFKeyValue(label: labels.penalties, value: AnalyticsFormat.money(totals.penaltiesCents)),
            PDFKeyValue(label: labels.netPerMile, value: AnalyticsFormat.perMile(kpis.netPerMileCents, system: system)),
            PDFKeyValue(
                label: labels.costPerMile,
                value: AnalyticsFormat.perMile(kpis.costPerMileCents, system: system)
            ),
            PDFKeyValue(
                label: labels.fuelPerMile,
                value: AnalyticsFormat.perMile(kpis.fuelPerMileCents, system: system)
            ),
        ]
        if let mpg = kpis.mpgTenths, mpg > 0 {
            items.append(PDFKeyValue(
                label: labels.mpg,
                value: Formatters.mpg(Double(mpg) / 10, system: system)
            ))
        }
        if totals.paycheckCount > 0 {
            items.append(PDFKeyValue(
                label: labels.paychecks,
                value: AnalyticsFormat.money(totals.paychecksNetCents)
            ))
        }
        return items
    }

    private static func summaryItems(
        summary: AnalyticsSummary,
        labels: AnalyticsExportLabels,
        system: MeasurementSystem,
        distance: (Double) -> String
    ) -> [PDFKeyValue] {
        var items: [PDFKeyValue] = [
            PDFKeyValue(label: labels.totalLoads, value: String(summary.totalLoads)),
            PDFKeyValue(label: labels.totalGross, value: USMoneyFormat.currency(summary.totalGross)),
            PDFKeyValue(label: labels.totalMiles, value: distance(summary.totalMiles)),
            PDFKeyValue(label: labels.avgRpm, value: USMoneyFormat.rpmPerMile(summary.avgRpm, system: system)),
            PDFKeyValue(label: labels.avgPerLoad, value: USMoneyFormat.currency(summary.avgPerLoad)),
        ]
        if let best = summary.bestWeek {
            items.append(PDFKeyValue(
                label: labels.bestWeek,
                value: "\(USMoneyFormat.currency(best.gross)) (\(best.label))"
            ))
        }
        return items
    }

    private static func financeItems(
        finance: PeriodFinance,
        labels: AnalyticsExportLabels
    ) -> [PDFKeyValue] {
        var items: [PDFKeyValue] = [
            PDFKeyValue(label: labels.paycheck, value: USMoneyFormat.currency(finance.paycheckTotal)),
            PDFKeyValue(label: labels.diesel, value: USMoneyFormat.currency(finance.dieselTotal)),
        ]
        if finance.dieselGallons > 0 {
            items.append(PDFKeyValue(
                label: labels.gallons,
                value: USMoneyFormat.number(finance.dieselGallons, fractionDigits: 1)
            ))
            if let price = finance.avgPricePerGallon {
                items.append(PDFKeyValue(label: labels.avgPrice, value: USMoneyFormat.currency(price)))
            }
        }
        if finance.dieselSavings > 0 {
            items.append(PDFKeyValue(label: labels.savings, value: USMoneyFormat.currency(finance.dieselSavings)))
        }
        return items
    }
}
