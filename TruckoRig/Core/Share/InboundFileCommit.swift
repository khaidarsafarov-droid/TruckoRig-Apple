import Foundation
import UIKit

/// Files a shared or opened document into the journal section the driver picked.
@MainActor
enum InboundFileCommit {
    struct Result: Equatable {
        var section: InboundFileSection
        var loadIDs: [UUID]
    }

    /// Drains type choices the share sheet wrote into the App Group.
    static func receive(
        loads: [Load],
        repository: LoadRepository,
        finance: FinanceRepository,
        media: MediaRepository,
        store: MediaStore,
        week: TruckingWeek,
        metric: Bool,
        inboxRoot: URL? = nil,
        onFiled: (Result) -> Void
    ) {
        guard let root = inboxRoot ?? ShareImportContainer.rootURL() else { return }
        let inbox = ShareImportInbox(root: root)
        let pending = (try? inbox.pendingTyped()) ?? []
        for record in pending {
            let bytes = (try? inbox.fileData(for: record)) ?? Data()
            let name = record.originalFileName ?? "shared.bin"
            if let result = try? apply(
                kind: record.kind,
                fileName: name,
                text: record.sourceText,
                bytes: bytes,
                pageCount: record.pageCount,
                loads: loads,
                repository: repository,
                finance: finance,
                media: media,
                store: store,
                week: week,
                metric: metric
            ) {
                onFiled(result)
            }
            try? inbox.removeTyped(record.id)
        }
    }

    static func apply(
        kind: InboundFileKind,
        fileName: String,
        text: String,
        bytes: Data,
        pageCount: Int,
        loads: [Load],
        repository: LoadRepository,
        finance: FinanceRepository,
        media: MediaRepository,
        store: MediaStore,
        week: TruckingWeek,
        metric: Bool
    ) throws -> Result {
        let route = InboundFileRouter.route(kind: kind, fileName: fileName)
        switch kind.section {
        case .loads:
            return try fileLoad(
                text: text, bytes: bytes, fileName: fileName, pageCount: pageCount,
                loads: loads, repository: repository, media: media
            )
        case .diesel:
            try fileDiesel(
                route: route, text: text, bytes: bytes, fileName: fileName,
                finance: finance, store: store, week: week, metric: metric
            )
        case .paycheck:
            try filePaycheck(text: text, bytes: bytes, fileName: fileName, finance: finance, store: store)
        case .expenses:
            try fileExpense(text: text, bytes: bytes, fileName: fileName, finance: finance, store: store)
        case .maintenance:
            try fileMaintenance(text: text, bytes: bytes, fileName: fileName, finance: finance, store: store)
        case .gallery:
            let category = kind.scanCategory ?? .other
            try saveDocument(
                bytes: bytes, fileName: fileName, text: text, pageCount: pageCount,
                category: category, load: nil, media: media
            )
        }
        return Result(section: kind.section, loadIDs: [])
    }

    private static func fileLoad(
        text: String,
        bytes: Data,
        fileName: String,
        pageCount: Int,
        loads: [Load],
        repository: LoadRepository,
        media: MediaRepository
    ) throws -> Result {
        let decision = InboundFileGate.decide(text: text, fileName: fileName, hasFile: !bytes.isEmpty)
        if case .importLoads(let fields) = decision {
            let ids = insert(
                fields, text: text, bytes: bytes, fileName: fileName, pageCount: pageCount,
                loads: loads, repository: repository, media: media
            )
            if !ids.isEmpty {
                return Result(section: .loads, loadIDs: ids)
            }
        }
        try saveDocument(
            bytes: bytes, fileName: fileName, text: text, pageCount: pageCount,
            category: .load, load: nil, media: media
        )
        return Result(section: .loads, loadIDs: [])
    }

