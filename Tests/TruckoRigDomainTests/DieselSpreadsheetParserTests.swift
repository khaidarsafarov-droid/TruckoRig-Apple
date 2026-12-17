import XCTest
@testable import TruckoRigDomain

final class DieselSpreadsheetParserTests: XCTestCase {

    private let week = TruckingWeek(
        weekStart: .sunday,
        timeZone: TimeZone(secondsFromGMT: 0) ?? .gmt
    )

    func testParseFileNameExtractsDriverAndDates() {
        let meta = DieselSpreadsheetParser.parseFileName("Khaidar-Safarov_2026-08-17-2026-08-23.xlsx.xlsx")
        XCTAssertEqual(meta?.driver, "Khaidar Safarov")
        XCTAssertEqual(meta?.start, "2026-08-17")
        XCTAssertEqual(meta?.end, "2026-08-23")
    }

    func testParseReadsFleetStyleWorkbook() throws {
        let bytes = workbook(
            headers: ["Date", "Location", "Gallons", "Price / gal", "Amount"],
            rows: [
                ["2026-08-18", "Pilot, Garner NC", "52.10", "3.89", "202.67"],
                ["2026-08-20", "Love's, Atlanta GA", "48.00", "3.75", "180.00"],
            ]
        )
        let table = try XCTUnwrap(XlsxTableReader.primaryTable(data: bytes))
        XCTAssertEqual(table.first?.first, "Date")
        XCTAssertEqual(table.dropFirst().first?.last, "202.67")
        let result = try DieselSpreadsheetParser.parse(
            rows: table,
            fileName: "Khaidar-Safarov_2026-08-17-2026-08-23.xlsx",
            week: week,
            metricFallback: false
        )
        XCTAssertEqual(result.fills.count, 2)
        XCTAssertEqual(result.driverName, "Khaidar Safarov")
        XCTAssertEqual(result.year, 2026)
        XCTAssertEqual(result.weekStartDate, "2026-08-16")
        XCTAssertEqual(result.weekEndDate, "2026-08-22")
        XCTAssertEqual(result.fills[0].totalAmount, 202.67, accuracy: 0.01)
        XCTAssertEqual(result.fills[0].gallons ?? 0, 52.10, accuracy: 0.01)
        XCTAssertEqual(result.fills[0].location, "Pilot, Garner NC")
        XCTAssertEqual(result.fills[0].transactionDate, "2026-08-18")
    }

    func testParseSkipsNonDieselProductRows() throws {
        let rows = [
            ["Date", "Product", "Gallons", "Amount"],
            ["2026-08-18", "Diesel #2", "40.0", "150.00"],
            ["2026-08-19", "DEF", "5.0", "20.00"],
        ]
        let result = try DieselSpreadsheetParser.parse(
            rows: rows,
            fileName: "driver_2026-08-17-2026-08-23.xlsx",
            week: week,
            metricFallback: false
        )
        XCTAssertEqual(result.fills.count, 1)
        XCTAssertEqual(result.fills[0].totalAmount, 150, accuracy: 0.01)
    }

    func testParseDropsARowWhoseDateCellIsBlank() throws {
        let rows = [
            ["Date", "Location", "Gallons", "Amount"],
            ["2026-08-18", "Pilot", "40.0", "150.00"],
            ["", "Love's", "10.0", "40.00"],
        ]
        let result = try DieselSpreadsheetParser.parse(
            rows: rows,
            fileName: "driver_2026-08-17-2026-08-23.xlsx",
            week: week,
            metricFallback: false
        )
        XCTAssertEqual(result.fills.count, 1)
        XCTAssertEqual(result.fills[0].totalAmount, 150, accuracy: 0.01)
    }

    func testParseDateCellReadsExcelSerial() {
        XCTAssertEqual(DieselSpreadsheetParser.parseDateCell("46293.795138888891"), "2026-09-28")
        XCTAssertEqual(DieselSpreadsheetParser.parseDateCell("46299.75"), "2026-10-04")
        XCTAssertNil(DieselSpreadsheetParser.parseDateCell("3513.73"))
    }

