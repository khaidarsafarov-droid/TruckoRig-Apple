import XCTest
@testable import TruckoRigDomain

/// Manual shop-visit entry: any number of named, priced lines and a total for the visit.
final class MaintenanceVisitItemsTests: XCTestCase {

    private func draft(_ rows: [(String, String)]) -> MaintenanceArchiveDraft {
        MaintenanceArchiveDraft(
            serviceName: "Shop",
            serviceDate: "2026-12-01",
            lines: rows.map { MaintenanceArchiveLineDraft(description: $0.0, amount: $0.1) }
        )
    }

    func testTotalIsTheSumOfEveryLine() {
        let visit = draft([("Oil", "80.50"), ("Filter", "43.12"), ("Wipers", "19.99")])
        XCTAssertEqual(visit.totalCents().cents, 14_361)
        XCTAssertEqual(visit.totalCents().dollars, 143.61, accuracy: 0.001)
    }

    func testTotalHasNoLimitOnTheNumberOfLines() {
        let rows = (1...250).map { ("Item \($0)", "1.10") }
        XCTAssertEqual(draft(rows).totalCents().cents, 250 * 110)
        XCTAssertEqual(draft(rows).toEntries(createdAt: 1).count, 250)
    }

    func testRunningTotalSkipsBlankAndUnreadableLines() {
        let visit = draft([("Oil", "80"), ("", ""), ("Bad", "abc"), ("Neg", "-5")])
        XCTAssertEqual(visit.totalCents().cents, 8_000)
        XCTAssertEqual(draft([]).totalCents(), .zero)
    }

    func testSavedVisitCostEqualsTheDraftTotal() {
        let visit = draft([("Oil", "0.10"), ("Filter", "0.20"), ("Tires", "400")])
        let entries = visit.toEntries(createdAt: 7)
        let saved = MaintenanceVisits.group(entries)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved[0].total, visit.totalCents().dollars, accuracy: 0.0001)
        XCTAssertEqual(saved[0].total, 400.30, accuracy: 0.0001)
    }

    func testEveryLineNeedsAName() {
        XCTAssertEqual(draft([("", "5")]).validationError(), .emptyDescription)
        XCTAssertEqual(draft([("Oil", "")]).validationError(), .invalidAmount)
        XCTAssertNil(draft([("Oil", "5"), ("Tires", "10")]).validationError())
    }

    func testEditingAVisitKeepsItsGroupingStampAndPhotos() {
        let created: Int64 = 1_700_000_000_000
        let stored = [
            MaintenanceArchiveEntry(
                id: "a", serviceName: "Shop", serviceDate: "2026-12-01", description: "Oil",
                amount: MoneyCents(cents: 8_000), photoPath: "receipts/a.jpg\nreceipts/b.jpg", createdAt: created
            ),
            MaintenanceArchiveEntry(
                id: "b", serviceName: "Shop", serviceDate: "2026-12-01", description: "Filter",
                amount: MoneyCents(cents: 4_312), photoPath: "receipts/a.jpg\nreceipts/b.jpg", createdAt: created
            ),
        ]
        var edit = MaintenanceArchiveDraft(visit: MaintenanceVisits.group(stored)[0])
        XCTAssertEqual(edit.lines.map(\.description).sorted(), ["Filter", "Oil"])
        edit.lines.append(MaintenanceArchiveLineDraft(description: "Wipers", amount: "10"))
        edit.lines.removeAll { $0.description == "Filter" }
        let entries = edit.toEntries(createdAt: 999)
        XCTAssertTrue(entries.allSatisfy { $0.createdAt == created })
        let regrouped = MaintenanceVisits.group(entries)
        XCTAssertEqual(regrouped.count, 1)
        XCTAssertEqual(regrouped[0].total, 90, accuracy: 0.001)
        XCTAssertEqual(regrouped[0].photoPaths, ["receipts/a.jpg", "receipts/b.jpg"])
    }

    func testExistingVisitKeepsItsCost() {
        // Rows saved before this change: one single-path photo, no list.
        let old = [
            MaintenanceArchiveEntry(
                id: "1", serviceName: "Old shop", serviceDate: "2026-03-02", description: "Valve",
                amount: MoneyCents(cents: 50_000), photoPath: "receipts/old.jpg", ocrText: "text", createdAt: 5
            ),
            MaintenanceArchiveEntry(
                id: "2", serviceName: "Old shop", serviceDate: "2026-03-02", description: "Filter",
                amount: MoneyCents(cents: 4_312), photoPath: "receipts/old.jpg", ocrText: "text", createdAt: 5
            ),
        ]
        let visits = MaintenanceVisits.group(old)
        XCTAssertEqual(visits.count, 1)
        XCTAssertEqual(visits[0].total, 543.12, accuracy: 0.001)
        XCTAssertEqual(visits[0].photoPaths, ["receipts/old.jpg"])
    }

    func testVisitWithoutAPhotoHasNoPhotoPaths() {
        let visits = MaintenanceVisits.group(draft([("Oil", "5")]).toEntries(createdAt: 1))
        XCTAssertEqual(visits[0].photoPaths, [])
    }
}

