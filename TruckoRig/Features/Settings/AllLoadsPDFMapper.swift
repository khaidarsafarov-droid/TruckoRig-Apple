import Foundation

/// Sendable snapshot of one load row for off-main-thread all-loads PDF generation.
extension EquipmentType {
    var localizedPDFLabel: String {
        switch self {
        case .dryVan: return String(localized: "load.equipment.dryVan")
        case .reefer: return String(localized: "load.equipment.reefer")
        case .flatbed: return String(localized: "load.equipment.flatbed")
        case .powerOnly: return String(localized: "load.equipment.powerOnly")
        case .amazonRelay: return String(localized: "load.equipment.amazonRelay")
        case .boxTruck: return String(localized: "load.equipment.boxTruck")
        case .cargoVan: return String(localized: "load.equipment.cargoVan")
        case .other: return String(localized: "load.equipment.other")
        }
    }
}

struct AllLoadsPDFRow: Equatable, Sendable {
    let dateISO: String
    let tripId: String
    let route: String
    let equipment: String
    let drivenMiles: Double
    let totalRate: Double
    let ratePerMile: Double
    let status: String
}

/// Converts the full journal of loads into a multi-page US Letter `PDFReportSpec`.
enum AllLoadsPDFMapper {

    static func snapshot(_ loads: [Load]) -> [AllLoadsPDFRow] {
        loads
            .sorted { $0.date > $1.date }
            .map { load in
                let status: String
                if load.isCancelled {
                    status = String(localized: "share.pdf.status.cancelled")
                } else if load.isActiveDispute {
                    status = String(localized: "share.pdf.status.dispute")
                } else {
                    status = String(localized: "share.pdf.status.active")
                }
                let equip = EquipmentType.fromStorage(load.equipmentType)?.localizedPDFLabel ?? "—"

                return AllLoadsPDFRow(
                    dateISO: DateUtils.isoDay(load.date),
                    tripId: load.tripId,
                    route: load.route.isEmpty ? "—" : load.route,
                    equipment: equip,
                    drivenMiles: load.drivenMiles,
                    totalRate: load.totalRate,
                    ratePerMile: load.ratePerMile,
                    status: status
                )
            }
    }

    static func spec(
        rows: [AllLoadsPDFRow],
        system: MeasurementSystem = .miles,
        generatedAt: Date = Date()
    ) -> PDFReportSpec {
        let totalGross = rows.reduce(0.0) { $0 + $1.totalRate }
        let totalMiles = rows.reduce(0.0) { $0 + $1.drivenMiles }
        let avgRpm = RPMCalculator.ratePerMile(rate: totalGross, miles: totalMiles)

        let kpis = [
            PDFKpi(label: String(localized: "share.pdf.loads.count"), value: String(rows.count)),
            PDFKpi(label: String(localized: "share.pdf.loads.gross"), value: Formatters.moneyPrecise(totalGross)),
            PDFKpi(
                label: String(localized: "share.pdf.loads.distance"),
                value: Formatters.miles(totalMiles, system: system)
            ),
            PDFKpi(
                label: String(localized: "share.pdf.loads.avgRpm"),
                value: Formatters.ratePerMile(avgRpm, system: system)
            ),
        ]

        let headers = [
            String(localized: "share.pdf.col.date"),
            String(localized: "share.pdf.col.tripId"),
            String(localized: "share.pdf.col.route"),
            String(localized: "load.equipment"),
            String(localized: "share.pdf.col.distance"),
            String(localized: "share.pdf.col.rate"),
            String(localized: "analytics.share.column.rpm"),
            String(localized: "share.pdf.col.status"),
        ]
        let tableRows = rows.map { row in
            [
                row.dateISO,
                row.tripId,
                row.route,
                row.equipment,
                Formatters.miles(row.drivenMiles, system: system),
                Formatters.moneyPrecise(row.totalRate),
                Formatters.ratePerMile(row.ratePerMile, system: system),
                row.status,
            ]
        }
        let totalRow = [
            String(localized: "share.pdf.total"),
            String(rows.count),
            "",
            "",
            Formatters.miles(totalMiles, system: system),
            Formatters.moneyPrecise(totalGross),
            Formatters.ratePerMile(avgRpm, system: system),
            "",
        ]

        return PDFReportSpec(
            title: String(localized: "share.pdf.loads.title"),
            subtitle: String(localized: "share.pdf.loads.subtitle \(rows.count)"),
            generatedAtText: DateUtils.mediumDate(generatedAt),
            kpiCards: kpis,
            sections: [
                .table(
                    title: nil,
                    headers: headers,
                    weights: [0.11, 0.12, 0.25, 0.11, 0.10, 0.11, 0.10, 0.10],
                    alignments: [.left, .left, .left, .left, .right, .right, .right, .left],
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
        rows: [AllLoadsPDFRow],
        system: MeasurementSystem = .miles,
        generatedAt: Date = Date()
    ) -> Data {
        PDFEngine.render(spec(rows: rows, system: system, generatedAt: generatedAt))
    }
}