    private static func insert(
        _ fields: [ShareLoadFields],
        text: String,
        bytes: Data,
        fileName: String,
        pageCount: Int,
        loads: [Load],
        repository: LoadRepository,
        media: MediaRepository
    ) -> [UUID] {
        var saved = loads.map {
            ShareImportNote.fingerprint(storageTripId: $0.tripId, rawMessage: $0.rawMessage)
        }
        var taken = Set(loads.map(\.tripId))
        var batch: [ShareImportFingerprint] = []
        var ids: [UUID] = []
        let hash = bytes.isEmpty ? nil : ShareFileHash.sha256Hex(data: bytes)
        repository.batch {
            for item in fields {
                let plan = ShareLoadCommit.plan(
                    fields: item,
                    fileSHA256: hash,
                    sourceText: text,
                    existing: saved + batch,
                    takenStorageIds: taken
                )
                guard case .insert(let draft) = plan else { continue }
                guard let load = try? repository.create(draft) else { continue }
                try? saveDocument(
                    bytes: bytes, fileName: fileName, text: text, pageCount: pageCount,
                    category: .load, load: load, media: media
                )
                ids.append(load.id)
                taken.insert(load.tripId)
                let recovered = ShareImportNote.fingerprint(storageTripId: load.tripId, rawMessage: load.rawMessage)
                saved.append(
                    ShareImportFingerprint(tripId: recovered.tripId, broker: recovered.broker, fileSHA256: nil)
                )
                batch.append(ShareImportFingerprint(tripId: item.tripId, broker: item.broker, fileSHA256: hash))
            }
        }
        return ids
    }

    private static func fileDiesel(
        route: InboundFileRoute,
        text: String,
        bytes: Data,
        fileName: String,
        finance: FinanceRepository,
        store: MediaStore,
        week: TruckingWeek,
        metric: Bool
    ) throws {
        if route.importSpreadsheet, let rows = spreadsheetRows(bytes: bytes, text: text, fileName: fileName),
           let parsed = try? DieselSpreadsheetParser.parse(
            rows: rows, fileName: fileName, week: week, metricFallback: metric
           ) {
            let ref = WeekRef(weekNumber: parsed.weekNumber, year: parsed.year)
            let fallback = week.startDate(of: ref) ?? Date()
            let fills = parsed.fills.map { fill in
                let location = fuelLocation(route.marksDEF, fill.location, nil)
                return Diesel(
                    gallons: fill.gallons ?? 0,
                    totalCost: fill.totalAmount,
                    pricePerGallon: fill.pricePerGallon ?? 0,
                    location: location,
                    date: DieselSpreadsheetParser.transactionDate(fill.transactionDate, week: week, fallback: fallback),
                    discountPricePerGallon: fill.discountPricePerGallon,
                    rawText: fill.rawLine,
                    sourceFileName: fileName
                )
            }
            if !fills.isEmpty {
                try finance.importDiesel(removing: [], fills: fills)
                return
            }
        }
        let parsed = DieselTextParser.parse(text)
        let receipt = try storeReceipt(bytes, fileName: fileName, store: store)
        _ = try finance.addDiesel(
            gallons: parsed?.gallons ?? 0,
            totalCost: parsed?.totalAmount ?? 0,
            pricePerGallon: parsed?.pricePerGallon ?? 0,
            location: fuelLocation(route.marksDEF, parsed?.location, parsed?.vendor),
            state: nil,
            date: day(parsed?.date),
            odometer: nil,
            discountPricePerGallon: parsed?.discountPricePerGallon,
            rawText: text.isEmpty ? nil : text,
            receiptFileName: receipt,
            sourceFileName: fileName
        )
    }

    private static func filePaycheck(
        text: String,
        bytes: Data,
        fileName: String,
        finance: FinanceRepository,
        store: MediaStore
    ) throws {
        let parsed = PaycheckTextParser.parse(text, fileName: fileName)
        let receipt = try storeReceipt(bytes, fileName: fileName, store: store)
        _ = try finance.addPaycheck(
            amount: parsed?.netAmount ?? 0,
            date: day(parsed?.weekStartDate),
            company: nil,
            notes: nil,
            grossAmount: parsed?.grossAmount,
            driverName: parsed?.driverName,
            rawText: text.isEmpty ? nil : text,
            sourceFileName: receipt
        )
    }

    private static func fileExpense(
        text: String,
        bytes: Data,
        fileName: String,
        finance: FinanceRepository,
        store: MediaStore
    ) throws {
        let today = isoDay(Date())
        let parsed = ServiceReceiptParser.parse(text, defaultDate: today)
        let receipt = try storeReceipt(bytes, fileName: fileName, store: store)
        let title = parsed.serviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let description = (title?.isEmpty == false ? title : nil) ?? fileName
        _ = try finance.addExpense(
            amount: parsed.amount ?? 0,
            description: description,
            date: day(parsed.date),
            receiptFileName: receipt
        )
    }

