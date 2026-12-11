import Foundation
import XCTest
@testable import TruckoRigDomain

/// iOS-side Rate map checks outside the shared vectors: screen entry (auto-widen), camera, prefs, painter.
final class RateMapLogicTests: XCTestCase {
    private func day(_ iso: String) throws -> FinanceDate { try XCTUnwrap(FinanceDate(iso: iso)) }

    func testAutoWidenOnOpenAndStaysWhenChosen() throws {
        let loads = [RateMapLoad(id: "a", businessDate: try day("2026-10-15"), pickupState: "KY",
                                 deliveryState: "TN", rateCents: 200_000, loadedMiles: 700)]
        let widened = RateMapEngine.compute(
            loads: loads, direction: .outbound, period: .month, basis: .allMiles,
            today: try day("2026-12-11"), weekStart: .monday
        )
        XCTAssertEqual(widened.period, .quarter)
        XCTAssertEqual(widened.widenedFrom, .month)
        XCTAssertEqual(widened.mappedTrips, 1)
        let fixed = RateMapEngine.compute(
            loads: loads, direction: .outbound, period: .month, basis: .allMiles,
            today: try day("2026-12-11"), weekStart: .monday, autoWiden: false
        )
        XCTAssertEqual(fixed.period, .month)
        XCTAssertNil(fixed.widenedFrom)
        XCTAssertEqual(fixed.mappedTrips, 0)
        XCTAssertFalse(fixed.hasNoLoads)
        let empty = RateMapEngine.compute(
            loads: [], direction: .outbound, period: .month, basis: .allMiles,
            today: try day("2026-12-11"), weekStart: .monday
        )
        XCTAssertTrue(empty.hasNoLoads)
        XCTAssertEqual(empty.period, .month)
    }

    func testCameraBoundsAreContiguousUS() {
        XCTAssertEqual(RateMapEngine.conusSouthWest.latitude, 24.4)
        XCTAssertEqual(RateMapEngine.conusSouthWest.longitude, -125.0)
        XCTAssertEqual(RateMapEngine.conusNorthEast.latitude, 49.5)
        XCTAssertEqual(RateMapEngine.conusNorthEast.longitude, -66.5)
        XCTAssertEqual(RateMapEngine.cameraPaddingPoints, 12)
    }

    func testPrefsDefaultsAndUnknownValues() {
        let defaults = RateMapPrefs()
        XCTAssertEqual(defaults.direction, .outbound)
        XCTAssertEqual(defaults.period, .month)
        XCTAssertEqual(defaults.milesBasis, .allMiles)
        XCTAssertNil(defaults.selectedState)
        let odd = RateMapPrefs(
            direction: RateMapDirection(key: "INBOUND"), period: RateMapPeriod(key: "rolling30"),
            milesBasis: RateMapMilesBasis(key: "loaded_only"), selectedState: " il "
        )
        XCTAssertEqual(odd.direction, .inbound)
        XCTAssertEqual(odd.period, .month)
        XCTAssertEqual(odd.milesBasis, .loadedOnly)
        XCTAssertEqual(odd.selectedState, "IL")
        XCTAssertNil(RateMapPrefs(selectedState: "Ohio").selectedState)
    }

    func testRecentTripsNewestFirstInWindow() throws {
        let today = try XCTUnwrap(FinanceDate(iso: "2026-12-11"))
        let loads = [
            RateMapLoad(id: "a", businessDate: try XCTUnwrap(FinanceDate(iso: "2026-12-02")),
                        pickupState: "IL", deliveryState: "OH", rateCents: 300_000, loadedMiles: 1000,
                        deadheadMiles: 100),
            RateMapLoad(id: "b", businessDate: try XCTUnwrap(FinanceDate(iso: "2026-12-09")),
                        pickupState: "IL", deliveryState: "GA", rateCents: 200_000, loadedMiles: 800),
            RateMapLoad(id: "c", businessDate: try XCTUnwrap(FinanceDate(iso: "2026-11-20")),
                        pickupState: "IL", deliveryState: "TX", rateCents: 200_000, loadedMiles: 800),
        ]
        let result = RateMapEngine.compute(
            loads: loads, direction: .outbound, period: .month, basis: .allMiles,
            today: today, weekStart: .monday
        )
        let trips = RateMapEngine.recentTrips(loads: loads, result: result, direction: .outbound, code: "IL")
        XCTAssertEqual(trips.map(\.id), ["b", "a"])
        XCTAssertEqual(trips.last?.rpmAllCents, 273)
        XCTAssertEqual(trips.last?.rpmLoadedCents, 300)
        XCTAssertEqual(trips.first?.toState, "GA")
    }

    func testPainterUsesGradesAndGoldSelection() throws {
        let ring = [MapCoordinate(latitude: 0, longitude: 0), MapCoordinate(latitude: 1, longitude: 0),
                    MapCoordinate(latitude: 1, longitude: 1)]
        let rings = ["IL", "TX", "WA"].map { StatePolygon(stateCode: $0, outer: ring, holes: []) }
        let day = try XCTUnwrap(FinanceDate(iso: "2026-12-02"))
        let loads = (0..<3).map {
            RateMapLoad(id: "il\($0)", businessDate: day, pickupState: "IL", deliveryState: "OH",
                        rateCents: 300_000, loadedMiles: 1000)
        } + [RateMapLoad(id: "tx", businessDate: day, pickupState: "TX", deliveryState: "OK",
                         rateCents: 100_000, loadedMiles: 1000)]
        let result = RateMapEngine.compute(
            loads: loads, direction: .outbound, period: .month, basis: .allMiles,
            today: try XCTUnwrap(FinanceDate(iso: "2026-12-11")), weekStart: .monday
        )
        let painted = RateMapPainter.paint(rings: rings, result: result, selectedCode: "TX")
        let byCode = Dictionary(uniqueKeysWithValues: painted.map { ($0.stateCode, $0) })
        XCTAssertEqual(byCode["IL"]?.fillHex, RateMapStyle.above)
        XCTAssertEqual(byCode["TX"]?.fillHex, RateMapStyle.lowData)
        XCTAssertEqual(byCode["TX"]?.strokeHex, StateOutlineStyle.selected)
        XCTAssertEqual(byCode["TX"]?.zIndex, 10)
        XCTAssertEqual(byCode["WA"]?.fillHex, RateMapStyle.noData)
    }
}
