import Foundation

/// Sendable stop snapshot for single-load PDF rendering off `@MainActor`.
struct LoadDetailPDFStop: Equatable, Sendable {
    let typeLabel: String
    let stopNumber: Int
    let facility: String
    let address: String
    let schedule: String
    let note: String
}

/// Sendable penalty snapshot for single-load PDF rendering off `@MainActor`.
struct LoadDetailPDFPenalty: Equatable, Sendable {
    let summary: String
    let amount: Double
}

/// Sendable snapshot of a single load, built on `@MainActor` before `Task.detached`.
struct LoadDetailPDFSnapshot: Equatable, Sendable {
    let tripId: String
    let dateText: String
    let status: String
    let route: String
    let equipment: String?
    let broker: String?
    let pickupWindow: String?
    let deliveryWindow: String?
    let totalRate: Double
    let loadedMiles: Double
    let deadheadMiles: Double
    let drivenMiles: Double
    let ratePerMile: Double
    let stops: [LoadDetailPDFStop]
    let penalties: [LoadDetailPDFPenalty]
    let isDispute: Bool
    let disputeCompleted: Bool
    let disputeAmount: Double?
    let attachmentCount: Int
}

/// Converts a single load into a US Letter `PDFReportSpec`, optionally appending attached files.
enum LoadDetailPDFMapper {

    static func snapshot(from load: Load, attachmentCount: Int) -> LoadDetailPDFSnapshot {
        let status: String
        if load.isCancelled {
            status = String(localized: "share.pdf.status.cancelled")
        } else if load.isActiveDispute {
            status = String(localized: "share.pdf.status.dispute")
        } else {
            status = String(localized: "share.pdf.status.active")
        }
        let stops = load.sortedStops.map { stop -> LoadDetailPDFStop in
            let addr = stop.fullAddress.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallbackCity = [stop.city, stop.state].filter { !$0.isEmpty }.joined(separator: ", ")
            let sched: String
            if let time = stop.scheduledTime {
                let tz = stop.timezone.map { " \($0)" } ?? ""
                sched = DateUtils.mediumDate(time) + tz
            } else {
                sched = stop.scheduledTimeRaw ?? "—"
            }
            return LoadDetailPDFStop(
                typeLabel: stop.type.shortLabel,
                stopNumber: stop.stopNumber,
                facility: stop.facility?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "—",
                address: addr.isEmpty ? (fallbackCity.isEmpty ? "—" : fallbackCity) : addr,
                schedule: sched,
                note: stop.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            )
        }
        let penalties = (load.penalties ?? []).map {
            LoadDetailPDFPenalty(summary: $0.summary, amount: $0.amount)
        }
        return LoadDetailPDFSnapshot(
            tripId: load.tripId,
            dateText: DateUtils.mediumDate(load.date),
            status: status,
            route: load.route,
            equipment: EquipmentType.fromStorage(load.equipmentType)?.localizedPDFLabel,
            broker: load.broker?.trimmingCharacters(in: .whitespacesAndNewlines),
            pickupWindow: load.pickupWindow?.trimmingCharacters(in: .whitespacesAndNewlines),
            deliveryWindow: load.deliveryWindow?.trimmingCharacters(in: .whitespacesAndNewlines),
            totalRate: load.totalRate,
            loadedMiles: load.totalMiles,
            deadheadMiles: max(0, load.deadheadMiles),
            drivenMiles: load.drivenMiles,
            ratePerMile: load.ratePerMile,
            stops: stops,
            penalties: penalties,
            isDispute: load.isDispute,
            disputeCompleted: load.disputeCompleted,
            disputeAmount: load.disputeAmount,
            attachmentCount: attachmentCount
        )
    }

