import XCTest
@testable import TruckoRigDomain

/// Gemini review of the Michigan-highway and Canadian postal fixes.
final class MilesAddressReviewTests: XCTestCase {
    func testMichiganHighwayInAnyCaseOrDash() {
        // The highway comes first so the skip is what is being tested.
        XCTAssertNil(IdMilesSignals.miles("Route mi-59 through Dearborn"))
        XCTAssertNil(IdMilesSignals.miles("Route MI - 59 through Dearborn"))
        XCTAssertNil(IdMilesSignals.miles("Route MI–59 through Dearborn"))
        XCTAssertEqual(IdMilesSignals.miles("Route MI-59\nMiles: 800")?.value ?? 0, 800, accuracy: 0.001)
        XCTAssertEqual(IdMilesSignals.miles("Miles – 640")?.value ?? 0, 640, accuracy: 0.001)
    }

    func testCanadianPostalFormats() {
        for line in ["Toronto, ON M5H 2N2, Canada", "Toronto, ON M5H 2N2, CA", "Toronto, ON, M5H 2N2",
                     "Toronto, ON M5H  2N2", "Toronto, ON M5H-2N2", "Toronto, on m5h2n2"] {
            let parts = AddressParser.parseLine(line)
            XCTAssertEqual(parts.city, "Toronto", line)
            XCTAssertEqual(parts.state, "ON", line)
            XCTAssertEqual(parts.zip, "M5H 2N2", line)
        }
    }

    func testNonProvinceCodeIsNotAPostalAddress() {
        XCTAssertNotEqual(AddressParser.parseLine("Suite 200, RM A1B 2C3").state, "RM")
    }
}
