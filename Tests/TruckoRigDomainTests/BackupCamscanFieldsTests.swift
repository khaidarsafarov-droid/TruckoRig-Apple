import Foundation
import XCTest
@testable import TruckoRigDomain

/// Camera/Scan backup keys (Android Room 51): diesel receipt and printed numbers, load pickup date
/// and rate confirmation. All optional: an old file reads them as absent and writes none back.
final class BackupCamscanFieldsTests: XCTestCase {
    private let androidJSON = """
    {"schemaVersion":2,"version":2,"exportedAt":1,"accountId":"acc",
    "loads":[{"id":"L1","tripId":"T1","date":"2026-12-02","pickupDate":"2026-12-01",
    "rateConFileName":"ratecon_L1.pdf"}],"paychecks":[],
    "diesel":[{"id":7,"totalAmount":{"cents":41250},"gallons":120.5,"addedAt":5,
    "receiptFileName":"fuel_7.jpg","printedTotalCents":41200,"printedPricePerGallonMills":3419}],
    "maintenanceTasks":[],"maintenanceArchive":[]}
    """

    private let oldJSON = """
    {"schemaVersion":2,"version":2,"exportedAt":1,"accountId":"acc",
    "loads":[{"id":"L1","tripId":"T1","date":"2026-12-02"}],"paychecks":[],
    "diesel":[{"id":7,"totalAmount":{"cents":41250},"gallons":120.5,"addedAt":5}],
    "maintenanceTasks":[],"maintenanceArchive":[]}
    """

    func testDecodesAndroidFields() throws {
        let backup = try BackupDataCodec.decode(androidJSON)
        let load = try XCTUnwrap(backup.loads.first)
        XCTAssertEqual(load.pickupDate, "2026-12-01")
        XCTAssertEqual(load.rateConFileName, "ratecon_L1.pdf")
        let fill = try XCTUnwrap(backup.diesel.first)
        XCTAssertEqual(fill.receiptFileName, "fuel_7.jpg")
        XCTAssertEqual(fill.printedTotalCents, 41_200)
        XCTAssertEqual(fill.printedPricePerGallonMills, 3_419)
    }

    func testRoundTripKeepsFields() throws {
        let backup = try BackupDataCodec.decode(androidJSON)
        let json = BackupDataCodec.encode(backup)
        XCTAssertTrue(json.contains("\"printedPricePerGallonMills\":3419"))
        XCTAssertTrue(json.contains("\"pickupDate\":\"2026-12-01\""))
        let again = try BackupDataCodec.decode(json)
        XCTAssertEqual(again.loads, backup.loads)
        XCTAssertEqual(again.diesel, backup.diesel)
    }

    func testOldFileReadsNilAndWritesNoNewKeys() throws {
        let backup = try BackupDataCodec.decode(oldJSON)
        XCTAssertNil(backup.loads.first?.pickupDate)
        XCTAssertNil(backup.loads.first?.rateConFileName)
        XCTAssertNil(backup.diesel.first?.receiptFileName)
        XCTAssertNil(backup.diesel.first?.printedTotalCents)
        XCTAssertNil(backup.diesel.first?.printedPricePerGallonMills)
        let json = BackupDataCodec.encode(backup)
        let keys = [
            "pickupDate", "rateConFileName", "receiptFileName", "printedTotalCents", "printedPricePerGallonMills",
        ]
        for key in keys {
            XCTAssertFalse(json.contains(key), key)
        }
    }

    func testMalformedPickupDateReadsAsAbsent() throws {
        let json = androidJSON.replacingOccurrences(of: "2026-12-01", with: "tomorrow")
        XCTAssertNil(try BackupDataCodec.decode(json).loads.first?.pickupDate)
    }

    /// GB-138 1.12: Android Room 52 booking keys, same names and rules (trimmed, 80 chars, blank = absent).
    func testBookingFieldsRoundTripWithAndroidKeys() throws {
        let json = """
        {"schemaVersion":2,"version":2,"exportedAt":1,"loads":[{"id":"L1","tripId":"T1","date":"2026-07-20",
        "totalRate":100.0,"totalMiles":10.0,"pointA":"","pointB":"","puCount":0,"delCount":0,"weekNumber":1,
        "year":2026,"rawMessage":"","parsedAt":0,"updatedAt":0,"broker":"  CH Robinson ",
        "pickupWindow":"08:00-12:00","deliveryWindow":"   "}],"paychecks":[],"diesel":[]}
        """
        let load = try XCTUnwrap(try BackupDataCodec.decode(json).loads.first)
        XCTAssertEqual(load.broker, "CH Robinson")
        XCTAssertEqual(load.pickupWindow, "08:00-12:00")
        XCTAssertNil(load.deliveryWindow)
        let again = BackupDataCodec.encode(BackupData(exportedAt: 1, loads: [load]))
        XCTAssertTrue(again.contains(#""rateConFileName""#) == false)
        XCTAssertTrue(again.contains(#""broker":"CH Robinson","pickupWindow":"08:00-12:00""#))
        XCTAssertFalse(again.contains("deliveryWindow"))
        XCTAssertEqual(LoadBooking.clean(String(repeating: "x", count: 100))?.count, LoadBooking.maxLength)
        XCTAssertEqual(
            LoadBooking.windowValue(TimeWindowText(date: nil, start: "08:00", end: "16:00")), "08:00-16:00"
        )
    }
}
