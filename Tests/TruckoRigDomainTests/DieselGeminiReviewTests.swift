import XCTest
@testable import TruckoRigDomain

/// Cases from the Gemini review of the diesel receipt fixes (#140).
final class DieselGeminiReviewTests: XCTestCase {
    func testDefPriceAboveDieselDoesNotBecomeTheDieselPrice() {
        let text = """
        PILOT TRAVEL CENTER
        DEF 8.500 GAL @ $3.499/GAL      $29.74
        ULSD #2 120.543 GAL @ $3.899/GAL $469.99
        TOTAL AMOUNT                    $499.73
        """
        let fields = DieselReceiptExtractor.extract(text)
        XCTAssertEqual(fields.gallons ?? 0, 120.543, accuracy: 0.001)
        XCTAssertEqual(fields.pricePerGallon ?? 0, 3.899, accuracy: 0.001)
    }

    func testDieselGallonsOnTheLineUnderTheProduct() {
        let text = """
        LOVE'S TRAVEL STOP
        DEF
        8.500 GAL @ $3.499/GAL
        DIESEL #2
        120.543 GAL @ $3.899/GAL
        TOTAL AMOUNT $499.73
        """
        let fields = DieselReceiptExtractor.extract(text)
        XCTAssertEqual(fields.gallons ?? 0, 120.543, accuracy: 0.001)
        XCTAssertEqual(fields.pricePerGallon ?? 0, 3.899, accuracy: 0.001)
    }

    func testBlueDefLineIsNotDiesel() {
        let text = "BLUEDEF 5.000 GAL @ $3.00/GAL\nDIESEL #2 100.000 GAL @ $4.00/GAL\nTOTAL AMOUNT $415.00"
        let fields = DieselReceiptExtractor.extract(text)
        XCTAssertEqual(fields.gallons ?? 0, 100, accuracy: 0.001)
        XCTAssertEqual(fields.pricePerGallon ?? 0, 4.0, accuracy: 0.001)
    }

    func testFleetDiscountTotalPassesTheCrossCheck() {
        let parsed = DieselTextParser.parse(
            "Diesel\nGallons 100\nPrice $4.20 / gal\nDiscount price $3.80\nTotal Amount $380.00",
            defaultYear: 2026
        )
        XCTAssertEqual(parsed?.decision, .autoAccept)
        XCTAssertEqual(parsed?.pricePerGallon ?? 0, 4.20, accuracy: 0.001)
    }

    func testDefOnlyReceiptsAreDef() {
        XCTAssertEqual(ReceiptKindClassifier.classify("PILOT\nDIESEL EXH FLUID 2.5 GAL\nTOTAL $9.99"), .def)
        XCTAssertEqual(ReceiptKindClassifier.classify("LOVES\nBULK DIESEL DEF 10 GAL\nTOTAL $35.00"), .def)
        XCTAssertEqual(ReceiptKindClassifier.classify("TA\nDEF FOR DIESEL 2.5 GAL\nTOTAL $9.99"), .def)
        XCTAssertEqual(
            ReceiptKindClassifier.classify("PILOT\nDIESEL \u{0415}XHAUST FLUID 2.5 GAL\nTOTAL $9.99"),
            .def
        )
    }

    func testCyrillicLookalikeInDieselStillClassifiesAsDiesel() {
        let text = "PILOT\nDIES\u{0415}L #2 120.543 GAL\nDEF 2.5 GAL\nTOTAL $480.00"
        XCTAssertEqual(ReceiptKindClassifier.classify(text), .diesel)
    }

    func testNegativeTotalUnderTheLabelIsIgnored() {
        let text = "DIESEL #2\nGALLONS\n100.000\nTOTAL\n-$45.00\nAMOUNT DUE\n$400.00"
        let fields = DieselReceiptExtractor.extract(text)
        XCTAssertNotEqual(fields.totalAmount, 45)
    }

    func testRealSmallFillIsNotRewritten() {
        // A 6-gallon reefer fill plus a snack is not the "#2" grade read as gallons.
        let fields = DieselReceiptExtractor.extract("DIESEL #2\n6.000 GAL\nPrice/Gal $4.00\nTotal Amount $28.00")
        XCTAssertEqual(fields.gallons ?? 0, 6, accuracy: 0.001)
    }

    func testGradeReadAsGallonsIsStillRepaired() {
        let fields = DieselReceiptExtractor.extract("DIESEL #2\n2 GAL\nPrice/Gal $4.00\nTotal Amount $400.00")
        XCTAssertEqual(fields.gallons ?? 0, 100, accuracy: 0.001)
    }

    func testCommaDecimalsInTheLabeledFallback() {
        let text = "Diesel\n120,543 gal\nPrice 3,899/gal\nTotal Amount $470.00"
        let parsed = DieselTextParser.parse(text, defaultYear: 2026)
        XCTAssertEqual(parsed?.gallons ?? 0, 120.543, accuracy: 0.001)
        XCTAssertEqual(parsed?.pricePerGallon ?? 0, 3.899, accuracy: 0.001)
    }
}