final class MaintenancePhotoPathsTests: XCTestCase {

    func testSingleOldPathReadsAsOnePhoto() {
        XCTAssertEqual(MaintenancePhotoPaths.split("receipts/a.jpg"), ["receipts/a.jpg"])
        XCTAssertEqual(MaintenancePhotoPaths.split(nil), [])
        XCTAssertEqual(MaintenancePhotoPaths.split("  "), [])
    }

    func testAddingKeepsOrderAndIgnoresRepeats() {
        var stored: String?
        for name in ["a", "b", "a", "c"] {
            stored = MaintenancePhotoPaths.adding("receipts/\(name).jpg", to: stored)
        }
        XCTAssertEqual(MaintenancePhotoPaths.split(stored), ["receipts/a.jpg", "receipts/b.jpg", "receipts/c.jpg"])
    }

    func testRemovingOnePhotoLeavesTheOthersAndEmptyBecomesNil() {
        let stored = MaintenancePhotoPaths.join(["receipts/a.jpg", "receipts/b.jpg"])
        let afterOne = MaintenancePhotoPaths.removing("receipts/a.jpg", from: stored)
        XCTAssertEqual(MaintenancePhotoPaths.split(afterOne), ["receipts/b.jpg"])
        XCTAssertNil(MaintenancePhotoPaths.removing("receipts/b.jpg", from: afterOne))
        XCTAssertNil(MaintenancePhotoPaths.join([]))
    }

    func testListSurvivesTheBackupFileRoundTrip() throws {
        let paths = MaintenancePhotoPaths.join(["receipts/a.jpg", "receipts/b.jpg"])
        let backup = BackupData(
            maintenanceArchive: [
                BackupMaintenanceArchive(id: 1, serviceDate: "2026-12-01", amount: 12.5, photoPath: paths),
            ]
        )
        let json = BackupDataCodec.encode(backup)
        let decoded = try BackupDataCodec.decode(json)
        XCTAssertEqual(
            MaintenancePhotoPaths.split(decoded.maintenanceArchive[0].photoPath),
            ["receipts/a.jpg", "receipts/b.jpg"]
        )
        XCTAssertEqual(decoded.maintenanceArchive[0].amount, 12.5)
    }

    func testOldBackupWithOneReceiptAndOcrTextStillDecodes() throws {
        let archive = #"{"id":8,"serviceName":"Oil","serviceDate":"2025-12-01","description":"full synthetic","#
            + #""amount":89.0,"photoPath":"receipts/oil.jpg","ocrText":"TOTAL 89.00","createdAt":3}"#
        let json = #"{"schemaVersion":2,"version":2,"exportedAt":1,"loads":[],"paychecks":[],"diesel":[],"#
            + #""maintenanceTasks":[],"maintenanceArchive":["# + archive + "]}"
        let decoded = try BackupDataCodec.decode(json)
        XCTAssertEqual(decoded.maintenanceArchive[0].amount, 89)
        XCTAssertEqual(MaintenancePhotoPaths.split(decoded.maintenanceArchive[0].photoPath), ["receipts/oil.jpg"])
        XCTAssertEqual(decoded.maintenanceArchive[0].ocrText, "TOTAL 89.00")
    }
}

final class MaintenanceZeroLineTests: XCTestCase {
    func testFreeLineSurvivesAnEditRoundTrip() {
        let entry = MaintenanceArchiveEntry(
            id: "z", serviceName: "Shop", serviceDate: "2026-12-01", description: "Courtesy check",
            amount: .zero, createdAt: 9
        )
        let edit = MaintenanceArchiveDraft(visit: MaintenanceVisits.group([entry])[0])
        XCTAssertNil(edit.validationError())
        XCTAssertEqual(edit.toEntries(createdAt: 1).first?.amount, .zero)
    }
}
