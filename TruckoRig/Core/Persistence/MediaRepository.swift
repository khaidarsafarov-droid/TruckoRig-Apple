import Foundation
import UIKit

/// Writes for photos and scans: file first, then the encrypted row.
@MainActor
struct MediaRepository {

    let database: AppDatabase
    let store: MediaStore
    let saves: JournalSaveNotifier

    init(
        database: AppDatabase,
        store: MediaStore,
        onDidSave: ((JournalTables) -> Void)? = nil,
        saves: JournalSaveNotifier? = nil
    ) {
        self.database = database
        self.store = store
        self.saves = saves ?? JournalSaveNotifier(deliver: onDidSave)
    }

    @discardableResult
    func savePhoto(fields: StoredPhotoFields, jpeg: Data, load: Load?) throws -> Photo {
        let (_, storedName) = try store.writeUnique(jpeg, fileName: fields.fileName, kind: .photo)
        let photo = Photo(
            fileName: storedName,
            filePath: PhotoCapture.relativePath(fileName: storedName),
            latitude: fields.latitude,
            longitude: fields.longitude,
            city: fields.city,
            state: fields.state,
            zipCode: fields.zipCode,
            timestamp: MediaClock.date(fromEpochMillis: fields.timestampMillis)
        )
        if let load {
            photo.load = load
            var attached = load.photos ?? []
            attached.removeAll { $0.id == photo.id }
            attached.append(photo)
            load.photos = attached
        } else if let loadId = fields.loadId {
            photo.loadId = UUID(uuidString: loadId)
        }
        try database.save(photo)
        saves.saved(.photos)
        return photo
    }

    @discardableResult
    func saveScan(fields: StoredScanFields, pdf: Data, load: Load?) throws -> Scan {
        let (_, storedName) = try store.writeUnique(pdf, fileName: fields.fileName, kind: .scan)
        let scan = Scan(
            fileName: storedName,
            filePath: ScanCapture.relativePath(fileName: storedName),
            ocrText: fields.ocrText,
            timestamp: MediaClock.date(fromEpochMillis: fields.timestampMillis),
            fileSizeBytes: fields.fileSizeBytes,
            pageCount: fields.pageCount,
            category: fields.category
        )
        if let load {
            scan.load = load
            var attached = load.scans ?? []
            attached.removeAll { $0.id == scan.id }
            attached.append(scan)
            load.scans = attached
        } else if let loadId = fields.loadId {
            scan.loadId = UUID(uuidString: loadId)
        }
        try database.save(scan)
        saves.saved(.scans)
        return scan
    }

    func attach(_ photo: Photo, to load: Load?) throws {
        photo.load = load
        if load == nil { photo.loadId = nil }
        try database.save(photo)
        saves.saved(.photos)
    }

    /// Linking a scan to a load files it as `LOAD`, matching `ScanRepository.linkScanToLoad`.
    func attach(_ scan: Scan, to load: Load?) throws {
        scan.load = load
        if load == nil {
            scan.loadId = nil
        } else {
            scan.documentCategory = .load
        }
        try database.save(scan)
        saves.saved(.scans)
    }

    /// Links the saved scan named `fileName` to a record. False when there is no such scan.
    @discardableResult
    func link(scanFileName fileName: String, to type: ScanLinkType, id: String) throws -> Bool {
        guard let scan = try database.scan(fileName: fileName) else { return false }
        scan.linkedEntityType = type.rawValue
        scan.linkedEntityId = id
        try database.save(scan)
        saves.saved(.scans)
        return true
    }

    func updateCategory(_ scan: Scan, category: ScanDocumentCategory) throws {
        scan.documentCategory = category
        try database.save(scan)
        saves.saved(.scans)
    }

    func updateDocTag(_ photo: Photo, tag: LoadDocTag?) throws {
        photo.docTag = tag?.rawValue
        try database.save(photo)
        saves.saved(.photos)
    }

    func updateDocTag(_ scan: Scan, tag: LoadDocTag?) throws {
        scan.docTag = tag?.rawValue
        try database.save(scan)
        saves.saved(.scans)
    }

    func delete(_ photo: Photo) throws {
        store.delete(fileName: photo.fileName, filePath: photo.filePath, kind: .photo)
        try database.delete(photo)
        saves.saved(.photos)
    }

    func delete(_ scan: Scan) throws {
        store.delete(fileName: scan.fileName, filePath: scan.filePath, kind: .scan)
        try database.delete(scan)
        saves.saved(.scans)
    }

    func deleteFiles(_ media: AppDatabase.RemovedMedia) {
        for photo in media.photos {
            store.delete(fileName: photo.fileName, filePath: photo.filePath, kind: .photo)
        }
        for scan in media.scans {
            store.delete(fileName: scan.fileName, filePath: scan.filePath, kind: .scan)
        }
    }

    func cleanupOrphanScans(known: [Scan]) -> Int {
        let paths = Set(known.compactMap(\.filePath).filter { !$0.isEmpty })
        let names = Set(known.map(\.fileName))
        return store.cleanupOrphanScans(knownRelativePaths: paths.union(names))
    }
}