    func testParseReadsPrimexInvoiceWithExcelDatesAndDiscount() throws {
        let header = [
            "Driver Name", "Tran Date", "Location Name", "City", "State/Prov", "Item",
            "Unit Price", "Disc PPU", "Qty", "Disc Amt", "Amt",
            "Total Payables after Non-cash Adjustment:",
        ]
        let fills = [
            primex(
                "46293.795138888891", "PILOT NEWBURGH 394", "NEWBURGH", "NY",
                "63.9", "6.799", "5.907", "56.9988", "377.4573"
            ),
            primex(
                "46294.409722222219", "TA SOUTHINGTON", "MILLDALE", "CT",
                "142.74", "6.739", "5.848", "127.18134", "834.74352"
            ),
            primex(
                "46295.61319444445", "LOVES #682 TRAVEL STOP", "HAGERSTOWN", "MD",
                "55.99", "6.849", "5.787", "59.46138", "324.01413"
            ),
            primex(
                "46296.871527777781", "LOVES #682 TRAVEL STOP", "HAGERSTOWN", "MD",
                "72.3", "6.849", "5.838", "73.0953", "422.0874"
            ),
            primex(
                "46298.714583333334", "LOVES #646 TRAVEL STOP", "WILLINGTON", "CT",
                "121.63", "6.719", "5.974", "90.61435", "726.61762"
            ),
            primex(
                "46299.75", "LOVES #330 TRAVEL STOP", "BAXTER", "TN",
                "147.58", "5.949", "5.616", "49.14414", "828.80928"
            ),
        ]
        let rows = [
            ["Driver's Name", "ULSD Qty", "ULSD Amt", "Total Discount", "Fees", "Total"],
            ["Khaidar Safarov", "604.14", "3513.73", "456.50", "0", "3513.73"],
            ["DETAILS:"],
            header,
            ["Khaidar Safarov"],
            ["Khaidar Safarov", "46297", "TA", "CITY", "NY", "DEF", "4.00", "3.50", "5.0", "2.50", "17.50"],
        ] + fills
        let result = try DieselSpreadsheetParser.parse(
            rows: rows,
            fileName: "diesel_7299.xlsx",
            week: week,
            metricFallback: false
        )
        XCTAssertEqual(result.fills.count, 6)
        XCTAssertEqual(result.driverName, "Khaidar Safarov")
        XCTAssertEqual(result.weekStartDate, "2026-09-27")
        XCTAssertEqual(result.weekEndDate, "2026-10-03")
        let gallons = result.fills.reduce(0) { $0 + ($1.gallons ?? 0) }
        let amount = result.fills.reduce(0) { $0 + $1.totalAmount }
        XCTAssertEqual(gallons, 604.14, accuracy: 0.02)
        XCTAssertEqual(amount, 3513.73, accuracy: 0.02)
        let first = try XCTUnwrap(result.fills.first)
        XCTAssertEqual(first.transactionDate, "2026-09-28")
        XCTAssertEqual(first.location, "PILOT NEWBURGH 394, NEWBURGH, NY")
        XCTAssertEqual(first.gallons ?? 0, 63.9, accuracy: 0.01)
        XCTAssertEqual(first.pricePerGallon ?? 0, 6.799, accuracy: 0.001)
        XCTAssertEqual(first.discountPricePerGallon ?? 0, 5.907, accuracy: 0.001)
        XCTAssertEqual(first.totalAmount, 377.4573, accuracy: 0.001)
        XCTAssertEqual(result.fills.last?.transactionDate, "2026-10-04")
        XCTAssertEqual(result.fills.last?.location, "LOVES #330 TRAVEL STOP, BAXTER, TN")
        let comparison = DieselImportMath.comparison(
            existingTotals: [100],
            existingGallons: [10],
            imported: result.fills
        )
        XCTAssertEqual(comparison.existingCount, 1)
        XCTAssertEqual(comparison.importedCount, 6)
        XCTAssertEqual(comparison.deltaTotal, amount - 100, accuracy: 0.02)
    }

    func testParseConvertsLiterVolumeAndPriceToGallons() throws {
        let rows = [
            ["Date", "Location", "Liters", "Price / L", "Amount"],
            ["2026-08-18", "Station, Lyon", "100.00", "1.50", "150.00"],
        ]
        let result = try DieselSpreadsheetParser.parse(
            rows: rows,
            fileName: "driver_2026-08-17-2026-08-23.xlsx",
            week: week,
            metricFallback: false
        )
        let storedGallons = MeasurementUnits.storageVolume(100, system: .kilometers)
        let storedPrice = MeasurementUnits.storageUnitPrice(1.50, system: .kilometers)
        XCTAssertEqual(result.fills.count, 1)
        XCTAssertEqual(result.fills[0].gallons ?? 0, storedGallons, accuracy: 0.0001)
        XCTAssertEqual(result.fills[0].pricePerGallon ?? 0, storedPrice, accuracy: 0.0001)
        XCTAssertEqual(result.fills[0].totalAmount, 150, accuracy: 0.01)
    }

