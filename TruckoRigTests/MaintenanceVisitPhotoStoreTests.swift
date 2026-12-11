import XCTest
@testable import TruckoRig

/// Shop-visit lines and photos in the encrypted journal.
final class MaintenanceVisitPhotoStoreTests: XCTestCase {

    private func entry(_ id: String, _ cents: Int64, photos: String? = nil) -> MaintenanceArchiveEntry {
        MaintenanceArchiveEntry(
            id: id, serviceName: "Shop", serviceDate: "2026-12-01", description: "Item \(id)",
            amount: MoneyCents(cents: cents), photoPath: photos, createdAt: 42
        )
    }

    private func stored(_ database: AppDatabase) throws -> [MaintenanceArchiveEntry] {
        try database.fetchGraph().maintenanceArchive
    }

    func testEditedVisitReplacesItsLinesAndKeepsTheTotalInSync() throws {
        let database = try AppDatabase.ephemeral()
        try database.save(entry("a", 8_000))
        try database.save(entry("b", 4_312))
        try database.save(entry("other", 999))

        try database.replaceArchives(ids: ["a", "b"], with: [entry("c", 8_000), entry("d", 100), entry("e", 250)])

        let visits = MaintenanceVisits.group(try stored(database))
        XCTAssertEqual(visits.count, 1)
        XCTAssertEqual(visits[0].lines.count, 4)
        XCTAssertEqual(visits[0].total, 93.49, accuracy: 0.001)
    }

    func testPhotosAreAddedToEveryLineAndRemovedOneByOne() throws {
        let database = try AppDatabase.ephemeral()
        try database.save(entry("a", 100))
        try database.save(entry("b", 200))

        _ = try database.updateArchivePhotos(ids: ["a", "b"]) { $0 + ["receipts/one.jpg"] }
        _ = try database.updateArchivePhotos(ids: ["a", "b"]) { $0 + ["receipts/two.jpg"] }
        var visit = try XCTUnwrap(MaintenanceVisits.group(try stored(database)).first)
        XCTAssertEqual(visit.photoPaths, ["receipts/one.jpg", "receipts/two.jpg"])

        let unused = try database.updateArchivePhotos(ids: ["a", "b"]) { $0.filter { $0 != "receipts/one.jpg" } }
        XCTAssertEqual(unused, ["receipts/one.jpg"])
        visit = try XCTUnwrap(MaintenanceVisits.group(try stored(database)).first)
        XCTAssertEqual(visit.photoPaths, ["receipts/two.jpg"])
    }

    func testDeletingAVisitReturnsEveryPhotoNoOtherVisitUses() throws {
        let database = try AppDatabase.ephemeral()
        try database.save(entry("a", 100, photos: "receipts/one.jpg\nreceipts/two.jpg"))
        try database.save(entry("b", 200, photos: "receipts/one.jpg\nreceipts/two.jpg"))
        var other = entry("x", 300, photos: "receipts/two.jpg")
        other.createdAt = 77
        try database.save(other)

        let unused = try database.deleteArchives(ids: ["a", "b"])

        XCTAssertEqual(unused, ["receipts/one.jpg"])
        XCTAssertEqual(try stored(database).map(\.id), ["x"])
    }

    func testPhotoFilesAreCopiedIntoTheAppFolderAndRemoved() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let media = MediaStore(scope: AccountScope.user("maintenance-photos"), root: root)

        let path = try media.writeReceipt(data: Data([0xFF, 0xD8, 0xFF, 0xD9]), fileName: "maintenance_test.jpg")
        XCTAssertNotNil(media.receiptFile(relativePath: path))

        media.deleteReceipt(relativePath: path)
        XCTAssertNil(media.receiptFile(relativePath: path))
    }
}
