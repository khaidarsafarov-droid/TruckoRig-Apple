import Foundation

/// Pixel size for a page or photo: the same numbers on iOS and Android (`OcrImageRules`).
public struct PixelSize: Equatable, Sendable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

public enum OCRImageRules {
    /// Image-only PDF pages are rendered for OCR at 200 DPI, longest edge capped at 2048 px.
    public static let ocrDPI = 200.0
    public static let ocrMaxEdge = 2048
    /// Scan pages stored in a PDF: JPEG quality 0.75, longest edge 1600 px (20 pages stay under 5 MB).
    public static let storedMaxEdge = 1600
    public static let storedJPEGQuality = 0.75

    private static let pointsPerInch = 72.0

    /// Scale from PDF points to OCR pixels.
    public static func ocrScale(widthPt: Double, heightPt: Double) -> Double {
        let longest = max(max(widthPt, heightPt), 1)
        return min(ocrDPI / pointsPerInch, Double(ocrMaxEdge) / longest)
    }

    public static func ocrPixels(widthPt: Double, heightPt: Double) -> PixelSize {
        let scale = ocrScale(widthPt: widthPt, heightPt: heightPt)
        return PixelSize(
            width: min(max(Int((widthPt * scale).rounded()), 1), ocrMaxEdge),
            height: min(max(Int((heightPt * scale).rounded()), 1), ocrMaxEdge)
        )
    }

    /// Size a scan page is stored at; never upscales.
    public static func storedPixels(width: Int, height: Int) -> PixelSize {
        let longest = max(width, height)
        guard longest > storedMaxEdge else { return PixelSize(width: width, height: height) }
        let scale = Double(storedMaxEdge) / Double(longest)
        return PixelSize(
            width: max(Int((Double(width) * scale).rounded()), 1),
            height: max(Int((Double(height) * scale).rounded()), 1)
        )
    }
}

/// HTML file → plain text, same steps as Android `DocumentBytesDecoder.stripHtml`.
public enum HTMLText {
    public static func plain(_ raw: String) -> String {
        let steps: [(String, String)] = [
            ("(?is)<script[^>]*>.*?</script>", " "),
            ("(?is)<style[^>]*>.*?</style>", " "),
            ("(?i)<br\\s*/?>", "\n"),
            ("(?i)</p>", "\n"),
            ("(?i)</tr>", "\n"),
            ("(?i)</div>", "\n"),
            ("<[^>]+>", " "),
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("\\s+\n", "\n"),
            ("[ \\t]{2,}", " "),
        ]
        var text = raw
        for (pattern, template) in steps {
            text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func isHTML(fileExtension: String, sample: String) -> Bool {
        if ["html", "htm"].contains(fileExtension.lowercased()) { return true }
        let head = sample.prefix(400).lowercased()
        return head.contains("<html") || head.contains("<!doctype html")
    }
}
