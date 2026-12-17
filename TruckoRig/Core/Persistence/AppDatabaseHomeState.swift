import Foundation
import GRDB

/// GB-138 4.3: home state is a US state or DC code ("PA"), the same on Android. A stored value that
/// is a valid code once trimmed and uppercased is kept in that form; anything else (a country name,
/// a full state name typed by hand, free text) is cleared so both phones read the same field.
extension AppDatabase {
    static let homeStateCodesMigration = "v17_home_state_codes"

    static func normalizeHomeStates(_ db: Database) throws {
        let rows = try Row.fetchAll(db, sql: "SELECT id, homeState FROM profile WHERE homeState IS NOT NULL")
        for row in rows {
            let id: String = row["id"]
            let raw: String? = row["homeState"]
            let code = USStates.homeStateCode(raw)
            guard code != raw else { continue }
            try db.execute(sql: "UPDATE profile SET homeState = ? WHERE id = ?", arguments: [code, id])
        }
    }
}
