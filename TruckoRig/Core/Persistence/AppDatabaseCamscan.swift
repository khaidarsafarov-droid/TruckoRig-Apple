import Foundation
import GRDB

/// Camera/Scan columns (Android Room MIGRATION_50_51). Additive and nullable: existing rows keep
/// every value and read the new columns as absent, so nothing is rewritten except the one backfill
/// below, which only fills a column that was empty.
///
/// - `diesel.printedTotalCents`, `diesel.printedPricePerGallonMills`: numbers printed on the receipt.
///   (`diesel.receiptFileName` already exists from v4.)
/// - `load.pickupDate` (`yyyy-MM-dd`), `load.rateConFileName`.
/// - `scan.linkedEntityType`, `scan.linkedEntityId` and an index on the pair.
extension AppDatabase {
    static let camscanLinksMigration = "v14_camscan_links"
    /// Booking details on a load (Android Room MIGRATION_51_52, GB-138 1.12): nullable text only.
    static let loadBookingMigration = "v15_load_booking"

    static func addLoadBookingColumns(_ db: Database) throws {
        try addColumnIfMissing(db, table: "load", column: "broker", type: .text)
        try addColumnIfMissing(db, table: "load", column: "pickupWindow", type: .text)
        try addColumnIfMissing(db, table: "load", column: "deliveryWindow", type: .text)
    }

    /// Idempotent: a column that is already there is skipped, so a half-applied or re-run step is safe.
    static func addCamscanColumns(_ db: Database) throws {
        try addColumnIfMissing(db, table: "diesel", column: "printedTotalCents", type: .integer)
        try addColumnIfMissing(db, table: "diesel", column: "printedPricePerGallonMills", type: .integer)
        try addColumnIfMissing(db, table: "load", column: "pickupDate", type: .text)
        try addColumnIfMissing(db, table: "load", column: "rateConFileName", type: .text)
        try addColumnIfMissing(db, table: "scan", column: "linkedEntityType", type: .text)
        try addColumnIfMissing(db, table: "scan", column: "linkedEntityId", type: .text)
        try db.create(
            index: "index_scan_linkedEntityType_linkedEntityId",
            on: "scan",
            columns: ["linkedEntityType", "linkedEntityId"],
            ifNotExists: true
        )
        try backfillDieselReceiptNames(db)
    }

    /// A fill imported from a receipt photo or PDF keeps that file as its receipt. Spreadsheet
    /// imports stay empty, and a receipt name that is already set is never overwritten.
    static func backfillDieselReceiptNames(_ db: Database) throws {
        let extensions = ["jpg", "jpeg", "png", "webp", "heic", "pdf"]
        let match = extensions.map { "LOWER(sourceFileName) LIKE '%.\($0)'" }.joined(separator: " OR ")
        try db.execute(sql: """
        UPDATE diesel SET receiptFileName = sourceFileName
        WHERE receiptFileName IS NULL AND sourceFileName IS NOT NULL AND (\(match))
        """)
    }

    private static func addColumnIfMissing(
        _ db: Database,
        table: String,
        column: String,
        type: Database.ColumnType
    ) throws {
        guard try !db.columns(in: table).contains(where: { $0.name == column }) else { return }
        try db.alter(table: table) { alteration in
            alteration.add(column: column, type)
        }
    }
}
