import XCTest
@testable import TruckoRigDomain

/// Gemini review of the table row sums: only one trip's lines add up; footers and later trips stay out.
final class TableRowSumReviewTests: XCTestCase {
    private func rate(_ table: String) throws -> Double? {
        try XCTUnwrap(StructuredLoadParser.extract(table)).rate
    }

    func testTotalFooterIsNotAdded() throws {
        XCTAssertEqual(try rate("Trip ID\tPU City\tGross Pay\nT-1\tGary\t1000\n\tTotal\t1000\n"), 1000)
        XCTAssertEqual(try rate("Trip ID\tPU City\tGross Pay\nT-1\tGary\t1000\nИтого\t\t1000\n"), 1000)
    }

    func testBlankIdLinesBelongToTheTripAbove() throws {
        let table = "Trip ID\tPU City\tGross Pay\nT-1\tGary\t1000\n\tFuel\t335\nT-2\tDallas\t2000\n\tFuel\t400\n"
        XCTAssertEqual(try rate(table), 1335)
    }

    func testDifferentTripIdsUnderGrossPayKeepTheFirst() throws {
        XCTAssertEqual(try rate("Trip ID\tPU City\tGross Pay\nT-1\tGary\t1000\nT-2\tDallas\t2000\n"), 1000)
    }

    func testRelayStyleTwoLinesPerTrip() throws {
        let table = "Trip ID\tPU City\tGross Pay\nT-1\tGary\t1000\nt-1 \tGary\t335\n"
            + "T-2\tDallas\t2000\nT-2\tDallas\t400\n"
        XCTAssertEqual(try rate(table), 1335)
    }

    func testNoIdColumnTakesTheFirstRow() throws {
        XCTAssertEqual(try rate("PU City\tDel City\tMiles\tRate\nGary\tDallas\t900\t1000\nAtlanta\tMiami\t660\t2000\n"),
                       1000)
    }

    func testBlankTripIdFallsBackToLoadNumber() throws {
        let out = try XCTUnwrap(StructuredLoadParser.extract(
            "Trip ID\tLoad #\tPU City\tRate\n\t111\tGary\t1000\n\t222\tDallas\t2000\n"))
        XCTAssertEqual(out.loadId, "111")
        XCTAssertEqual(out.rate, 1000)
    }

    func testPlaceholderIdsAreNotOneTrip() throws {
        XCTAssertEqual(try rate("Load #\tPU City\tRate\nN/A\tGary\t1000\nN/A\tDallas\t2000\n"), 1000)
    }

    func testWindowsLineEndsKeepTheTrip() throws {
        XCTAssertEqual(try rate("PU City\tGross Pay\tTrip ID\r\nGary\t1000\tT-1\r\nGary\t335\tT-1\r\n"), 1335)
    }

    func testDeductionOnTheSameTripIsSubtracted() throws {
        let table = "Trip ID\tPU City\tGross Pay\nT-1\tGary\t1000\nT-1\tLumper\t-150.00\nT-1\tTolls\t($50.00)\n"
        XCTAssertEqual(try rate(table), 800)
    }
}
