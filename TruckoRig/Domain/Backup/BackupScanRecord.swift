import Foundation

/// Android `BackupScan`: one saved document's row (the bytes travel separately: iCloud media on iOS,
/// `media/scans/<id>` in an Android zip). Same JSON keys on both phones.
///
/// `linkedEntityType` / `linkedEntityId` are new keys (Camera/Scan). Files that predate them read as no link.
/// In the file, an expense link id is the expense's Android `id` and a load link id or `loadId` is the
/// load's id in this file's `loads[]`, so the link survives a restore on the other platform.
public struct BackupScan: Equatable, Sendable {
    public var id: String
    public var fileName: String
    public var filePath: String
    public var timestamp: Int64
    public var fileSizeBytes: Int64
    public var pageCount: Int
    public var ocrText: String
    public var loadId: String?
    public var category: String
    public var linkedEntityType: String?
    public var linkedEntityId: String?
    /// GB-138 2.7 LoadDocTag raw value (BOL, RATE_CON, ...); nil is untagged.
    public var docTag: String?

    public init(
        id: String,
        fileName: String,
        filePath: String = "",
        timestamp: Int64 = 0,
        fileSizeBytes: Int64 = 0,
        pageCount: Int = 1,
        ocrText: String = "",
        loadId: String? = nil,
        category: String = "OTHER",
        linkedEntityType: String? = nil,
        linkedEntityId: String? = nil,
        docTag: String? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.filePath = filePath
        self.timestamp = timestamp
        self.fileSizeBytes = fileSizeBytes
        self.pageCount = pageCount
        self.ocrText = ocrText
        self.loadId = loadId
        self.category = category
        self.linkedEntityType = linkedEntityType
        self.linkedEntityId = linkedEntityId
        self.docTag = docTag
    }
}

/// Rewrites a scan link id between this phone's ids and the ids written in the backup file.
/// Load, expense, diesel and paycheck ids differ per platform, so each has a lookup table; a type without a
/// table (maintenance: the visit's `createdAt` millis) passes through. A missing entry drops the link
/// instead of pointing it at the wrong row.
public enum BackupScanLinks {
    public static func translate(type: String?, id: String?, tables: [ScanLinkType: [String: String]]) -> String? {
        guard let id, !id.isEmpty, let kind = ScanLinkType.fromKey(type) else { return nil }
        guard let table = tables[kind] else { return id }
        return table[id]
    }
}

/// Android BackupPhoto: a photo row whose bytes travel in the .zip as media/photos/<id>
/// (GB-138 5.5). GPS, place and time come from the row, the JPEG keeps its own EXIF.
public struct BackupPhoto: Equatable, Sendable {
    public var id: String
    public var fileName: String
    public var filePath: String
    public var latitude: Double
    public var longitude: Double
    public var city: String
    public var state: String
    public var zipCode: String
    public var timestamp: Int64
    public var loadId: String?
    /// GB-138 2.7 document tag (`LoadDocTag` raw value). Nil when untagged or unknown.
    public var docTag: String?

    public init(
        id: String,
        fileName: String,
        filePath: String = "",
        latitude: Double = 0,
        longitude: Double = 0,
        city: String = "",
        state: String = "",
        zipCode: String = "",
        timestamp: Int64 = 0,
        loadId: String? = nil,
        docTag: String? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.filePath = filePath
        self.latitude = latitude
        self.longitude = longitude
        self.city = city
        self.state = state
        self.zipCode = zipCode
        self.timestamp = timestamp
        self.loadId = loadId
        self.docTag = docTag
    }
}
