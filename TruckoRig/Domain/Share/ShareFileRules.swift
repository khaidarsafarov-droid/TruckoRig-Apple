import Foundation

/// Limits for a file a share sheet is allowed to copy.
///
/// The extension checks the size and the file header before it copies the file or opens it
/// as a PDF. The extension and the journal then keep at most `maxPages` pages and `maxText`
/// characters.
public enum ShareFileRules {
    public static let maxBytes = 20 * 1024 * 1024
    public static let maxPages = 30
    public static let maxText = 100_000
    /// Inbox rows older than this are deleted the next time the app or the extension runs.
    public static let staleInterval: TimeInterval = 7 * 24 * 60 * 60

    /// Pages read from a PDF of `total` pages: all of them up to `maxPages`; past that the first `maxPages - 1`
    /// and the last one, because the carrier total often sits on the last page of a long rate confirmation.
    public static func pageIndices(total: Int) -> [Int] {
        guard total > maxPages else { return Array(0..<max(total, 0)) }
        return Array(0..<(maxPages - 1)) + [total - 1]
    }

    /// `head` and `tail` page texts joined within `limit` characters. The tail (last page) is kept whole when it
    /// fits; the head is cut first.
    public static func joinWithinLimit(head: [String], tail: String?, limit: Int = maxText) -> String {
        let headText = head.joined(separator: "\n\n")
        guard let tail, !tail.isEmpty else { return String(headText.prefix(limit)) }
        let keepTail = String(tail.prefix(limit))
        let room = max(0, limit - keepTail.count - 2)
        let cut = String(headText.prefix(room))
        return cut.isEmpty ? keepTail : cut + "\n\n" + keepTail
    }

    public static let allowedExtensions: Set<String> = [
        "pdf", "jpg", "jpeg", "png", "heic", "heif", "webp", "xlsx", "xls", "csv", "txt", "text",
    ]

    /// Extension to store, or nil when the header is not an allowed type.
    ///
    /// A known extension must match the header. An empty extension is filled in from the header.
    /// A different extension is refused even when the header looks valid.
    public static func storedExtension(pathExtension: String, header: Data) -> String? {
        let ext = pathExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if accepts(extension: ext, header: header) { return ext == "jpeg" ? "jpg" : ext }
        guard ext.isEmpty else { return nil }
        if header.starts(with: Data("%PDF".utf8)) { return "pdf" }
        if header.starts(with: Data([0xFF, 0xD8, 0xFF])) { return "jpg" }
        if header.starts(with: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) { return "png" }
        if isHEIC(header) { return "heic" }
        if isWebP(header) { return "webp" }
        if isZip(header) { return "xlsx" }
        if isOLE(header) { return "xls" }
        return nil
    }

    public static func accepts(extension raw: String, header: Data) -> Bool {
        let ext = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard allowedExtensions.contains(ext) else { return false }
        switch ext {
        case "pdf":
            return header.starts(with: Data("%PDF".utf8))
        case "jpg", "jpeg":
            return header.starts(with: Data([0xFF, 0xD8, 0xFF]))
        case "png":
            return header.starts(with: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        case "heic", "heif":
            return isHEIC(header)
        case "webp":
            return isWebP(header)
        case "xlsx":
            return isZip(header)
        case "xls":
            return isOLE(header)
        case "csv", "txt", "text":
            return !isForeignDocument(header)
        default:
            return false
        }
    }

    private static func isZip(_ header: Data) -> Bool {
        header.starts(with: Data([0x50, 0x4B, 0x03, 0x04]))
    }

    private static func isOLE(_ header: Data) -> Bool {
        header.starts(with: Data([0xD0, 0xCF, 0x11, 0xE0]))
    }

    /// A CSV must not be a PDF, image, workbook, or other container with a wrong name.
    private static func isForeignDocument(_ header: Data) -> Bool {
        header.starts(with: Data("%PDF".utf8))
            || header.starts(with: Data([0xFF, 0xD8, 0xFF]))
            || header.starts(with: Data([0x89, 0x50, 0x4E, 0x47]))
            || isZip(header)
            || isOLE(header)
            || isHEIC(header)
    }

    /// ISO BMFF `ftyp` box. HEIC, HEIF, and the still-image brands iPhones write.
    private static func isHEIC(_ header: Data) -> Bool {
        guard header.count >= 12 else { return false }
        let brand = header.subdata(in: 4..<8)
        guard brand == Data("ftyp".utf8) else { return false }
        let major = String(data: header.subdata(in: 8..<12), encoding: .ascii)?.lowercased() ?? ""
        return ["heic", "heix", "heif", "mif1", "msf1"].contains(major)
    }

    private static func isWebP(_ header: Data) -> Bool {
        guard header.count >= 12 else { return false }
        return header.starts(with: Data("RIFF".utf8))
            && header.subdata(in: 8..<12) == Data("WEBP".utf8)
    }
}
