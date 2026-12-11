import Foundation

/// Bare media file names shared with Android `MediaNames`: `img_`, `rcpt_`, `scan_`, `doc_` +
/// `yyyyMMdd_HHmmss_<6hex>.<ext>`. No folders and no spaces, so backups can move files between devices.
public enum MediaNames {
    public static func bare(
        prefix: String,
        extension ext: String,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String {
        let stamp = MediaClock.format(now, pattern: "yyyyMMdd_HHmmss", timeZone: timeZone)
        let hex = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(6))
        let cleaned = ext.lowercased().filter { $0.isLetter || $0.isNumber }
        return "\(prefix)_\(stamp)_\(hex).\(cleaned.isEmpty ? "bin" : cleaned)"
    }

    public static func isBare(_ name: String) -> Bool {
        let pattern = "^(img|rcpt|scan|doc)_\\d{8}_\\d{6}_[0-9a-f]{6}\\.[a-z0-9]+$"
        return name.range(of: pattern, options: .regularExpression) != nil
    }

    /// `scan_` for PDFs, `rcpt_` for photos, `doc_` for anything else; same rule as Android `LoadSourceDocument`.
    public static func prefix(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "pdf": return "scan"
        case "jpg", "jpeg", "png", "heic", "heif", "webp": return "rcpt"
        default: return "doc"
        }
    }
}
