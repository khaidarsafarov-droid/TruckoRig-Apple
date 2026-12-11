import Foundation
import XCTest
@testable import TruckoRigDomain

/// Runs every case in `rate_map_vectors_v1.json`. iOS wrote the file first (Android stage 3 has not
/// started); Android must copy it byte-for-byte.
final class RateMapVectorTests: XCTestCase {
    private typealias JSON = [String: Any]

    private func cases(_ op: String) throws -> [JSON] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "rate_map_vectors_v1", withExtension: "json"))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? JSON)
        XCTAssertEqual(root["schema"] as? String, "rate_map_vectors_v1")
        let all = try XCTUnwrap(root["cases"] as? [JSON])
        let rows = all.filter { $0["op"] as? String == op }
        XCTAssertFalse(rows.isEmpty, op)
        return rows
    }

    private func int64(_ value: Any?) -> Int64? {
        guard let number = value as? NSNumber, !(value is NSNull) else { return nil }
        return number.int64Value
    }

    private func double(_ value: Any?) -> Double { (value as? NSNumber)?.doubleValue ?? 0 }

    private func load(_ item: JSON, _ id: String) throws -> RateMapLoad {
        RateMapLoad(
            id: item["id"] as? String ?? "",
            businessDate: try XCTUnwrap((item["date"] as? String).flatMap(FinanceDate.init(iso:)), id),
            pickupState: item["pickupState"] as? String,
            deliveryState: item["deliveryState"] as? String,
            rateCents: int64(item["rateCents"]) ?? 0,
            loadedMiles: double(item["loadedMiles"]),
            deadheadMiles: double(item["deadheadMiles"])
        )
    }

    func testComputeCases() throws {
        for row in try cases("compute") {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let loads = try XCTUnwrap(input["loads"] as? [JSON], id).map { try load($0, id) }
            let result = RateMapEngine.compute(
                loads: loads,
                direction: RateMapDirection(key: input["direction"] as? String),
                period: RateMapPeriod(key: input["period"] as? String),
                basis: RateMapMilesBasis(key: input["basis"] as? String),
                today: try XCTUnwrap((input["today"] as? String).flatMap(FinanceDate.init(iso:)), id),
                weekStart: try XCTUnwrap(FinanceWeekStart(rawValue: input["weekStart"] as? String ?? ""), id),
                autoWiden: input["autoWiden"] as? Bool ?? true
            )
            let expect = try XCTUnwrap(row["expect"] as? JSON, id)
            XCTAssertEqual(result.period.key, expect["period"] as? String, id)
            XCTAssertEqual(result.widenedFrom?.key, expect["widenedFrom"] as? String, id)
            XCTAssertEqual(result.mappedTrips, (expect["mappedTrips"] as? NSNumber)?.intValue, id)
            XCTAssertEqual(result.excludedCount, (expect["excludedCount"] as? NSNumber)?.intValue, id)
            XCTAssertEqual(result.grossCents, int64(expect["grossCents"]), id)
            XCTAssertEqual(result.rpmAllCents, int64(expect["rpmAllCents"]), id)
            XCTAssertEqual(result.rpmLoadedCents, int64(expect["rpmLoadedCents"]), id)
            XCTAssertEqual(result.avgRpmCents, int64(expect["avgRpmCents"]), id)
            XCTAssertEqual(result.hasNoLoads, expect["hasNoLoads"] as? Bool, id)
            let states = try XCTUnwrap(expect["states"] as? [JSON], id)
            XCTAssertEqual(result.states.map(\.code), states.map { $0["code"] as? String ?? "" }, id)
            for (got, want) in zip(result.states, states) {
                let tag = "\(id) \(got.code)"
                XCTAssertEqual(got.trips, (want["trips"] as? NSNumber)?.intValue, tag)
                XCTAssertEqual(got.grossCents, int64(want["grossCents"]), tag)
                XCTAssertEqual(got.rpmAllCents, int64(want["rpmAllCents"]), tag)
                XCTAssertEqual(got.rpmLoadedCents, int64(want["rpmLoadedCents"]), tag)
                XCTAssertEqual(got.deltaPercent.map(Int64.init), int64(want["deltaPercent"]), tag)
                XCTAssertEqual(got.grade.rawValue, want["grade"] as? String, tag)
            }
        }
    }

    func testGradeCases() throws {
        for row in try cases("grade") {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let grade = RateMapEngine.grade(
                trips: (input["trips"] as? NSNumber)?.intValue ?? 0,
                rpmCents: int64(input["rpmCents"]),
                avgCents: int64(input["avgCents"])
            )
            XCTAssertEqual(grade.rawValue, (row["expect"] as? JSON)?["grade"] as? String, id)
        }
    }

    func testCameraCase() throws {
        let row = try XCTUnwrap(try cases("camera").first)
        let expect = try XCTUnwrap(row["expect"] as? JSON)
        let southWest = try XCTUnwrap(expect["southWest"] as? JSON)
        let northEast = try XCTUnwrap(expect["northEast"] as? JSON)
        XCTAssertEqual(RateMapEngine.conusSouthWest.latitude, double(southWest["lat"]))
        XCTAssertEqual(RateMapEngine.conusSouthWest.longitude, double(southWest["lng"]))
        XCTAssertEqual(RateMapEngine.conusNorthEast.latitude, double(northEast["lat"]))
        XCTAssertEqual(RateMapEngine.conusNorthEast.longitude, double(northEast["lng"]))
        XCTAssertEqual(RateMapEngine.cameraPaddingPoints, double(expect["paddingPt"]))
    }

    func testPrefsCases() throws {
        for row in try cases("prefs") {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let prefs = RateMapPrefs(
                direction: RateMapDirection(key: input["direction"] as? String),
                period: RateMapPeriod(key: input["period"] as? String),
                milesBasis: RateMapMilesBasis(key: input["milesBasis"] as? String),
                selectedState: input["selectedState"] as? String
            )
            let expect = try XCTUnwrap(row["expect"] as? JSON, id)
            XCTAssertEqual(prefs.direction.key, expect["direction"] as? String, id)
            XCTAssertEqual(prefs.period.key, expect["period"] as? String, id)
            XCTAssertEqual(prefs.milesBasis.key, expect["milesBasis"] as? String, id)
            XCTAssertEqual(prefs.selectedState, expect["selectedState"] as? String, id)
        }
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
