import XCTest
@testable import TruckoRigDomain

/// `backup_cross_platform_v1.json` is shared byte-for-byte with Android `BackupCrossPlatformTest` (written by
/// the Android codec). Both phones must read the same Camera/Scan fields from it and keep them on a round trip.
final class BackupCrossPlatformTests: XCTestCase {
    private func fixture() throws -> BackupData {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "backup_cross_platform_v1", withExtension: "json"))
        return try BackupDataCodec.decode(String(decoding: try Data(contentsOf: url), as: UTF8.self))
    }

    func testReadsCamscanFields() throws {
        let backup = try fixture()
        let load = try XCTUnwrap(backup.loads.first)
        XCTAssertEqual(load.pickupDate, "2026-07-20")
        XCTAssertEqual(load.rateConFileName, "scan_20260720_081500_a1b2c3.pdf")
        let fill = try XCTUnwrap(backup.diesel.first)
        XCTAssertEqual(fill.receiptFileName, "rcpt_20260721_143000_d4e5f6.jpg")
        XCTAssertEqual(fill.printedTotalCents, 54_025)
        XCTAssertEqual(fill.printedPricePerGallonMills, 4_502)
        let expense = try XCTUnwrap(backup.miscExpenses?.first)
        XCTAssertEqual(expense.receiptFileName, "rcpt_20260721_160000_0a0b0c.jpg")
        XCTAssertEqual(expense.loadId, "L-ROUNDTRIP")
    }

    func testReadsScansWithLinks() throws {
        let scans = try XCTUnwrap(try fixture().scans)
        XCTAssertEqual(scans.count, 4)
        XCTAssertEqual(scans[0].loadId, "L-ROUNDTRIP")
        XCTAssertEqual(scans[0].category, "LOAD")
        XCTAssertEqual(scans[0].pageCount, 2)
        XCTAssertEqual(scans[0].linkedEntityType, "load")
        XCTAssertEqual(scans[1].linkedEntityType, "expense")
        XCTAssertEqual(scans[1].linkedEntityId, "5")
        XCTAssertEqual(scans[2].linkedEntityType, "maintenance")
        XCTAssertEqual(scans[2].linkedEntityId, "1721653200000")
        XCTAssertNil(scans[3].linkedEntityType)
        XCTAssertNil(scans[3].linkedEntityId)
        XCTAssertNil(scans[3].loadId)
    }

    func testRoundTripKeepsEverything() throws {
        let backup = try fixture()
        let again = try BackupDataCodec.decode(BackupDataCodec.encode(backup))
        XCTAssertEqual(again.scans, backup.scans)
        XCTAssertEqual(again.loads.first?.pickupDate, backup.loads.first?.pickupDate)
        XCTAssertEqual(again.loads.first?.rateConFileName, backup.loads.first?.rateConFileName)
        XCTAssertEqual(again.diesel, backup.diesel)
        XCTAssertEqual(again.miscExpenses, backup.miscExpenses)
    }

    func testFileWithoutScansLeavesThemAlone() throws {
        let json = #"{"schemaVersion":2,"version":2,"loads":[],"paychecks":[],"diesel":[]}"#
        XCTAssertNil(try BackupDataCodec.decode(json).scans)
    }

    func testLinkIdsAreRewrittenPerPlatform() {
        let tables: [ScanLinkType: [String: String]] = [
            .expense: ["5": "0E1F2A3B-0000-4000-8000-000000000005"],
            .load: ["L-ROUNDTRIP": "0E1F2A3B-0000-4000-8000-0000000000AA"],
        ]
        XCTAssertEqual(
            BackupScanLinks.translate(type: "expense", id: "5", tables: tables),
            "0E1F2A3B-0000-4000-8000-000000000005"
        )
        XCTAssertEqual(
            BackupScanLinks.translate(type: "load", id: "L-ROUNDTRIP", tables: tables),
            "0E1F2A3B-0000-4000-8000-0000000000AA"
        )
        XCTAssertEqual(
            BackupScanLinks.translate(type: "maintenance", id: "1721653200000", tables: tables),
            "1721653200000"
        )
        XCTAssertNil(BackupScanLinks.translate(type: "expense", id: "6", tables: tables))
        XCTAssertNil(BackupScanLinks.translate(type: "unknown", id: "1", tables: tables))
        XCTAssertNil(BackupScanLinks.translate(type: nil, id: nil, tables: tables))
    }
}
