import XCTest
@testable import TruckoRigDomain

final class IdMilesSignalsTests: XCTestCase {
    func testMichiganHighwayIsNotMiles() {
        XCTAssertNil(IdMilesSignals.miles("Route MI-59 through Dearborn"))
        XCTAssertEqual(IdMilesSignals.miles("Miles: 800\nRoute MI-59")?.value ?? 0, 800, accuracy: 0.001)
    }

    func testLoadedMilesStayPreferred() {
        XCTAssertEqual(IdMilesSignals.miles("Loaded miles: 681\nMiles: 900")?.value ?? 0, 681, accuracy: 0.001)
        XCTAssertEqual(IdMilesSignals.miles("Loaded miles: 681")?.loaded, true)
    }
}
