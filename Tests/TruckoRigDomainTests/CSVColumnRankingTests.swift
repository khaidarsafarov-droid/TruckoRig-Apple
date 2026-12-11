import XCTest
@testable import TruckoRigDomain

/// Port of Android #648 (CSV column ranking) plus the Gemini review cases.
final class CSVColumnRankingTests: XCTestCase {
    func testPrefersTotalRateOverRatePerMileAndSkipsDeadhead() throws {
        let csv = """
        trip_date,trip_id,rate_per_mile,total_rate,deadhead_miles,total_miles,origin,destination
        2026-03-01,T-116KYL6KW,2.50,2500.00,40,1000,"Garner, NC","Perrysburg, OH"
        """
        let load = try XCTUnwrap(CSVExportParser.parse(csv).first)
        XCTAssertEqual(load.tripId, "T-116KYL6KW")
        XCTAssertEqual(load.totalRate, 2500, accuracy: 0.001)
        XCTAssertEqual(load.totalMiles, 1000, accuracy: 0.001)
        XCTAssertEqual(load.date, "2026-03-01")
        XCTAssertEqual(load.pointA, "Garner, NC")
        XCTAssertEqual(load.pointB, "Perrysburg, OH")
    }

    func testReadsPointAAndPointBFromTheIosExport() throws {
        let csv = """
        trip_id,date,point_a,point_b,total_rate,total_miles
        T-116KYL6KW,2025-08-04,"Garner, NC","Perrysburg, OH",2500.00,850.00
        """
        let load = try XCTUnwrap(CSVExportParser.parse(csv).first)
        XCTAssertEqual(load.pointA, "Garner, NC")
        XCTAssertEqual(load.pointB, "Perrysburg, OH")
        XCTAssertEqual(load.totalMiles, 850, accuracy: 0.001)
    }

    func testLinehaulBeatsRatePerMi() throws {
        let csv = """
        trip_id,date,rate/mi,linehaul,loaded_miles,origin,destination
        T-LH1,2026-03-02,3.10,2800.00,900,"Garner, NC","Dallas, TX"
        """
        let load = try XCTUnwrap(CSVExportParser.parse(csv).first)
        XCTAssertEqual(load.totalRate, 2800, accuracy: 0.001)
        XCTAssertEqual(load.totalMiles, 900, accuracy: 0.001)
    }

    func testRatePerMileIsNotMilesAndTripIdBeatsTripStatus() throws {
        let csv = """
        trip_status,Trip ID,dispute_date,trip_date,rate_per_mile,total_rate,loaded_miles,pickup_time,pickup_location
        Completed,T-REL2,2026-02-01,2026-01-28,3.10,2294.00,740,08:00,"Garner, NC"
        """
        let load = try XCTUnwrap(CSVExportParser.parse(csv).first)
        XCTAssertEqual(load.tripId, "T-REL2")
        XCTAssertEqual(load.totalMiles, 740, accuracy: 0.001)
        XCTAssertEqual(load.totalRate, 2294, accuracy: 0.001)
    }

    func testRoundTripOfTheJournalExportIsUnchanged() {
        let record = LoadCSVRecord(
            tripId: "T-1", date: "2026-01-05", pointA: "Garner, NC", pointB: "Dallas, TX",
            totalRate: 2500, totalMiles: 1000, stopCount: 2, weekNumber: 2, year: 2026
        )
        XCTAssertEqual(CSVExportParser.parse(CSVExportParser.csv(from: [record])), [record])
    }
}
