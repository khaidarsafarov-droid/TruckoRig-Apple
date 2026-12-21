import Foundation
import ImageIO
import UIKit

/// On-disk storage for photos and scans.
///
/// Android keeps files in `getExternalFilesDir()/photos` and `.../scans` and stores the absolute
/// path. Here the same folder names live under the account directory, and the database stores the
/// relative path (`photos/name.jpg`) because the iOS container path is not stable.
struct MediaStore {

    enum Kind: String {
        case photo
        case scan

        var directoryName: String {
            switch self {
            case .photo: return PhotoCapture.directoryName
            case .scan: return ScanCapture.directoryName
            }
        }

        /// Folder used before this stage renamed storage to the Android names.
        var legacyDirectoryName: String {
            switch self {
            case .photo: return "Photos"
            case .scan: return "Scans"
            }
        }
    }

    let root: URL

    init(scope: AccountScope, root: URL? = nil) {
        if let root {
            self.root = root
        } else {
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.root = documents
                .appendingPathComponent("Media", isDirectory: true)
                .appendingPathComponent(scope.storeKey, isDirectory: true)
        }
    }

    func directory(for kind: Kind) -> URL {
        let directory = root.appendingPathComponent(kind.directoryName, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func url(for fileName: String, kind: Kind) -> URL? {
        guard let name = MediaPathRules.fileName(fileName) else { return nil }
        return directory(for: kind).appendingPathComponent(name)
    }

    /// Resolves a stored relative path, then the legacy `Photos`/`Scans` folders.
    ///
    /// Absolute paths and `..` are refused. An old absolute path from a previous build is not opened.
    func existingFile(fileName: String, filePath: String?, kind: Kind) -> URL? {
        if let filePath, !filePath.isEmpty, let relative = MediaPathRules.url(relative: filePath, under: root),
           FileManager.default.fileExists(atPath: relative.path) {
            return relative
        }
        if let current = url(for: fileName, kind: kind), FileManager.default.fileExists(atPath: current.path) {
            return current
        }
        guard let name = MediaPathRules.fileName(fileName) else { return nil }
        let legacy = root
            .appendingPathComponent(kind.legacyDirectoryName, isDirectory: true)
            .appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: legacy.path) { return legacy }
        return nil
    }

    func write(_ data: Data, fileName: String, kind: Kind) throws -> URL {
        guard !data.isEmpty, let url = url(for: fileName, kind: kind) else { throw MediaStoreError.encodingFailed }
        try data.write(to: url, options: Self.writeOptions)
        return url
    }

    /// Writes `data` without overwriting an existing file of the same name. When a collision
    /// occurs (for example, same-second batch imports), disambiguates the name via
    /// `AttachmentNaming.uniqueFileName` and returns the actual file name stored.
    func writeUnique(_ data: Data, fileName: String, kind: Kind) throws -> (url: URL, fileName: String) {
        guard !data.isEmpty, let baseName = MediaPathRules.fileName(fileName) else {
            throw MediaStoreError.encodingFailed
        }
        let dir = directory(for: kind)
        let exclusiveOptions: Data.WritingOptions = [
            .withoutOverwriting,
            .completeFileProtectionUntilFirstUserAuthentication,
        ]
        for _ in 0..<16 {
            let candidate = AttachmentNaming.uniqueFileName(baseName) { name in
                FileManager.default.fileExists(atPath: dir.appendingPathComponent(name).path)
            }
            let target = dir.appendingPathComponent(candidate)
            do {
                try data.write(to: target, options: exclusiveOptions)
                return (target, candidate)
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                continue
            }
        }
        let ns = baseName as NSString
        let ext = ns.pathExtension
        let stem = ext.isEmpty ? baseName : ns.deletingPathExtension
        let fallback = ext.isEmpty
            ? "\(stem)_\(UUID().uuidString.prefix(8))"
            : "\(stem)_\(UUID().uuidString.prefix(8)).\(ext)"
        let url = try write(data, fileName: fallback, kind: kind)
        return (url, fallback)
    }

    /// Data Protection encrypts the file after the first unlock, including while a background
    /// iCloud upload runs. The file stays in the device backup: Apple's backup guidance says a
    /// document the driver cannot download again must survive a restore. Backup exclusion is
    /// reserved for the temporary share inbox, which the journal replaces.
    static let writeOptions: Data.WritingOptions = [
        .atomic,
        .completeFileProtectionUntilFirstUserAuthentication,
    ]

    func loadImage(named fileName: String, filePath: String? = nil, kind: Kind) -> UIImage? {
        guard let url = existingFile(fileName: fileName, filePath: filePath, kind: kind) else { return nil }
        if kind == .scan || url.pathExtension.lowercased() == "pdf" {
            return ScanPDFWriter.firstPageImage(at: url)
        }
        return UIImage(contentsOfFile: url.path)
    }

    func thumbnail(named fileName: String, filePath: String? = nil, kind: Kind, maxPixel: CGFloat = 300) -> UIImage? {
        guard let url = existingFile(fileName: fileName, filePath: filePath, kind: kind),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil)
        else { return nil }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return loadImage(named: fileName, filePath: filePath, kind: kind)
        }
        return UIImage(cgImage: cgImage)
    }

    static let receiptsDirectoryName = "receipts"

    /// JPEG of a diesel, paycheck, or parking receipt. Returns `receipts/<file>`.
    func saveJPEG(_ image: UIImage, quality: CGFloat = 0.8) throws -> String {
        guard let data = image.jpegData(compressionQuality: quality) else {
            throw MediaStoreError.encodingFailed
        }
        return try writeReceipt(data: data, fileName: "receipt_\(UUID().uuidString).jpg")
    }

    /// Copies receipt bytes with no load watermark. Returns `receipts/<file>`.
    func writeReceipt(data: Data, fileName: String) throws -> String {
        guard !data.isEmpty else { throw MediaStoreError.encodingFailed }
        let directory = root.appendingPathComponent(Self.receiptsDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let name = MediaPathRules.fileName(fileName) else { throw MediaStoreError.encodingFailed }
        try data.write(to: directory.appendingPathComponent(name), options: Self.writeOptions)
        return "\(Self.receiptsDirectoryName)/\(name)"
    }

    /// The one receipt resolver: a bare file name (or any legacy `receipts/x`, absolute or
    /// `file://` path) -> the file of that name in this account's `receipts/` folder, if present.
    func resolveReceipt(_ stored: String?) -> URL? {
        guard let name = ExpenseRecordRules.receiptName(stored) else { return nil }
        return receiptFile(relativePath: "\(Self.receiptsDirectoryName)/\(name)")
    }

    /// Saves a receipt JPEG and returns the bare file name (other expenses store names, not paths).
    func saveReceiptJPEGName(_ image: UIImage, quality: CGFloat = 0.8) throws -> String {
        let relative = try saveJPEG(image, quality: quality)
        return ExpenseRecordRules.receiptName(relative) ?? relative
    }

    /// Removes a receipt by its stored name (or legacy path). Missing files are ignored.
    func deleteReceipt(named stored: String?) {
        guard let url = resolveReceipt(stored) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func receiptFile(relativePath: String) -> URL? {
        guard let url = MediaPathRules.url(relative: relativePath, under: root),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func receiptImage(relativePath: String) -> UIImage? {
        guard let url = receiptFile(relativePath: relativePath) else { return nil }
        if url.pathExtension.lowercased() == "pdf" {
            return ScanPDFWriter.firstPageImage(at: url)
        }
        return UIImage(contentsOfFile: url.path)
    }

    /// Small preview of a stored receipt or attached photo, decoded without loading the full image.
    func receiptThumbnail(relativePath: String, maxPixel: CGFloat = 200) -> UIImage? {
        guard let url = receiptFile(relativePath: relativePath) else { return nil }
        if url.pathExtension.lowercased() == "pdf" {
            return ScanPDFWriter.firstPageImage(at: url)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return receiptImage(relativePath: relativePath)
        }
        return UIImage(cgImage: cgImage)
    }

    func deleteReceipt(relativePath: String) {
        guard let url = receiptFile(relativePath: relativePath) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func delete(fileName: String, filePath: String? = nil, kind: Kind) {
        if let url = existingFile(fileName: fileName, filePath: filePath, kind: kind) {
            try? FileManager.default.removeItem(at: url)
        }
        if let url = url(for: fileName, kind: kind) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// PDF files in `scans/` that no row references. Called when the scan gallery opens.
    func cleanupOrphanScans(knownRelativePaths: Set<String>) -> Int {
        let directory = directory(for: .scan)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return 0 }
        let orphans = OrphanScanCleanup.unreferenced(fileNames: names, knownRelativePaths: knownRelativePaths)
        var removed = 0
        for name in orphans where MediaPathRules.fileName(name) != nil {
            let url = directory.appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
                continue
            }
            if (try? FileManager.default.removeItem(at: url)) != nil {
                removed += 1
            }
        }
        return removed
    }
}

enum MediaStoreError: Error, LocalizedError {
    case directoryUnavailable
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .directoryUnavailable: return String(localized: "media.error.directory")
        case .encodingFailed: return String(localized: "media.error.encoding")
        }
    }
}
