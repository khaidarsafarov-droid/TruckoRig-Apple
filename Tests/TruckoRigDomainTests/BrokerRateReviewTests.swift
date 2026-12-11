import XCTest
@testable import TruckoRigDomain

/// Cases from the Gemini review of the broker total-line fix (#152).
final class BrokerRateReviewTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_753_401_600)

    private func rate(_ totalLines: String, line: UInt = #line) -> Double? {
        let text = """
        TQL
        Load Information
        PO# 8844221
        \(totalLines)
        Pick Ups
        Address: 100 Main St Dallas, TX 75001
        Deliveries
        Address: 200 Oak Ave Denver, CO 80202
        """
        return BrokerRateTemplateEngine.parseOne(text, reference: reference)?.totalRate
    }

    func testDollarAmountBeforeATrailingWeight() {
        XCTAssertEqual(rate("Total: $1,850.5 / 42000 lbs") ?? 0, 1850.5, accuracy: 0.001)
    }

    func testWeightLineAfterTheRateDoesNotReplaceIt() {
        XCTAssertEqual(rate("Total: $1,850.50\nTotal Weight: 42000 lbs") ?? 0, 1850.5, accuracy: 0.001)
    }

    func testWeightsWithoutASpaceOrInKilogramsAreNotTheRate() {
        XCTAssertNil(rate("Total: 42000lbs"))
        XCTAssertNil(rate("Total: 19,500 kg"))
        XCTAssertNil(rate("Total Wt: 42,000"))
    }

    func testOverweightNoteIsNotAWeight() {
        XCTAssertEqual(rate("Total (Overweight): 2,400.00") ?? 0, 2400, accuracy: 0.001)
    }

    func testNegativeDeductionDoesNotReplaceTheRate() {
        XCTAssertEqual(rate("Total: $1,850.00 Deduction: -$150.00") ?? 0, 1850, accuracy: 0.001)
        XCTAssertEqual(rate("Total: $1,850.00\nTotal: ($150.00)") ?? 0, 1850, accuracy: 0.001)
    }

    func testThreeDecimalNumberIsNotSplit() {
        XCTAssertNil(rate("Total: 2.459"))
    }

    func testNoBreakSpaceAfterTheDollarSign() {
        XCTAssertEqual(rate("Total Weight: 42000 lbs, $\u{00A0}1,850.5") ?? 0, 1850.5, accuracy: 0.001)
    }

    func testCountLinesAfterTheRateDoNotReplaceIt() {
        XCTAssertEqual(rate("Total: $1,850.00\nTotal Miles: 840\nTotal Pallets: 22") ?? 0, 1850, accuracy: 0.001)
    }

    func testDatesAndZipAfterAnUnmarkedTotal() {
        XCTAssertEqual(rate("Total: 1,850.50 (12/31/2026)") ?? 0, 1850.5, accuracy: 0.001)
        XCTAssertEqual(rate("Total: 1,850.50 (2026.12.31)") ?? 0, 1850.5, accuracy: 0.001)
        XCTAssertEqual(rate("Total: 1,850.50 Dallas TX 75001") ?? 0, 1850.5, accuracy: 0.001)
    }

    func testPerMileNoteAfterTheTotal() {
        XCTAssertEqual(rate("Total: $1,850.50 ($2.15/mi)") ?? 0, 1850.5, accuracy: 0.001)
    }

    func testCarriageReturnLineEndings() {
        XCTAssertEqual(rate("Total: $1,850.50\r\nTotal Weight: 42000 lbs") ?? 0, 1850.5, accuracy: 0.001)
    }
}
