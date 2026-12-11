import XCTest
@testable import TruckoRigDomain

final class DieselReceiptReviewTests: XCTestCase {
    func testPumpNumberIsNotGallons() {
        let text = "PUMP 07\nGALLONS\n120.543\nPRICE/GAL\n3.899\nTOTAL\n469.99"
        let fields = DieselReceiptExtractor.extract(text)
        XCTAssertEqual(fields.gallons ?? 0, 120.543, accuracy: 0.001)
        XCTAssertEqual(fields.pricePerGallon ?? 0, 3.899, accuracy: 0.001)
    }

    func testStoreNumberDoesNotRewriteGallons() {
        let text = "STORE #420\nDiesel\n6.0 gal\nPrice/Gal $4.00\nTotal Amount $28.00"
        let parsed = DieselTextParser.parse(text, defaultYear: 2026)
        XCTAssertEqual(parsed?.gallons ?? 0, 6, accuracy: 0.001)
        XCTAssertEqual(parsed?.decision, .needsReview)
    }

    func testDieselWinsWhenDefIsAlsoOnTheReceipt() {
        let text = """
        PILOT TRAVEL CENTER
        DIESEL #2
        DEF (DIESEL EXHAUST FLUID) 8.500 GAL @ $3.499   $29.74
        ULSD #2                    120.543 GAL @ $3.899  $469.99
        TOTAL AMOUNT                                     $499.73
        """
        XCTAssertEqual(ReceiptKindClassifier.classify(text), .diesel)
        let fields = DieselReceiptExtractor.extract(text)
        XCTAssertEqual(fields.gallons ?? 0, 120.543, accuracy: 0.001)
    }

    func testCyrillicLookalikesStillRead() {
        // Vision substitutes Cyrillic АВЕКМНОРСТХ inside Latin words.
        let text = "\u{0420}IL\u{041E}T\nDIES\u{0415}L #2\nG\u{0410}LL\u{041E}NS 120.543\n" +
            "\u{0420}RI\u{0421}\u{0415}/G\u{0410}L $3.899\n\u{0422}\u{041E}\u{0422}\u{0410}L $469.99"
        let parsed = DieselTextParser.parse(text, defaultYear: 2026)
        XCTAssertEqual(parsed?.gallons ?? 0, 120.543, accuracy: 0.001)
        XCTAssertEqual(parsed?.totalAmount ?? 0, 469.99, accuracy: 0.001)
    }

    func testDiscountDoesNotEraseTheListPrice() {
        let fields = DieselReceiptExtractor.extract(
            "Diesel\nGallons 100\nPrice $4.20 / gal\nDiscount price $3.80\nTotal Amount $380.00"
        )
        XCTAssertEqual(fields.pricePerGallon ?? 0, 4.20, accuracy: 0.001)
        XCTAssertEqual(fields.discountPricePerGallon ?? 0, 3.80, accuracy: 0.001)
        XCTAssertTrue(fields.totalMatchesDiscount)
        let saved = DieselPurchaseMath.savings(
            gallons: fields.gallons,
            pricePerGallon: fields.pricePerGallon,
            discountPricePerGallon: fields.discountPricePerGallon
        )
        XCTAssertEqual(saved ?? 0, 40, accuracy: 0.001)
    }
}
