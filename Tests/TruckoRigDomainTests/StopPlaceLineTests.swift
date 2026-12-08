import XCTest
@testable import TruckoRigDomain

final class StopPlaceLineTests: XCTestCase {
    func testPlaceLineDropsARepeatedStateAndPrefersTheZipLine() {
        XCTAssertEqual(
            StopDraft.placeLine(city: "Dallas, TX", state: "TX", fullAddress: ""),
            "Dallas, TX"
        )
        XCTAssertEqual(
            StopDraft.placeLine(city: "Dallas", state: "TX", fullAddress: "Dallas, TX 75201"),
            "Dallas, TX 75201"
        )
        XCTAssertEqual(
            StopDraft.placeLine(city: "", state: "", fullAddress: "Yard, WA"),
            "Yard, WA"
        )
    }

    func testTimeZoneShortLabels() {
        XCTAssertEqual(USTimeZoneLabel.shortLabel("EDT"), "ET")
        XCTAssertEqual(USTimeZoneLabel.shortLabel("America/Chicago"), "CT")
        XCTAssertEqual(USTimeZoneLabel.shortLabel("America/Denver"), "MT")
        XCTAssertEqual(USTimeZoneLabel.shortLabel("PST"), "PT")
        XCTAssertNil(USTimeZoneLabel.shortLabel("UTC"))
        XCTAssertNil(USTimeZoneLabel.shortLabel("  "))
    }
}
