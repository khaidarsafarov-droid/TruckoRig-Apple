import Foundation
import PDFKit
import UIKit

/// The rate con the driver picked or photographed: its bytes (kept with the load) and its text.
struct LoadSourceFile {
    var data: Data
    var fileExtension: String
    var text: String
    /// Set when the file is a scan already saved by the Scanner: link that row instead of copying it.
    var existingScanFileName: String?
}

/// Reads a picked file or a photo into rate-con text. A PDF keeps its text layer; an image-only PDF and a photo
/// go through on-device OCR (first eight pages plus the last, like Android `LoadDocumentTextExtractor`).
@MainActor
enum LoadSourceReader {
    private static let minTextLayer = 40
    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp"]

    static func read(url: URL) async -> LoadSourceFile? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        let ext = url.pathExtension.lowercased()
        let text: String
        if ext == "pdf" {
            let layer = PDFDocument(data: data)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            text = layer.count >= minTextLayer ? layer : await ocr(ScanPDFWriter.ocrPageImages(data: data))
        } else if imageExtensions.contains(ext), let image = UIImage(data: data) {
            text = await ocr([image])
        } else {
            text = (try? LoadDocumentText.read(url: url)) ?? ""
        }
        return LoadSourceFile(data: data, fileExtension: ext.isEmpty ? "bin" : ext, text: text)
    }

    static func read(image: UIImage) async -> LoadSourceFile? {
        guard let jpeg = image.jpegData(compressionQuality: 0.85) else { return nil }
        return LoadSourceFile(data: jpeg, fileExtension: "jpg", text: await ocr([image]))
    }

    private static func ocr(_ images: [UIImage]) async -> String {
        var texts: [String] = []
        for image in images {
            if let text = await OCRService.recognizeText(in: image)?.text, !text.isEmpty { texts.append(text) }
        }
        return texts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Files the source rate con with the saved load as a `LOAD` scan under a bare `scan_` / `rcpt_` / `doc_` name.
/// Mirrors Android `LoadSourceDocument.attach`.
@MainActor
enum LoadSourceAttachment {
    /// Returns the bare file name now filed with the load, or nil when it could not be kept.
    @discardableResult
    static func attach(_ source: LoadSourceFile, to load: Load, appState: AppState) -> String? {
        let media = appState.mediaRepository()
        do {
            if let existing = source.existingScanFileName,
               let scan = try appState.persistence.database.scan(fileName: existing) {
                try media.attach(scan, to: load)
                return existing
            }
            let ext = source.fileExtension
            let name = MediaNames.bare(prefix: MediaNames.prefix(forExtension: ext), extension: ext)
            let fields = StoredScanFields(
                fileName: name,
                filePath: ScanCapture.relativePath(fileName: name),
                timestampMillis: MediaClock.epochMillis(Date()),
                fileSizeBytes: Int64(source.data.count),
                pageCount: ext == "pdf" ? max(PDFDocument(data: source.data)?.pageCount ?? 1, 1) : 1,
                ocrText: source.text,
                loadId: load.id.uuidString,
                category: ScanDocumentCategory.load.rawValue
            )
            _ = try media.saveScan(fields: fields, pdf: source.data, load: load)
            return name
        } catch {
            // The load is saved; losing the copy of its file is not worth failing the save.
            AppLog.media.notice("Could not keep the rate con file with the load")
            return nil
        }
    }
}
