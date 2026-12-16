import XCTest
@testable import TruckoRig

@MainActor
final class WeekReindexerTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC") ?? .gmt

    /// GB-138 4.4: only rows whose week moved are written, and they are written with the new week.
    func testOnlyMovedRowsAreRefiledInOneWrite() throws {
        let database = try AppDatabase.ephemeral()
        let sunday = TruckingWeek(weekStart: .sunday, timeZone: utc)
        let monday = TruckingWeek(weekStart: .monday, timeZone: utc)
        // 2026-01-04 is a Sunday; 2026-01-07 is a Wednesday.
        let onSunday = Load(
            tripId: "T-SUN", date: Date(timeIntervalSince1970: 1_767_528_000), totalRate: 1, totalMiles: 1
        )
        let midweek = Load(
            tripId: "T-WED", date: Date(timeIntervalSince1970: 1_767_787_200), totalRate: 1, totalMiles: 1
        )
        for load in [onSunday, midweek] {
            load.refreshDerivedFields(week: sunday)
            try database.save(load)
        }
        let expected = Dictionary(uniqueKeysWithValues: [onSunday, midweek].map { load -> (String, Int) in
            let copy = Load(tripId: load.tripId, date: load.date, totalRate: 1, totalMiles: 1)
            copy.refreshDerivedFields(week: monday)
            return (load.tripId, copy.weekNumber)
        })
        let moved = [onSunday, midweek].filter { expected[$0.tripId] != $0.weekNumber }.count

        let report = try WeekReindexer.reindex(in: database, week: monday)

        XCTAssertEqual(report.loads, moved)
        XCTAssertGreaterThan(report.loads, 0)
        for load in try database.loads() {
            XCTAssertEqual(load.weekNumber, expected[load.tripId], load.tripId)
        }
        XCTAssertEqual(try WeekReindexer.reindex(in: database, week: monday), WeekReindexer.Report())
    }
}
