import Foundation
import GRDB

/// GB-138 2.7 document tags: `photo.docTag` and `scan.docTag` (nullable text, `LoadDocTag` raw values).
/// Additive: existing rows read as untagged. Android adds the same column in its next Room step.
extension AppDatabase {
    static let docTagMigration = "v16_doc_tags"

    /// Idempotent: a column that is already there is skipped.
    static func addDocTagColumns(_ db: Database) throws {
        for table in ["photo", "scan"] where try !db.columns(in: table).contains(where: { $0.name == "docTag" }) {
            try db.alter(table: table) { alteration in
                alteration.add(column: "docTag", .text)
            }
        }
    }
}
