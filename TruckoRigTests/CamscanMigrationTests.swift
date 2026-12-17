import XCTest
@testable import TruckoRig

/// Camera/Scan v14 (Android Room MIGRATION_50_51): additive nullable columns, existing rows kept,
/// the receipt-name backfill, a safe re-run, and the diesel numbers surviving a save and read.
@MainActor
final class CamscanMigrationTests: XCTestCase {

    private func insertLoad(_ probe: SchemaProbe, id: String, trip: String) throws {
        try probe.execute(
            """
            INSERT INTO load (
                id, tripId, date, totalRate, totalMiles, puCount, delCount, stopCount, weekNumber, year,
                parsedAt, updatedAt, isDispute, disputeCompleted, durationDays
            ) VALUES (?, ?, 1000.0, 1500.0, 800.0, 1, 1, 2, 49, 2026, 1000.0, 1000.0, 0, 0, 2.0)
            """,
            [id, trip]
        )
    }

    private func insertDiesel(_ probe: SchemaProbe, id: String, source: String?, receipt: String?) throws {
        try probe.execute(
            """
            INSERT INTO diesel (
                id, gallons, totalCost, pricePerGallon, date, updatedAt, sourceFileName, receiptFileName
            )
            VALUES (?, 100.0, 412.5, 4.125, 1000.0, 1000.0, ?, ?)
            """,
            [id, source, receipt]
        )
    }

    func testV14AddsColumnsAndIndexAndKeepsRows() throws {
        let (_, probe) = try AppDatabase.ephemeral(stoppingAt: AppDatabase.taxProfileMigration)
        let loadId = UUID().uuidString
        let scanId = UUID().uuidString
        try insertLoad(probe, id: loadId, trip: "T-1")
        try probe.execute(
            "INSERT INTO scan (id, loadId, fileName, timestamp) VALUES (?, ?, ?, 1000.0)",
            [scanId, loadId, "scan.pdf"]
        )
        try insertDiesel(probe, id: UUID().uuidString, source: nil, receipt: nil)
        XCTAssertFalse(try probe.columns(of: "load").contains("pickupDate"))

        try probe.migrateRemaining()

        XCTAssertTrue(try probe.appliedMigrations().contains(AppDatabase.camscanLinksMigration))
        XCTAssertTrue(try probe.columns(of: "load").contains("pickupDate"))
        XCTAssertTrue(try probe.columns(of: "load").contains("rateConFileName"))
        XCTAssertTrue(try probe.columns(of: "diesel").contains("printedTotalCents"))
        XCTAssertTrue(try probe.columns(of: "diesel").contains("printedPricePerGallonMills"))
        XCTAssertTrue(try probe.columns(of: "scan").contains("linkedEntityType"))
        XCTAssertTrue(try probe.columns(of: "scan").contains("linkedEntityId"))
        XCTAssertEqual(try probe.rowCount(of: "load"), 1)
        XCTAssertEqual(try probe.rowCount(of: "scan"), 1)
        XCTAssertEqual(try probe.rowCount(of: "diesel"), 1)
    }

    func testBackfillCopiesImageAndPdfNamesOnly() throws {
        let (_, probe) = try AppDatabase.ephemeral(stoppingAt: AppDatabase.taxProfileMigration)
        let photo = UUID().uuidString
        let pdf = UUID().uuidString
        let sheet = UUID().uuidString
        let kept = UUID().uuidString
        try insertDiesel(probe, id: photo, source: "Pilot_Receipt.JPG", receipt: nil)
        try insertDiesel(probe, id: pdf, source: "fuel.pdf", receipt: nil)
        try insertDiesel(probe, id: sheet, source: "fuel_week.xlsx", receipt: nil)
        try insertDiesel(probe, id: kept, source: "other.png", receipt: "mine.jpg")

        try probe.migrateRemaining()

        var receipts: [String: String?] = [:]
        for fill in try probe.diesel() { receipts[fill.id.uuidString] = fill.receiptFileName }
        XCTAssertEqual(receipts[photo], "Pilot_Receipt.JPG")
        XCTAssertEqual(receipts[pdf], "fuel.pdf")
        XCTAssertNil(try XCTUnwrap(receipts[sheet]))
        XCTAssertEqual(receipts[kept], "mine.jpg")
    }

    func testRunningTheStepTwiceChangesNothing() throws {
        let (_, probe) = try AppDatabase.ephemeral(stoppingAt: AppDatabase.taxProfileMigration)
        try insertDiesel(probe, id: UUID().uuidString, source: "a.jpg", receipt: nil)
        try probe.migrateRemaining()
        let before = try probe.columns(of: "diesel")
        try probe.rerunCamscanStep()
        XCTAssertEqual(try probe.columns(of: "diesel"), before)
        XCTAssertEqual(try probe.diesel().first?.receiptFileName, "a.jpg")
    }

    func testDieselPrintedNumbersSurviveSaveAndRead() throws {
        let (_, probe) = try AppDatabase.ephemeral(stoppingAt: AppDatabase.camscanLinksMigration)
        let fill = Diesel(
            gallons: 100, totalCost: 412.5, pricePerGallon: 4.125,
            printedTotalCents: 41_200, printedPricePerGallonMills: 4_119
        )
        try probe.save(fill)
        let read = try XCTUnwrap(try probe.diesel().first { $0.id == fill.id })
        XCTAssertEqual(read.printedTotalCents, 41_200)
        XCTAssertEqual(read.printedPricePerGallonMills, 4_119)
    }

    /// GB-138 1.12 (Android MIGRATION_51_52): booking columns are added and survive a save and read.
    func testV15BookingColumnsSurviveSaveAndRead() throws {
        let (database, probe) = try AppDatabase.ephemeral(stoppingAt: AppDatabase.loadBookingMigration)
        let columns = try probe.columns(of: "load")
        for column in ["broker", "pickupWindow", "deliveryWindow"] {
            XCTAssertTrue(columns.contains(column), column)
        }
        let load = Load(tripId: "T-BOOK", date: Date(timeIntervalSince1970: 1_700_000_000), totalRate: 1, totalMiles: 1)
        load.broker = "TQL"
        load.pickupWindow = "08:00-12:00"
        try database.save(load)
        let read = try XCTUnwrap(try database.load(tripId: "T-BOOK"))
        XCTAssertEqual(read.broker, "TQL")
        XCTAssertEqual(read.pickupWindow, "08:00-12:00")
        XCTAssertNil(read.deliveryWindow)
    }
}
