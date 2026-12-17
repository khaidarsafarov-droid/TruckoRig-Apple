import XCTest
@testable import TruckoRig

/// GB-138 2.4 / 2.5: the street line never repeats the city line; directions and copy use the full address.
@MainActor
final class StopAddressTests: XCTestCase {
    func testStreetDropsTheCitySuffix() {
        XCTAssertEqual(
            StopAddress.street(
                fullAddress: "100 Logistics Dr, Garner, NC 27529", city: "Garner", cityState: "Garner, NC"
            ),
            "100 Logistics Dr"
        )
        XCTAssertNil(StopAddress.street(fullAddress: "Garner, NC 27529", city: "Garner", cityState: "Garner, NC"))
        XCTAssertNil(StopAddress.street(fullAddress: "Garner, NC", city: "Garner", cityState: "Garner, NC"))
        XCTAssertNil(StopAddress.street(fullAddress: "", city: "Garner", cityState: "Garner, NC"))
    }

    func testCopyTextAndMapsURL() throws {
        let stop = Stop(type: .pickup, fullAddress: "100 Logistics Dr, Garner, NC 27529", city: "Garner", state: "NC")
        stop.puNumber = "1A2B"
        stop.facility = "SWF2"
        XCTAssertEqual(StopAddress.copyText(for: stop), "PU# 1A2B\nSWF2\n100 Logistics Dr, Garner, NC 27529")
        let url = try XCTUnwrap(StopAddress.mapsURL(for: stop))
        XCTAssertEqual(url.host, "maps.apple.com")
        XCTAssertTrue(url.absoluteString.contains("Logistics"))
    }
}
