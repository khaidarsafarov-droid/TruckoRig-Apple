import Foundation
import XCTest
@testable import TruckoRigDomain

/// Runs every case in `rate_map_vectors_v1.json` exactly. The file is a byte-for-byte copy of Android
/// `truckerload/app/src/test/resources/rate_map_vectors_v1.json` (MyFinance #668).
final class RateMapVectorTests: XCTestCase {
    private typealias JSON = [String: Any]

    private func cases(_ op: String) throws -> [JSON] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "rate_map_vectors_v1", withExtension: "json"))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? JSON)
        XCTAssertEqual((root["version"] as? NSNumber)?.intValue, 1)
        let all = try XCTUnwrap(root["cases"] as? [JSON])
        return all.filter { $0["op"] as? String == op }
    }

    private func int64(_ value: Any?) -> Int64? {
        guard let number = value as? NSNumber, !(value is NSNull) else { return nil }
        return number.int64Value
    }

    private func int(_ value: Any?) -> Int? { int64(value).map(Int.init) }
    private func double(_ value: Any?) -> Double { (value as? NSNumber)?.doubleValue ?? 0 }
    private func day(_ value: Any?) -> FinanceDate? { (value as? String).flatMap(FinanceDate.init(iso:)) }

    func testComputeCases() throws {
        let rows = try cases("compute")
        XCTAssertGreaterThanOrEqual(rows.count, 10)
        for row in rows {
            let name = row["name"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, name)
            let loads = try XCTUnwrap(input["loads"] as? [JSON], name).map { item in
                RateMapLoad(
                    id: item["id"] as? String ?? "",
                    businessDate: try XCTUnwrap(day(item["businessDate"]), name),
                    pickupState: item["originState"] as? String,
                    deliveryState: item["destState"] as? String,
                    rateCents: int64(item["rateCents"]) ?? 0,
                    loadedMiles: double(item["loadedMiles"]),
                    deadheadMiles: double(item["deadheadMiles"])
                )
            }
            let window = FinanceWindow(
                start: try XCTUnwrap(day(input["start"]), name), end: try XCTUnwrap(day(input["end"]), name)
            )
            let result = RateMapEngine.compute(
                loads: loads,
                direction: RateMapDirection(key: input["direction"] as? String),
                basis: RateMapMilesBasis(key: input["milesBasis"] as? String),
                window: window
            )
            let expect = try XCTUnwrap(row["expected"] as? JSON, name)
            XCTAssertEqual(result.mappedTrips, int(expect["tripCount"]), name)
            XCTAssertEqual(result.excludedCount, int(expect["excludedCount"]), name)
            XCTAssertEqual(result.grossCents, int64(expect["rateCents"]), name)
            XCTAssertEqual(result.rpmAllCents, int64(expect["allMilesRpmCents"]), name)
            XCTAssertEqual(result.rpmLoadedCents, int64(expect["loadedRpmCents"]), name)
            XCTAssertEqual(result.avgRpmCents, int64(expect["averageRpmCents"]), name)
            let states = try XCTUnwrap(expect["states"] as? [JSON], name)
            XCTAssertEqual(result.states.map(\.code), states.map { $0["code"] as? String ?? "" }, name)
            for (got, want) in zip(result.states, states) {
                let tag = "\(name)/\(got.code)"
                XCTAssertEqual(got.trips, int(want["trips"]), tag)
                XCTAssertEqual(got.grossCents, int64(want["rateCents"]), tag)
                XCTAssertEqual(got.loadedMiles, double(want["loadedMiles"]), tag)
                XCTAssertEqual(got.allMiles - got.loadedMiles, double(want["deadheadMiles"]), accuracy: 1e-9, tag)
                XCTAssertEqual(got.rpmAllCents, int64(want["allMilesRpmCents"]), tag)
                XCTAssertEqual(got.rpmLoadedCents, int64(want["loadedRpmCents"]), tag)
                XCTAssertEqual(got.grade.rawValue, want["rating"] as? String, tag)
                XCTAssertEqual(got.deltaPercent, int(want["deltaPercent"]), tag)
            }
        }
    }

    func testChoosePeriodCases() throws {
        let rows = try cases("choosePeriod")
        XCTAssertGreaterThanOrEqual(rows.count, 5)
        for row in rows {
            let name = row["name"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, name)
            let counts = input["counts"] as? JSON ?? [:]
            let chosen = RateMapEngine.choosePeriod(requested: RateMapPeriod(key: input["requested"] as? String)) {
                (counts[$0.key] as? NSNumber)?.intValue ?? 0
            }
            XCTAssertEqual(chosen.key, (row["expected"] as? JSON)?["period"] as? String, name)
        }
    }

    func testPeriodWindowCases() throws {
        let rows = try cases("periodWindow")
        XCTAssertGreaterThanOrEqual(rows.count, 9)
        for row in rows {
            let name = row["name"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, name)
            let weekStart: FinanceWeekStart
            switch input["weekStart"] as? String {
            case "sunday": weekStart = .sunday
            case "saturday": weekStart = .saturday
            default: weekStart = .monday
            }
            let window = RateMapEngine.window(
                RateMapPeriod(key: input["period"] as? String),
                today: try XCTUnwrap(day(input["today"]), name),
                weekStart: weekStart,
                earliest: day(input["earliest"]),
                latest: day(input["latest"])
            )
            let expect = try XCTUnwrap(row["expected"] as? JSON, name)
            XCTAssertEqual(window.start.iso, expect["start"] as? String, name)
            XCTAssertEqual(window.end.iso, expect["end"] as? String, name)
        }
    }

    func testCrossBorderNeverSwapsDirection() throws {
        let load = RateMapLoad(
            id: "q", businessDate: try XCTUnwrap(FinanceDate(iso: "2026-02-02")),
            pickupState: "QC", deliveryState: "NY", rateCents: 100_000, loadedMiles: 500
        )
        XCTAssertNil(RateMapEngine.state(of: load, direction: .outbound))
        XCTAssertEqual(RateMapEngine.state(of: load, direction: .inbound), "NY")
    }
}