    func testFuelQtyColumnIsVolumeNotTheProduct() throws {
        let rows = [
            ["Date", "Fuel Qty", "Fuel Type", "Amount"],
            ["2026-08-18", "120.50", "Diesel", "469.99"],
            ["2026-08-18", "5.00", "DEF", "20.00"],
        ]
        let result = try DieselSpreadsheetParser.parse(
            rows: rows,
            fileName: "fuel-qty.csv",
            week: week,
            metricFallback: false
        )
        XCTAssertEqual(result.fills.count, 1)
        XCTAssertEqual(result.fills[0].gallons ?? 0, 120.50, accuracy: 0.01)
        XCTAssertEqual(result.fills[0].totalAmount, 469.99, accuracy: 0.01)
        XCTAssertEqual(result.fills[0].productLabel, "Diesel")
    }

    func testFuelCardAndDiscountAreNotTheProductWithoutAFuelTypeColumn() throws {
        let rows = [
            ["Date", "Fuel Card", "Fuel Discount", "Fuel Qty", "Fuel Cost", "Product Description"],
            ["2026-08-18", "7083 0000 1111", "0.40", "120.50", "469.99", "ULSD Diesel"],
            ["2026-08-18", "7083 0000 1111", "0.00", "5.00", "20.00", "DEF"],
        ]
        let result = try DieselSpreadsheetParser.parse(
            rows: rows,
            fileName: "comdata.csv",
            week: week,
            metricFallback: false
        )
        XCTAssertEqual(result.fills.count, 1)
        XCTAssertEqual(result.fills[0].gallons ?? 0, 120.50, accuracy: 0.01)
        XCTAssertEqual(result.fills[0].totalAmount, 469.99, accuracy: 0.01)
        XCTAssertEqual(result.fills[0].productLabel, "ULSD Diesel")
    }

    func testFuelCardAloneDoesNotDropEveryRow() throws {
        let rows = [
            ["Date", "Fuel Card", "Fuel Tax", "Gallons", "Amount"],
            ["2026-08-18", "7083 0000 1111", "12.00", "120.50", "469.99"],
        ]
        let result = try DieselSpreadsheetParser.parse(
            rows: rows,
            fileName: "efs.csv",
            week: week,
            metricFallback: false
        )
        XCTAssertEqual(result.fills.count, 1)
        XCTAssertEqual(result.fills[0].totalAmount, 469.99, accuracy: 0.01)
    }

    func testADatedRowThatMentionsTotalIsKept() throws {
        let rows = [
            ["Date", "Location", "Gallons", "Amount"],
            ["2026-08-18", "Total Fuel, Dallas TX", "40.0", "150.00"],
            ["", "Total", "", ""],
        ]
        let result = try DieselSpreadsheetParser.parse(
            rows: rows,
            fileName: "fills.csv",
            week: week,
            metricFallback: false
        )
        XCTAssertEqual(result.fills.count, 1)
        XCTAssertEqual(result.fills[0].location, "Total Fuel, Dallas TX")
    }

    func testCSVKeepsAQuotedComma() {
        let table = DieselSpreadsheetParser.csvTable("Date,Location\n2026-08-18,\"Pilot, NC\"\n")
        XCTAssertEqual(table.count, 2)
        XCTAssertEqual(table[1][1], "Pilot, NC")
    }

    func testTransactionDateStaysOnTheSheetDay() {
        let date = DieselSpreadsheetParser.transactionDate(
            "2026-10-04",
            week: week,
            fallback: Date(timeIntervalSince1970: 0)
        )
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        XCTAssertEqual(calendar.component(.day, from: date), 4)
        XCTAssertEqual(calendar.component(.month, from: date), 10)
        XCTAssertEqual(calendar.component(.hour, from: date), 12)
    }

    func testSlashAndDotYearFirstDatesDoNotFallBackToTwoDigitUSYear() {
        XCTAssertEqual(DieselSpreadsheetParser.parseDateCell("2026/08/17"), "2026-08-17")
        XCTAssertEqual(DieselSpreadsheetParser.parseDateCell("2026.08.17"), "2026-08-17")
        XCTAssertEqual(DieselSpreadsheetParser.parseDateCell("2026-08-17"), "2026-08-17")
        XCTAssertEqual(DieselSpreadsheetParser.parseDateCell("08/17/2026"), "2026-08-17")
    }

    private func primex(
        _ serial: String,
        _ location: String,
        _ city: String,
        _ state: String,
        _ qty: String,
        _ unitPrice: String,
        _ discPPU: String,
        _ discAmt: String,
        _ amt: String
    ) -> [String] {
        ["Khaidar Safarov", serial, location, city, state, "ULSD", unitPrice, discPPU, qty, discAmt, amt]
    }

    private func workbook(headers: [String], rows: [[String]]) -> Data {
        let head = headers.map { XlsxCell.text($0) }
        let body = rows.map { row in row.map { XlsxCell.text($0) } }
        let sheet = XlsxSheet(name: "Fuel", rows: [head] + body, headerRow: true)
        return XlsxWorkbook.data(sheets: [sheet])
    }
}
