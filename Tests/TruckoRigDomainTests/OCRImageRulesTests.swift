import XCTest
@testable import TruckoRigDomain

/// Same cases as Android `OcrImageRulesTest`.
final class OCRImageRulesTests: XCTestCase {
    func testSmallPageRendersAt200Dpi() {
        XCTAssertEqual(OCRImageRules.ocrPixels(widthPt: 300, heightPt: 400), PixelSize(width: 833, height: 1111))
    }

    func testLetterPageIsCappedAt2048() {
        XCTAssertEqual(OCRImageRules.ocrPixels(widthPt: 612, heightPt: 792), PixelSize(width: 1583, height: 2048))
    }

    func testHugePageIsCappedAt2048() {
        XCTAssertEqual(OCRImageRules.ocrPixels(widthPt: 1224, heightPt: 2448), PixelSize(width: 1024, height: 2048))
    }

    func testLandscapeA4() {
        XCTAssertEqual(OCRImageRules.ocrPixels(widthPt: 842, heightPt: 595), PixelSize(width: 2048, height: 1447))
    }

    func testStoredPhotoShrinksTo1600() {
        XCTAssertEqual(OCRImageRules.storedPixels(width: 3000, height: 4000), PixelSize(width: 1200, height: 1600))
    }

    func testSmallPhotoIsNotUpscaled() {
        XCTAssertEqual(OCRImageRules.storedPixels(width: 800, height: 600), PixelSize(width: 800, height: 600))
    }

    func testHTMLBecomesLines() {
        let html = "<html><style>p{}</style><p>Rate: $1,500</p><div>PU&nbsp;12/09/2026</div><br/>A &amp; B</html>"
        XCTAssertEqual(HTMLText.plain(html), "Rate: $1,500\n PU 12/09/2026\nA & B")
    }

    func testHTMLDetectedByExtensionOrDoctype() {
        XCTAssertTrue(HTMLText.isHTML(fileExtension: "HTM", sample: ""))
        XCTAssertTrue(HTMLText.isHTML(fileExtension: "txt", sample: "<!DOCTYPE html><body>"))
        XCTAssertFalse(HTMLText.isHTML(fileExtension: "txt", sample: "Rate 1500"))
    }
}
