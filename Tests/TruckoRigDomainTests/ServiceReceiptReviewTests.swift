import XCTest
@testable import TruckoRigDomain

final class ServiceReceiptReviewTests: XCTestCase {
    func testGrandTotalBeatsAmountPaidAndIgnoresTotalMiles() {
        let text = """
        Love's
        Oil change 45.00
        Total Miles 800
        Amount Paid $10.00
        Grand Total $48.60
        Date: 03/15/2026
        """
        let parsed = ServiceReceiptParser.parse(text, defaultDate: "2026-01-01")
        XCTAssertEqual(parsed.amount ?? 0, 48.60, accuracy: 0.001)
        XCTAssertEqual(parsed.date, "2026-03-15")
    }

    func testAmountPaidIsUsedWhenItIsTheOnlyTotal() {
        let text = """
        Shop
        Oil change 40.00
        Amount Paid $40.00
        """
        let parsed = ServiceReceiptParser.parse(text, defaultDate: "2026-01-01")
        XCTAssertEqual(parsed.amount ?? 0, 40, accuracy: 0.001)
    }

    func testImpossibleServiceDateIsNotStored() {
        XCTAssertEqual(ReceiptDates.normalize("02/31/2026"), "")
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        let dated = ReceiptDates.normalize("Nov 27, 10:45 AM")
        XCTAssertEqual(dated, String(format: "%04d-11-27", year))
        XCTAssertFalse(dated?.hasPrefix("2010") == true)
    }
}
