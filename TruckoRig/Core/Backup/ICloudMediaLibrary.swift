import Foundation

/// Photos, scans, and receipt files on this phone, shaped for the iCloud manifest.
///
/// The Telegram token is never read here. Text fields are redacted
/// by `ICloudMediaPolicy` before they are written. Photo bytes are copied as they are, including
/// location, date, and time, then the upload is encrypted. Recognized document text is left out
/// of the manifest.
enum ICloudMediaLibrary {
    struct Snapshot: Equatable {
        var items: [ICloudMediaPolicy.Item]
        var bytes: [String: Data]
    }

    struct Applied: Equatable {
        var restored: Int
        var recordIds: [String]
    }

    static func snapshot(graph: AppDatabase.StoredGraph, store: MediaStore) -> Snapshot {
        let trips = Dictionary(uniqueKeysWithValues: graph.loads.map { ($0.id, $0.tripId) })
        var items: [ICloudMediaPolicy.Item] = []
        var bytes: [String: Data] = [:]
        for photo in graph.photos {
            guard let relative = ICloudMediaPolicy.canonicalRelativePath(
                kind: ICloudMediaPolicy.Kind.photo,
                fileName: photo.fileName
            ), let data = fileData(photo.fileName, filePath: photo.filePath, kind: .photo, store: store) else { continue }
            let stamp = modifiedAt(photo.fileName, filePath: photo.filePath, kind: .photo, store: store)
            items.append(ICloudMediaPolicy.Item(
                recordId: photo.id.uuidString,
                kind: ICloudMediaPolicy.Kind.photo,
                fileName: photo.fileName,
                relativePath: relative,
                modifiedAt: stamp,
                loadId: (photo.loadId ?? photo.load?.id)?.uuidString,
                tripId: (photo.loadId ?? photo.load?.id).flatMap { trips[$0] },
                latitude: photo.latitude,
                longitude: photo.longitude,
                city: photo.city,
                state: photo.state,
                zipCode: photo.zipCode,
                timestampMillis: millis(photo.timestamp),
                caption: photo.caption,
                docTag: photo.docTag
            ))
            bytes[relative] = data
        }
        for scan in graph.scans {
            guard let relative = ICloudMediaPolicy.canonicalRelativePath(
                kind: ICloudMediaPolicy.Kind.scan,
                fileName: scan.fileName
            ), let data = fileData(scan.fileName, filePath: scan.filePath, kind: .scan, store: store) else { continue }
            let stamp = modifiedAt(scan.fileName, filePath: scan.filePath, kind: .scan, store: store)
            items.append(ICloudMediaPolicy.Item(
                recordId: scan.id.uuidString,
                kind: ICloudMediaPolicy.Kind.scan,
                fileName: scan.fileName,
                relativePath: relative,
                modifiedAt: stamp,
                loadId: (scan.loadId ?? scan.load?.id)?.uuidString,
                tripId: (scan.loadId ?? scan.load?.id).flatMap { trips[$0] },
                timestampMillis: millis(scan.timestamp),
                ocrText: scan.ocrText,
                title: scan.title,
                pageCount: scan.pageCount,
                category: scan.category,
                docTag: scan.docTag
            ))
            bytes[relative] = data
        }
        appendReceipts(graph: graph, store: store, items: &items, bytes: &bytes)
        return Snapshot(items: items, bytes: bytes)
    }

    /// Diesel, expense, and maintenance receipt files. The journal JSON already names the path.
    private static func appendReceipts(
        graph: AppDatabase.StoredGraph,
        store: MediaStore,
        items: inout [ICloudMediaPolicy.Item],
        bytes: inout [String: Data]
    ) {
        var paths: [(id: String, path: String)] = []
        for fill in graph.diesel {
            if let path = fill.receiptFileName?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty {
                paths.append((fill.id.uuidString, path))
            }
        }
        for expense in graph.expenses {
            if let path = expense.receiptFileName?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty {
                paths.append((expense.id.uuidString, path))
            }
        }
        for entry in graph.maintenanceArchive {
            for path in MaintenancePhotoPaths.split(entry.photoPath) {
                paths.append((entry.id, path))
            }
        }
        var uploaded = Set<String>()
        paths = paths.filter { uploaded.insert($0.path).inserted }
        for pair in paths {
            let fileName = (pair.path as NSString).lastPathComponent
            guard let relative = ICloudMediaPolicy.canonicalRelativePath(
                kind: ICloudMediaPolicy.Kind.receipt,
                fileName: fileName
            ) else { continue }
            let url = store.receiptFile(relativePath: pair.path) ?? store.receiptFile(relativePath: relative)
            guard let url, let data = try? Data(contentsOf: url) else { continue }
            items.append(ICloudMediaPolicy.Item(
                recordId: pair.id,
                kind: ICloudMediaPolicy.Kind.receipt,
                fileName: fileName,
                relativePath: relative
            ))
            bytes[relative] = data
        }
    }