    static func spec(
        _ load: LoadDetailPDFSnapshot,
        system: MeasurementSystem = .miles,
        generatedAt: Date = Date()
    ) -> PDFReportSpec {
        var metadata: [PDFKeyValue] = [
            PDFKeyValue(label: String(localized: "share.pdf.col.tripId"), value: load.tripId),
            PDFKeyValue(label: String(localized: "share.pdf.col.date"), value: load.dateText),
            PDFKeyValue(label: String(localized: "share.pdf.col.status"), value: load.status),
            PDFKeyValue(
                label: String(localized: "share.pdf.load.attachments"),
                value: String(load.attachmentCount)
            ),
        ]
        if let equip = load.equipment, !equip.isEmpty {
            metadata.append(PDFKeyValue(label: String(localized: "load.equipment"), value: equip))
        }
        if let broker = load.broker, !broker.isEmpty {
            metadata.append(PDFKeyValue(label: String(localized: "share.pdf.load.broker"), value: broker))
        }

        let kpis = [
            PDFKpi(label: String(localized: "share.pdf.col.rate"), value: Formatters.moneyPrecise(load.totalRate)),
            PDFKpi(
                label: String(localized: "share.pdf.loads.distance"),
                value: Formatters.miles(load.drivenMiles, system: system)
            ),
            PDFKpi(
                label: String(localized: "analytics.share.column.rpm"),
                value: Formatters.ratePerMile(load.ratePerMile, system: system)
            ),
        ]

        var sections: [PDFSection] = []
        var breakdown: [PDFKeyValue] = [
            PDFKeyValue(
                label: String(localized: "share.pdf.load.loadedMiles"),
                value: Formatters.miles(load.loadedMiles, system: system)
            ),
            PDFKeyValue(
                label: String(localized: "load.deadhead"),
                value: Formatters.miles(load.deadheadMiles, system: system)
            ),
            PDFKeyValue(
                label: String(localized: "share.pdf.load.totalMiles"),
                value: Formatters.miles(load.drivenMiles, system: system)
            ),
        ]
        if let puWin = load.pickupWindow, !puWin.isEmpty {
            breakdown.append(PDFKeyValue(label: String(localized: "share.pdf.load.pickupWindow"), value: puWin))
        }
        if let delWin = load.deliveryWindow, !delWin.isEmpty {
            breakdown.append(PDFKeyValue(label: String(localized: "share.pdf.load.deliveryWindow"), value: delWin))
        }
        if load.isDispute {
            let disputeStatus = load.disputeCompleted
                ? String(localized: "share.pdf.load.disputeResolved")
                : String(localized: "share.pdf.status.dispute")
            let amountSuffix = load.disputeAmount.map { " · \(Formatters.moneyPrecise($0))" } ?? ""
            breakdown.append(PDFKeyValue(
                label: String(localized: "share.pdf.status.dispute"),
                value: disputeStatus + amountSuffix
            ))
        }
        sections.append(.keyValues(title: String(localized: "share.pdf.load.details"), items: breakdown))

        if !load.stops.isEmpty {
            let stopRows = load.stops.map { stop in
                let facilityAndAddr = stop.facility == "—" || stop.facility.isEmpty
                    ? stop.address
                    : "\(stop.facility)\n\(stop.address)"
                return [
                    "\(stop.typeLabel) #\(stop.stopNumber)",
                    facilityAndAddr,
                    stop.schedule,
                    stop.note.isEmpty ? "—" : stop.note,
                ]
            }
            sections.append(.table(
                title: String(localized: "share.pdf.load.stops"),
                headers: [
                    String(localized: "share.pdf.load.stopCol"),
                    String(localized: "share.pdf.col.location"),
                    String(localized: "share.pdf.load.schedule"),
                    String(localized: "share.pdf.col.note"),
                ],
                weights: [0.13, 0.42, 0.21, 0.24],
                alignments: [.left, .left, .left, .left],
                rows: stopRows
            ))
        }

        if !load.penalties.isEmpty {
            let penRows = load.penalties.map { [$0.summary, Formatters.moneyPrecise($0.amount)] }
            let penTotal = load.penalties.reduce(0.0) { $0 + $1.amount }
            sections.append(.table(
                title: String(localized: "share.pdf.load.penalties"),
                headers: [
                    String(localized: "share.pdf.col.note"),
                    String(localized: "share.pdf.col.amount"),
                ],
                weights: [0.74, 0.26],
                alignments: [.left, .right],
                rows: penRows,
                totalRow: [String(localized: "share.pdf.total"), Formatters.moneyPrecise(penTotal)]
            ))
        }

        return PDFReportSpec(
            title: String(localized: "share.pdf.load.title \(load.tripId)"),
            subtitle: load.route.isEmpty ? nil : load.route,
            generatedAtText: DateUtils.mediumDate(generatedAt),
            metadata: metadata,
            kpiCards: kpis,
            sections: sections,
            footerNote: String(localized: "share.pdf.footer.deviceOnly"),
            pageLabelFormat: String(localized: "share.pdf.pageOfFormat")
        )
    }

    static func pdfData(
        _ load: LoadDetailPDFSnapshot,
        system: MeasurementSystem = .miles,
        attachmentURLs: [URL] = [],
        generatedAt: Date = Date()
    ) -> Data {
        let base = PDFEngine.render(spec(load, system: system, generatedAt: generatedAt))
        return PDFEngine.appendAttachments(to: base, attachmentURLs: attachmentURLs)
    }
}
