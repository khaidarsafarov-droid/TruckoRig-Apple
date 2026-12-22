import Foundation

/// Identifiable payload passed to `PDFSharePreviewSheet`.
struct PDFPreviewItem: Identifiable, Equatable, Sendable {
    let id = UUID()
    let url: URL
    let title: String
}

/// Manages temporary PDF export files under `temporaryDirectory/exports/pdf_preview/`
/// with automatic stale-file cleanup and safe filenames.
enum PDFShareFiles {

    private static let maxAgeSeconds: TimeInterval = 30 * 60
    private static let maxRetainedFiles = 10

    static func directory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("exports", isDirectory: true)
            .appendingPathComponent("pdf_preview", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Writes `data` to a clean, space-free PDF filename and prunes old temporary previews.
    static func write(data: Data, fileName: String) throws -> URL {
        let dir = try directory()
        cleanupStale(in: dir)
        let cleanName = normalizedFileName(fileName)
        let url = dir.appendingPathComponent(cleanName)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func safeSlug(_ text: String) -> String {
        let allowed = CharacterSet.alphanumerics
        let mapped = text.unicodeScalars.map { allowed.contains($0) ? String($0) : "_" }.joined()
        let collapsed = mapped.split(separator: "_").joined(separator: "_")
        return collapsed.isEmpty ? "report" : collapsed
    }

    static func normalizedFileName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.hasSuffix(".pdf") ? String(trimmed.dropLast(4)) : trimmed
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = base.unicodeScalars.map { allowed.contains($0) ? String($0) : "_" }.joined()
        let collapsed = cleaned.split(separator: "_").joined(separator: "_")
        let finalBase = collapsed.isEmpty ? "TruckoRig_Report" : collapsed
        return finalBase + ".pdf"
    }

    private static func cleanupStale(in directory: URL) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        let now = Date()
        var kept: [(URL, Date)] = []
        for url in urls {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            let modified = values?.contentModificationDate ?? .distantPast
            if now.timeIntervalSince(modified) > maxAgeSeconds {
                try? fm.removeItem(at: url)
            } else {
                kept.append((url, modified))
            }
        }
        if kept.count > maxRetainedFiles {
            let sorted = kept.sorted { $0.1 > $1.1 }
            for (url, _) in sorted.dropFirst(maxRetainedFiles) {
                try? fm.removeItem(at: url)
            }
        }
    }
}
