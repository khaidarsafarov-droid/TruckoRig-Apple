import XCTest
@testable import TruckoRig

/// GB-138 2.7 v16: nullable docTag on photo and scan, existing rows kept and read as untagged.
@MainActor
final class DocTagMigrationTests: XCTestCase {
    func testV16AddsDocTagAndKeepsRows() throws {
        let (_, probe) = try AppDatabase.ephemeral(stoppingAt: AppDatabase.camscanLinksMigration)
        try probe.execute(
            "INSERT INTO scan (id, fileName, timestamp) VALUES (?, ?, 1000.0)",
            [UUID().uuidString, "scan.pdf"]
        )
        XCTAssertFalse(try probe.columns(of: "scan").contains("docTag"))

        try probe.migrateRemaining()

        XCTAssertTrue(try probe.appliedMigrations().contains(AppDatabase.docTagMigration))
        XCTAssertTrue(try probe.columns(of: "scan").contains("docTag"))
        XCTAssertTrue(try probe.columns(of: "photo").contains("docTag"))
        XCTAssertEqual(try probe.rowCount(of: "scan"), 1)
    }
}
