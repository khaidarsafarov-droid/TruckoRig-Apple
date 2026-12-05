import Foundation
import UIKit

/// Files a shared or opened document into the journal section the driver picked.
@MainActor
enum InboundFileCommit {
    static func saveGallery(
        bytes: Data,
        fileName: String,
        text: String,
        category: ScanDocumentCategory,
        media: MediaRepository
    ) throws {
        try saveDocument(
            bytes: bytes, fileName: fileName, text: text, pageCount: 1,
            category: category, load: nil, media: media
        )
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
