import XCTest
@testable import TruckoRigDomain

final class MoneyOverflowTests: XCTestCase {

    func testFromDollarsKeepsOrdinaryAmounts() {
        XCTAssertEqual(MoneyCents.fromDollars(2111.72).cents, 211_172)
        XCTAssertEqual(MoneyCents.fromDollars(-1.5).cents, -150)
        XCTAssertEqual(MoneyCents.fromDollars(0).cents, 0)
        XCTAssertEqual(MoneyCents.fromDollars(1_000_000).cents, 100_000_000)
    }

    func testFromDollarsRejectsValuesThatWouldTrapInt64() {
        XCTAssertEqual(MoneyCents.fromDollars(1e12).cents, 0)
        XCTAssertEqual(MoneyCents.fromDollars(-1e12).cents, 0)
        XCTAssertEqual(MoneyCents.fromDollars(1e20).cents, 0)
        XCTAssertEqual(MoneyCents.fromDollars(.infinity).cents, 0)
        XCTAssertEqual(MoneyCents.fromDollars(.nan).cents, 0)
    }

    func testHalfAwayFromZeroRejectsHugeMagnitudes() {
        XCTAssertEqual(halfAwayFromZero(10.5), 11)
        XCTAssertEqual(halfAwayFromZero(-10.5), -11)
        XCTAssertEqual(halfAwayFromZero(1e14), 0)
        XCTAssertEqual(halfAwayFromZero(-1e14), 0)
        XCTAssertEqual(halfAwayFromZero(1e20), 0)
        XCTAssertEqual(MapMoney.fromDollars(1e13).cents, 0)
        XCTAssertEqual(MapMoney.fromDollars(25).cents, 2_500)
    }
}