    /// Writes bytes first, then the row. A load id that is not on this phone is left blank
    /// so the foreign key does not fail. One bad file does not stop the rest.
    /// A row already on this phone (often just restored from backup.json) keeps its document tag,
    /// record link, load link and recognized text instead of being blanked by the upsert. The
    /// manifest's tag fills only a row without one; it carries no recognized text or record link.
    static func apply(
        _ payload: ICloudMediaRestorePayload,
        to database: AppDatabase,
        media: MediaStore,
        loads: [Load]
    ) -> Applied {
        var restored = 0
        var ids: [String] = []
        let graph = try? database.fetchGraph()
        let scans = Dictionary((graph?.scans ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let photos = Dictionary((graph?.photos ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for item in payload.files {
            guard let data = payload.bytes[item.relativePath] else { continue }
            let loadId = resolvedLoadId(item, loads: loads)
            do {
                if item.kind == ICloudMediaPolicy.Kind.receipt {
                    _ = try media.writeReceipt(data: data, fileName: item.fileName)
                    restored += 1
                    ids.append(item.recordId)
                    continue
                }
                if item.kind == ICloudMediaPolicy.Kind.scan {
                    try media.write(data, fileName: item.fileName, kind: .scan)
                    let id = stableId(item.recordId)
                    let previous = scans[id]
                    let scan = Scan(
                        id: id,
                        fileName: item.fileName,
                        filePath: item.relativePath,
                        ocrText: nonBlank(item.ocrText) ?? previous?.ocrText,
                        title: item.title,
                        timestamp: date(item.timestampMillis),
                        fileSizeBytes: Int64(data.count),
                        pageCount: item.pageCount,
                        category: item.category.isEmpty ? ScanDocumentCategory.other.rawValue : item.category,
                        linkedEntityType: previous?.linkedEntityType,
                        linkedEntityId: previous?.linkedEntityId
                    )
                    scan.loadId = loadId ?? previous?.loadId
                    scan.docTag = previous?.docTag ?? LoadDocTag.fromStored(item.docTag)?.rawValue
                    try database.save(scan)
                } else {
                    try media.write(data, fileName: item.fileName, kind: .photo)
                    let id = stableId(item.recordId)
                    let previous = photos[id]
                    let photo = Photo(
                        id: id,
                        fileName: item.fileName,
                        filePath: item.relativePath,
                        latitude: item.latitude,
                        longitude: item.longitude,
                        city: item.city,
                        state: item.state,
                        zipCode: item.zipCode,
                        timestamp: date(item.timestampMillis),
                        caption: item.caption ?? previous?.caption
                    )
                    photo.loadId = loadId ?? previous?.loadId
                    photo.docTag = previous?.docTag ?? LoadDocTag.fromStored(item.docTag)?.rawValue
                    try database.save(photo)
                }
                restored += 1
                ids.append(item.recordId)
            } catch {
                continue
            }
        }
        return Applied(restored: restored, recordIds: ids)
    }

    private static func resolvedLoadId(_ item: ICloudMediaPolicy.Item, loads: [Load]) -> UUID? {
        if let raw = item.loadId, let uuid = UUID(uuidString: raw), loads.contains(where: { $0.id == uuid }) {
            return uuid
        }
        let trip = item.tripId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trip.isEmpty {
            let matches = loads.filter { $0.tripId == trip }
            if matches.count == 1 { return matches[0].id }
        }
        return nil
    }

    private static func nonBlank(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    private static func stableId(_ recordId: String) -> UUID {
        UUID(uuidString: recordId) ?? BackupIdentity.deterministicUUID(recordId)
    }

    private static func fileData(
        _ fileName: String,
        filePath: String?,
        kind: MediaStore.Kind,
        store: MediaStore
    ) -> Data? {
        guard let url = store.existingFile(fileName: fileName, filePath: filePath, kind: kind) else { return nil }
        return try? Data(contentsOf: url)
    }

    private static func modifiedAt(
        _ fileName: String,
        filePath: String?,
        kind: MediaStore.Kind,
        store: MediaStore
    ) -> Int64 {
        guard let url = store.existingFile(fileName: fileName, filePath: filePath, kind: kind),
              let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return 0 }
        return Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    private static func millis(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    private static func date(_ millis: Int64) -> Date {
        Date(timeIntervalSince1970: Double(millis) / 1000)
    }
}