    private static func fileMaintenance(
        text: String,
        bytes: Data,
        fileName: String,
        finance: FinanceRepository,
        store: MediaStore
    ) throws {
        let today = isoDay(Date())
        let parsed = ServiceReceiptParser.parse(text, defaultDate: today)
        let receipt = try storeReceipt(bytes, fileName: fileName, store: store)
        let title = parsed.serviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (title?.isEmpty == false ? title : nil) ?? fileName
        let lines = parsed.lineItems.isEmpty
            ? [ServiceReceiptLine(description: name, amount: parsed.amount ?? 0)]
            : parsed.lineItems
        let entries = lines.map { line in
            MaintenanceArchiveEntry(
                serviceName: name,
                serviceDate: parsed.date ?? today,
                description: line.description.isEmpty ? name : line.description,
                amount: MoneyCents.fromDollars(line.amount),
                photoPath: receipt,
                ocrText: text.isEmpty ? nil : text,
                createdAt: Int64(Date().timeIntervalSince1970 * 1000)
            )
        }
        try finance.addArchive(entries)
    }

    private static func saveDocument(
        bytes: Data,
        fileName: String,
        text: String,
        pageCount: Int,
        category: ScanDocumentCategory,
        load: Load?,
        media: MediaRepository
    ) throws {
        guard !bytes.isEmpty else { return }
        let ext = (fileName as NSString).pathExtension.lowercased()
        let images: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp"]
        if images.contains(ext), let image = UIImage(data: bytes), let jpeg = image.jpegData(compressionQuality: 0.85) {
            let fields = StoredPhotoFields.make(
                tripId: load?.tripId,
                loadDate: load.map { isoDay($0.date) },
                location: LocationStamp(),
                timestamp: Date(),
                loadId: load?.id.uuidString
            )
            _ = try media.savePhoto(fields: fields, jpeg: jpeg, load: load)
            return
        }
        let suffix = ext.isEmpty ? "bin" : ext
        let name = "inbound_\(UUID().uuidString).\(suffix)"
        let fields = StoredScanFields(
            fileName: name,
            filePath: ScanCapture.relativePath(fileName: name),
            timestampMillis: MediaClock.epochMillis(Date()),
            fileSizeBytes: Int64(bytes.count),
            pageCount: max(pageCount, 1),
            ocrText: String(text.prefix(ShareImportNote.bodyLimit)),
            loadId: load?.id.uuidString,
            category: category.rawValue
        )
        _ = try media.saveScan(fields: fields, pdf: bytes, load: load)
    }

    private static func storeReceipt(_ bytes: Data, fileName: String, store: MediaStore) throws -> String? {
        guard !bytes.isEmpty else { return nil }
        let ext = (fileName as NSString).pathExtension.lowercased()
        let suffix = ext.isEmpty ? "bin" : ext
        return try store.writeReceipt(data: bytes, fileName: "inbound_\(UUID().uuidString).\(suffix)")
    }

    private static func spreadsheetRows(bytes: Data, text: String, fileName: String) -> [[String]]? {
        let ext = (fileName as NSString).pathExtension.lowercased()
        if ext == "csv" {
            let rows = text.split(whereSeparator: \.isNewline).map { line in
                line.split(separator: ",", omittingEmptySubsequences: false).map {
                    String($0).trimmingCharacters(in: .whitespaces)
                }
            }
            return rows.count >= 2 ? rows : nil
        }
        if ext == "xlsx" {
            return try? DieselWorkbook.rows(from: bytes)
        }
        return nil
    }

    private static func fuelLocation(_ def: Bool, _ location: String?, _ vendor: String?) -> String? {
        let parts = [def ? "DEF" : nil, location, vendor]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func day(_ iso: String?) -> Date {
        guard let iso, let date = isoFormatter.date(from: String(iso.prefix(10))) else { return Date() }
        return date
    }

    private static func isoDay(_ date: Date) -> String {
        isoFormatter.string(from: date)
    }

    private static let isoFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}
