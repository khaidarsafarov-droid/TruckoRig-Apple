import Foundation
import GRDB

/// Schema checks for tests: a store stopped at an older migration, raw rows written the way that
/// version wrote them, then the remaining steps. Nothing in the app calls these.
extension AppDatabase {
    static func ephemeral(stoppingAt migration: String) throws -> (AppDatabase, SchemaProbe) {
        let probe = SchemaProbe(queue: try DatabaseQueue())
        try makeMigrator().migrate(probe.queue, upTo: migration)
        return (AppDatabase(probeQueue: probe.queue), probe)
    }
}

/// Raw access to a test store. Values are plain Swift numbers, strings or `nil`.
struct SchemaProbe {
    fileprivate let queue: DatabaseQueue

    func execute(_ sql: String, _ values: [Any?] = []) throws {
        let arguments: [(any DatabaseValueConvertible)?] = values.map { $0 as? any DatabaseValueConvertible }
        try queue.write { db in try AppDatabase.execute(db, sql, arguments) }
    }

    func migrateRemaining() throws {
        try AppDatabase.makeMigrator().migrate(queue)
    }

    func appliedMigrations() throws -> [String] {
        try queue.read { db in try AppDatabase.makeMigrator().appliedMigrations(db) }
    }

    func columns(of table: String) throws -> [String] {
        try queue.read { db in try db.columns(in: table).map(\.name) }
    }

    func paychecks() throws -> [Paycheck] {
        try queue.read { db in try AppDatabase.fetchPaychecks(db) }
    }

    func expenses() throws -> [MiscExpense] {
        try queue.read { db in try AppDatabase.fetchExpenses(db) }
    }

    /// Raw stored home states, by profile id (GB-138 4.3 migration test).
    func homeStates() throws -> [String: String?] {
        try queue.read { db in
            var result: [String: String?] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT id, homeState FROM profile") {
                let id: String = row["id"]
                let state: String? = row["homeState"]
                result[id] = .some(state)
            }
            return result
        }
    }

    func rowCount(of table: String) throws -> Int {
        try queue.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0 }
    }

    func save(_ fill: Diesel) throws {
        try queue.write { db in try AppDatabase.upsert(db, fill) }
    }

    /// Runs the Camera/Scan step again on a store that already has it.
    func rerunCamscanStep() throws {
        try queue.write { db in try AppDatabase.addCamscanColumns(db) }
    }

    func diesel() throws -> [Diesel] {
        try queue.read { db in try AppDatabase.fetchDiesel(db) }
    }
}
