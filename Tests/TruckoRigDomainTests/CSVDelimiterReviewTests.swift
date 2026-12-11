import XCTest
@testable import TruckoRigDomain

/// Cases from the Gemini review of the CSV delimiter fix (#148).
final class CSVDelimiterReviewTests: XCTestCase {
    func testBomBeforeQuotedFirstHeaderImports() {
        let csv = "\u{FEFF}\"trip_id\";\"date\";\"total_rate\"\r\n\"T-BOMQ\";\"2025-12-31\";\"1750.25\"\r\n"
        let parsed = CSVExportParser.parse(csv)
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed.first?.tripId, "T-BOMQ")
        XCTAssertEqual(parsed.first?.date, "2025-12-31")
        XCTAssertEqual(parsed.first?.totalRate ?? 0, 1750.25, accuracy: 0.001)
    }

    func testSemicolonHeaderWithQuotedCommaUsesSemicolon() {
        let csv = "\"trip_id\";\"point_a (City, ST)\";\"total_rate, USD\"\nT-SEMI2;\"Garner, NC\";2400.00\n"
        XCTAssertEqual(CSVExportParser.delimiter(of: csv), ";")
        let rows = CSVExportParser.tokenize(csv, delimiter: CSVExportParser.delimiter(of: csv))
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[1], ["T-SEMI2", "Garner, NC", "2400.00"])
    }

    func testRussianSemicolonHeaderWithCommaInsideQuotes() {
        XCTAssertEqual(CSVExportParser.delimiter(of: "\"Рейс\";\"Ставка, $\";\"Дата\"\nT-1;100;2026-01-01\n"), ";")
    }

    func testTabExportWithEmptyLeadingColumnAndAllFields() {
        let csv = "notes\ttrip_id\tdate\ttotal_rate\n\tT-TAB2\t2026-01-01\t1275.50\n"
        let parsed = CSVExportParser.parse(csv)
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed.first?.tripId, "T-TAB2")
        XCTAssertEqual(parsed.first?.date, "2026-01-01")
        XCTAssertEqual(parsed.first?.totalRate ?? 0, 1275.50, accuracy: 0.001)
    }

    func testCommaCsvWithSemicolonsAndRussianNotesStaysCommaDelimited() {
        let csv = "trip_id,date,point_a,total_rate\nT-RU2,2026-01-02,\"Филадельфия; PA\tсклад 4\",3150.00\n"
        XCTAssertEqual(CSVExportParser.delimiter(of: csv), ",")
        let parsed = CSVExportParser.parse(csv)
        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed.first?.tripId, "T-RU2")
        XCTAssertEqual(parsed.first?.pointA, "Филадельфия; PA\tсклад 4")
        XCTAssertEqual(parsed.first?.totalRate ?? 0, 3150.00, accuracy: 0.001)
    }

    func testSemicolonExportWithLeadingBlankLineAndDecimalComma() {
        let csv = "\ntrip_id;date;total_rate\nT-EU1;2026-03-01;2500,50\n"
        XCTAssertEqual(CSVExportParser.delimiter(of: csv), ";")
        let parsed = CSVExportParser.parse(csv)
        XCTAssertEqual(parsed.first?.tripId, "T-EU1")
        XCTAssertEqual(parsed.first?.totalRate ?? 0, 2500.50, accuracy: 0.001)
    }

    func testCrlfRowsAreSeparateRows() {
        let parsed = CSVExportParser.parse("trip_id,date,total_rate\r\nT-1,2026-01-01,100\r\nT-2,2026-01-02,200\r\n")
        XCTAssertEqual(parsed.map(\.tripId), ["T-1", "T-2"])
    }
}
