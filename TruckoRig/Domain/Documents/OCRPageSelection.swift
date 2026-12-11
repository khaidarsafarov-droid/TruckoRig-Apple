import Foundation

/// Which pages of an image-only PDF get OCR: the first eight plus the last one (a settlement total or a
/// rate con's signature page is often at the end). Same rule as Android `LoadDocumentTextExtractor.pdfPageIndices`.
public enum OCRPageSelection {
    public static let leadingPages = 8

    public static func indices(pageCount: Int, leading: Int = leadingPages) -> [Int] {
        guard pageCount > 0 else { return [] }
        var pages = Array(0..<min(pageCount, leading))
        if pageCount > leading { pages.append(pageCount - 1) }
        return pages
    }
}
