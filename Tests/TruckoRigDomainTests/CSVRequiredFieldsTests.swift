import XCTest
@testable import TruckoRigDomain

/// Android parity: CSV rows without a readable date or without a positive rate are not imported.
final class CSVRequiredFieldsTests: XCTestCase {
    func testRowsWithoutADateAreSkipped() {
        let csv = "trip_id,date,total_rate\nT-1,,1000\nT-2,not a date,1200\n"
            + "T-3,2026-01-03,1300\n"
        XCTAssertEqual(CSVExportParser.parse(csv).map(\.tripId), ["T-3"])
        XCTAssertEqual(CSVExportParser.parse("trip_id,total_rate\nT-4,900\n").count, 0)
    }

    func testRowsWithoutAPositiveRateAreSkipped() {
        let csv = "trip_id,date,total_rate\nT-1,2026-01-01,\nT-2,2026-01-02,0\n"
            + "T-3,2026-01-03,-500\nT-4,2026-01-04,1400\n"
        XCTAssertEqual(CSVExportParser.parse(csv).map(\.tripId), ["T-4"])
    }

    func testOtherDateFormatsAreKeptAsIso() {
        let csv = "trip_id,date,total_rate\nT-1,01/05/2026,1000\nT-2,15.03.2026,1100\n"
        XCTAssertEqual(CSVExportParser.parse(csv).map(\.date), ["2026-01-05", "2026-03-15"])
        XCTAssertEqual(TelegramExportText.csvLoads(csv).count, 2)
        XCTAssertTrue(TelegramExportText.csvLoads(csv).allSatisfy { $0.date != nil })
    }

    func testUndatedRowsDoNotReachTheJournal() {
        XCTAssertTrue(TelegramExportText.csvLoads("trip_id,date,total_rate\nT-1,,1000\n").isEmpty)
    }
}
