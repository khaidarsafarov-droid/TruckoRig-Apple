import Foundation
import GRDB

/// Tables a journal write can invalidate. A reload reads these and leaves the rest alone.
struct JournalTables: OptionSet, Sendable, Equatable {
    let rawValue: UInt

    static let loads = JournalTables(rawValue: 1 << 0)
    static let paychecks = JournalTables(rawValue: 1 << 1)
    static let diesel = JournalTables(rawValue: 1 << 2)
    static let maintenance = JournalTables(rawValue: 1 << 3)
    static let photos = JournalTables(rawValue: 1 << 4)
    static let scans = JournalTables(rawValue: 1 << 5)
    static let profile = JournalTables(rawValue: 1 << 6)
    static let expenses = JournalTables(rawValue: 1 << 7)
    static let perDiem = JournalTables(rawValue: 1 << 8)
    /// Tax profile and recorded 1040-ES payments.
    static let tax = JournalTables(rawValue: 1 << 9)

    static let all: JournalTables = [
        .loads, .paychecks, .diesel, .maintenance, .photos, .scans, .profile, .expenses, .perDiem, .tax,
    ]
}

/// Coalesces save notifications so an import reloads the journal once.
final class JournalSaveNotifier {
    var deliver: ((JournalTables) -> Void)?
    private var depth = 0
    private var pending: JournalTables = []

    init(deliver: ((JournalTables) -> Void)? = nil) {
        self.deliver = deliver
    }

    func saved(_ tables: JournalTables) {
        guard !tables.isEmpty else { return }
        if depth > 0 {
            pending.formUnion(tables)
        } else {
            deliver?(tables)
        }
    }

    func batch(_ work: () throws -> Void) rethrows {
        depth += 1
        defer {
            depth -= 1
            if depth == 0 {
                let tables = pending
                pending = []
                if !tables.isEmpty { deliver?(tables) }
            }
        }
        try work()
    }
}

/// Encrypted on-device journal.
///
/// SQLCipher (via the GRDB + SQLCipher package) encrypts the file with a 256-bit passphrase.
/// The passphrase lives in the Keychain, not next to the file. SwiftData could not do this:
/// its store is plaintext SQLite plus Data Protection, which is not the Android SQLCipher model
/// and blocks a locked-device reader.
final class AppDatabase {
    static let legacyImportKey = "swiftDataImport"

    private let queue: DatabaseQueue
    /// Last committed journal write, for iCloud freshness and the restore warning (GB-138 5.4).
    private var mutations: JournalMutationObserver?

    private init(queue: DatabaseQueue) {
        self.queue = queue
    }

    /// Any committed change counts: tax payments and deletions included, which leave no row stamp.
    var lastMutationMillis: Int64 {
        mutations?.lastCommitMillis ?? 0
    }

    /// A restore replaces the journal with the file's copy: those writes are not newer local data.
    func withoutMutationStamp<T>(_ work: () throws -> T) rethrows -> T {
        mutations?.suspended = true
        defer {
            mutations?.suspended = false
            mutations?.clear()
        }
        return try work()
    }

    /// Internal bookkeeping (alert-sent markers) is not new journal data: no stamp, so it does not
    /// make iCloud upload again.
    func bookkeeping<T>(_ work: () throws -> T) rethrows -> T {
        let wasSuspended = mutations?.suspended ?? false
        mutations?.suspended = true
        defer { mutations?.suspended = wasSuspended }
        return try work()
    }

    private func installMutationObserver(key: String) {
        let observer = JournalMutationObserver(defaultsKey: key)
        queue.add(transactionObserver: observer, extent: .databaseLifetime)
        mutations = observer
    }

    /// Schema tests only (`AppDatabaseSchemaChecks`): wraps a queue that is already migrated.
    convenience init(probeQueue: DatabaseQueue) {
        self.init(queue: probeQueue)
    }

    static func open(at url: URL, passphrase: Data) throws -> AppDatabase {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let queue = try DatabaseQueue(path: url.path, configuration: configuration(passphrase: passphrase))
        let database = AppDatabase(queue: queue)
        try database.migrate()
        database.installMutationObserver(key: "JournalMutationMillis_" + url.standardizedFileURL.path)
        return database
    }

    /// In-memory store for previews. Still keyed, so the code path matches the on-disk database.
    static func ephemeral() throws -> AppDatabase {
        let queue = try DatabaseQueue(configuration: configuration(passphrase: Data(repeating: 0x5A, count: 32)))
        let database = AppDatabase(queue: queue)
        try database.migrate()
        return database
    }

    private static func configuration(passphrase: Data) -> Configuration {
        var config = Configuration()
        config.foreignKeysEnabled = true
        let key = Data(passphrase)
        config.prepareDatabase { db in
            try db.usePassphrase(key)
        }
        return config
    }

    /// Folds the write-ahead log into the encrypted file.
    ///
    /// This cannot run inside a transaction: SQLite returns `SQLITE_LOCKED` for
    /// `wal_checkpoint` while one is open, and `DatabaseQueue.write` opens one.
    func checkpoint() throws {
        try queue.inDatabase { db in
            try db.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
        }
    }

    // MARK: - Schema

    static let paycheckSettlementMigration = "v11_paycheck_settlement"
    static let expensesReportsMigration = "v12_expenses_reports"

    private func migrate() throws {
        try Self.makeMigrator().migrate(queue)
    }

    /// Every schema step in order. Internal so tests can stop at an older version.
    static func makeMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try Self.createSchema(db)
        }
        // Android PhotoEntity / ScanEntity columns that the first schema did not store.
        migrator.registerMigration("v2-media-fields") { db in
            try db.alter(table: "photo") { table in
                table.add(column: "filePath", .text)
                table.add(column: "city", .text).notNull().defaults(to: "")
                table.add(column: "state", .text).notNull().defaults(to: "")
                table.add(column: "zipCode", .text).notNull().defaults(to: "")
            }
            try db.alter(table: "scan") { table in
                table.add(column: "filePath", .text)
                table.add(column: "fileSizeBytes", .integer).notNull().defaults(to: 0)
                table.add(column: "pageCount", .integer).notNull().defaults(to: 1)
                table.add(column: "category", .text).notNull().defaults(to: "OTHER")
            }
        }
        // Android maintenance_tasks / maintenance_archive. The stage-1 stub table is copied once.
        migrator.registerMigration("v3-maintenance") { db in
            try db.create(table: "maintenance_task") { table in
                table.primaryKey("id", .text)
                table.column("title", .text).notNull()
                table.column("startDate", .text).notNull()
                table.column("reminderType", .text).notNull()
                table.column("intervalMiles", .double)
                table.column("odometerAtStart", .double)
                table.column("dueDate", .text)
                table.column("isCompleted", .integer).notNull()
                table.column("completedAt", .integer)
                table.column("notifiedAt", .integer)
                table.column("createdAt", .integer).notNull()
                table.column("updatedAt", .integer).notNull()
            }
            try db.create(table: "maintenance_archive") { table in
                table.primaryKey("id", .text)
                table.column("serviceName", .text).notNull().defaults(to: "")
                table.column("serviceDate", .text).notNull()
                table.column("description", .text).notNull()
                table.column("amountCents", .integer).notNull()
                table.column("photoPath", .text)
                table.column("ocrText", .text)
                table.column("createdAt", .integer).notNull()
            }
            try Self.copyStubMaintenance(db)
        }
        migrator.registerMigration("v4_receipts_tax_expenses") { db in
            try db.alter(table: "diesel") { table in
                table.add(column: "discountPricePerGallon", .double)
                table.add(column: "rawText", .text)
                table.add(column: "receiptFileName", .text)
                table.add(column: "sourceFileName", .text)
            }
            try db.alter(table: "paycheck") { table in
                table.add(column: "grossAmount", .double)
                table.add(column: "driverName", .text)
                table.add(column: "rawText", .text)
                table.add(column: "sourceFileName", .text)
            }
            try db.alter(table: "profile") { table in
                table.add(column: "role", .text)
            }
            try db.create(table: "misc_expense") { table in
                table.primaryKey("id", .text)
                table.column("amount", .double).notNull()
                table.column("expenseDescription", .text).notNull()
                table.column("date", .double).notNull()
                table.column("receiptFileName", .text)
                table.column("updatedAt", .double).notNull()
            }
            try db.create(table: "per_diem_override") { table in
                table.primaryKey("isoDate", .text)
                table.column("included", .integer).notNull()
            }
        }
        migrator.registerMigration("v5_load_profile_parity") { db in
            try db.alter(table: "load") { table in
                table.add(column: "disputeApplyToLoad", .integer).notNull().defaults(to: 0)
                table.add(column: "disputeAmountApplied", .integer).notNull().defaults(to: 0)
                table.add(column: "equipmentType", .text)
                table.add(column: "deadheadMiles", .double).notNull().defaults(to: 0)
            }
            try db.alter(table: "profile") { table in
                table.add(column: "cdlNumber", .text)
                table.add(column: "experienceYears", .integer)
                table.add(column: "phoneNumber", .text)
                table.add(column: "telegramUsername", .text)
                table.add(column: "avatarFileName", .text)
            }
        }
        migrator.registerMigration("v6_profile_name_only") { db in
            // Copy the columns the app still uses, then drop the old table. Existing names and
            // truck fields stay. Role, carrier, CDL, experience, phone, Telegram and the photo
            // file name are left behind.
            try db.execute(sql: """
                CREATE TABLE profile_name_only (
                    id TEXT PRIMARY KEY NOT NULL,
                    name TEXT,
                    truckModel TEXT,
                    truckYear INTEGER,
                    licensePlate TEXT,
                    homeState TEXT,
                    preferredLanguage TEXT NOT NULL,
                    weeklyGoal DOUBLE NOT NULL,
                    updatedAt DOUBLE NOT NULL
                )
                """)
            try db.execute(sql: """
                INSERT INTO profile_name_only (
                    id, name, truckModel, truckYear, licensePlate, homeState,
                    preferredLanguage, weeklyGoal, updatedAt
                )
                SELECT
                    id, name, truckModel, truckYear, licensePlate, homeState,
                    preferredLanguage, weeklyGoal, updatedAt
                FROM profile
                """)
            try db.execute(sql: "DROP TABLE profile")
            try db.execute(sql: "ALTER TABLE profile_name_only RENAME TO profile")
        }
        migrator.registerMigration("v7_load_cancellation") { db in
            // Additive only: existing loads read as active (isCancelled = 0, no originals).
            try db.alter(table: "load") { table in
                table.add(column: "isCancelled", .integer).notNull().defaults(to: 0)
                table.add(column: "cancelledAt", .double)
                table.add(column: "originalRate", .double)
                table.add(column: "originalMiles", .double)
            }
        }
        migrator.registerMigration("v8_profile_truck") { db in
            try db.alter(table: "profile") { table in
                table.add(column: "truckType", .text)
                table.add(column: "experienceYears", .integer)
            }
        }
        migrator.registerMigration("v9_maintenance_redesign") { db in
            // Additive only. Old rows read as: no day repeat, no visit odometer, category "other".
            try db.alter(table: "maintenance_task") { table in
                table.add(column: "repeatIntervalDays", .integer)
            }
            try db.alter(table: "maintenance_archive") { table in
                table.add(column: "odometer", .integer)
                table.add(column: "category", .text).notNull().defaults(to: MaintenanceCategory.other.rawValue)
            }
            try Self.deriveRepeatIntervals(db)
        }
        migrator.registerMigration("v10_maintenance_snooze_miles") { db in
            // Android `snoozeMiles`: extra miles a snooze put on the mileage target. Old rows read 0.
            try db.alter(table: "maintenance_task") { table in
                table.add(column: "snoozeMiles", .integer).notNull().defaults(to: 0)
            }
        }
        // Paycheck redesign: settlement fields the statement parser reads. Additive, all nullable;
        // existing rows keep their pay date (`date`) and read the new fields as absent.
        migrator.registerMigration(Self.paycheckSettlementMigration) { db in
            try db.alter(table: "paycheck") { table in
                table.add(column: "deductions", .double)
                table.add(column: "miles", .double)
                table.add(column: "settlementDate", .double)
            }
        }
        // Expenses + My numbers redesign. Additive: old `amount`/`date` columns stay, unread.
        // Cents = round_half_away(dollars x 100); dates = local date of the stored instant in the
        // device zone at upgrade time; createdAt = updatedAt (the old rows never stored one).
        migrator.registerMigration(Self.expensesReportsMigration) { db in
            try db.alter(table: "misc_expense") { table in
                table.add(column: "amountCents", .integer).notNull().defaults(to: 0)
                table.add(column: "dateISO", .text).notNull().defaults(to: "")
                table.add(column: "createdAt", .double)
                table.add(column: "category", .text).notNull().defaults(to: ExpenseCategory.other.rawValue)
                table.add(column: "reimbStatus", .text).notNull().defaults(to: ReimbursementStatus.none.rawValue)
                table.add(column: "loadId", .text)
            }
            try db.alter(table: "diesel") { table in
                table.add(column: "fillDateISO", .text).notNull().defaults(to: "")
            }
            try Self.backfillExpensesReports(db, zone: .current)
            try db.create(index: "diesel_fillDateISO", on: "diesel", columns: ["fillDateISO"], ifNotExists: true)
        }
        // Taxes stage 2: tax profile + 1040-ES payments (Android Room MIGRATION_49_50).
        migrator.registerMigration(Self.taxProfileMigration) { db in
            try Self.createTaxTables(db)
        }
        // Camera/Scan: receipt numbers, pickup date, rate confirmation and scan links (Android MIGRATION_50_51).
        migrator.registerMigration(Self.camscanLinksMigration) { db in
            try Self.addCamscanColumns(db)
        }
        migrator.registerMigration(Self.loadBookingMigration) { db in
            try Self.addLoadBookingColumns(db)
        }
        // GB-138 2.7 document tags on photos and scans.
        migrator.registerMigration(Self.docTagMigration) { db in
            try Self.addDocTagColumns(db)
        }
        // GB-138 4.3: home state is a US code or nothing (Android does the same).
        migrator.registerMigration(Self.homeStateCodesMigration) { db in
            try Self.normalizeHomeStates(db)
        }
        return migrator
    }

    /// v12 backfill. Internal so the migration test can pin a zone.
    static func backfillExpensesReports(_ db: Database, zone: TimeZone) throws {
        let expenses = try Row.fetchAll(
            db,
            sql: "SELECT id, amount, date, updatedAt, receiptFileName FROM misc_expense"
        )
        for row in expenses {
            let id: String = row["id"]
            let dollars: Double = row["amount"] ?? 0
            let seconds: Double = row["date"] ?? 0
            let updated: Double = row["updatedAt"] ?? seconds
            // Receipts are stored by bare file name from v12 on (Android does the same).
            let storedReceipt: String? = row["receiptFileName"]
            let receipt = ExpenseRecordRules.receiptName(storedReceipt)
            try db.execute(
                sql: """
                UPDATE misc_expense SET amountCents = ?, dateISO = ?, createdAt = ?, receiptFileName = ?
                WHERE id = ?
                """,
                arguments: [
                    LegacyExpenseMigration.cents(fromDollars: dollars),
                    LegacyExpenseMigration.localDate(epochSeconds: seconds, zone: zone),
                    updated,
                    receipt,
                    id,
                ]
            )
        }
        let fills = try Row.fetchAll(db, sql: "SELECT id, date FROM diesel")
        for row in fills {
            let id: String = row["id"]
            let seconds: Double = row["date"] ?? 0
            try db.execute(
                sql: "UPDATE diesel SET fillDateISO = ? WHERE id = ?",
                arguments: [LegacyExpenseMigration.localDate(epochSeconds: seconds, zone: zone), id]
            )
        }
    }

    // MARK: - Reads

    /// One trip, by its natural key. Stops, penalties, photos, and scans for that row only.
    ///
    /// The duplicate check before an insert uses this. It must not read the rest of the journal.
    /// The newest scan row with this bare file name (a Scanner scan handed to Add Load), or nil.
    func scan(fileName: String) throws -> Scan? {
        try queue.read { db in
            try Row.fetchOne(
                db,
                sql: "SELECT * FROM scan WHERE fileName = ? ORDER BY timestamp DESC LIMIT 1",
                arguments: [fileName]
            ).map(Self.scan(from:))
        }
    }

    func load(tripId: String) throws -> Load? {
        let normalized = TripID.normalize(tripId)
        return try queue.read { db in
            guard let row = try Row.fetchOne(
                db,
                sql: "SELECT * FROM load WHERE tripId = ?",
                arguments: [normalized]
            ) else { return nil }
            return try Self.assemble(load: row, db)
        }
    }

    func loads() throws -> [Load] {
        try fetchSlice(.loads).loads
    }

    struct TableCounts: Equatable {
        var loads = 0
        var paychecks = 0
        var diesel = 0
        var maintenance = 0
        var maintenanceArchive = 0
        var photos = 0
        var scans = 0
        var profiles = 0

        func matches(_ journal: LegacyJournal) -> Bool {
            loads == journal.loads.count
                && paychecks == journal.paychecks.count
                && diesel == journal.diesel.count
                && maintenance == journal.maintenance.count
                && maintenanceArchive == journal.maintenanceArchive.count
                && photos == journal.photos.count
                && scans == journal.scans.count
                && profiles == (journal.profile == nil ? 0 : 1)
        }
    }

    func tableCounts() throws -> TableCounts {
        try queue.read { db in
            func count(_ table: String) throws -> Int {
                try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0
            }
            return TableCounts(
                loads: try count("load"),
                paychecks: try count("paycheck"),
                diesel: try count("diesel"),
                maintenance: try count("maintenance_task"),
                maintenanceArchive: try count("maintenance_archive"),
                photos: try count("photo"),
                scans: try count("scan"),
                profiles: try count("profile")
            )
        }
    }

    func fetchSlice(_ tables: JournalTables) throws -> StoredGraph {
        try queue.read { db in
            try Self.fetchSlice(tables, db)
        }
    }

    func fetchGraph() throws -> StoredGraph {
        try fetchSlice(.all)
    }

    func legacyImportIsDone() throws -> Bool {
        try queue.read { db in
            let value = try String.fetchOne(
                db,
                sql: "SELECT value FROM meta WHERE key = ?",
                arguments: [Self.legacyImportKey]
            )
            return value == "done"
        }
    }

    // MARK: - Writes

    func save(_ load: Load) throws {
        try queue.write { db in
            try Self.upsert(load, db)
        }
    }

    /// Deletes the load and its photo and scan rows. Files are removed by the caller.
    ///
    /// Android `deletePhotosForLoad` / `deleteScansForLoad` drop the rows and the files together.
    /// Foreign keys would only null the link, which would leave the paperwork behind.
    func delete(_ load: Load) throws -> RemovedMedia {
        try queue.write { db in
            let loadId = load.id.uuidString
            let photos = try Row.fetchAll(
                db,
                sql: "SELECT * FROM photo WHERE loadId = ?",
                arguments: [loadId]
            ).map(Self.photo(from:))
            let scans = try Row.fetchAll(
                db,
                sql: "SELECT * FROM scan WHERE loadId = ?",
                arguments: [loadId]
            ).map(Self.scan(from:))
            try db.execute(sql: "DELETE FROM photo WHERE loadId = ?", arguments: [loadId])
            try db.execute(sql: "DELETE FROM scan WHERE loadId = ?", arguments: [loadId])
            try db.execute(sql: "DELETE FROM load WHERE id = ?", arguments: [loadId])
            return RemovedMedia(photos: photos, scans: scans)
        }
    }

    /// Full replace of loads, paychecks and diesel. Maintenance is replaced only for schema v2.
    ///
    /// Photos and scans linked to a load that is not in the backup are unlinked, never deleted.
    /// Unlinked media stays. `RemovedMedia` is empty and kept so callers need no change.
    /// Loads are upserted rather than deleted first, so a kept load does not lose its photos.
    func applyBackupJournal(_ plan: BackupJournalPlan) throws -> RemovedMedia {
        try queue.write { db in
            let kept = plan.loads.map(\.id.uuidString)
            // Records for loads that this file does not restore are unlinked, not deleted: the row
            // (GPS, date and time) and the file stay, so restoring an older copy cannot destroy
            // evidence photos. The driver can delete them on purpose from the gallery.
            try Self.unlinkMedia(db, table: "photo", kept: kept)
            try Self.unlinkMedia(db, table: "scan", kept: kept)

            for load in plan.loads {
                try db.execute(
                    sql: "UPDATE load SET tripId = ? WHERE id = ?",
                    arguments: ["__backup_\(load.id.uuidString)", load.id.uuidString]
                )
            }
            if kept.isEmpty {
                try db.execute(sql: "DELETE FROM load")
            } else {
                let marks = Array(repeating: "?", count: kept.count).joined(separator: ",")
                try db.execute(
                    sql: "DELETE FROM load WHERE id NOT IN (\(marks))",
                    arguments: StatementArguments(kept.map { $0 as (any DatabaseValueConvertible)? })
                )
            }
            for load in plan.loads {
                try db.execute(
                    sql: "DELETE FROM load WHERE tripId = ? AND id <> ?",
                    arguments: [load.tripId, load.id.uuidString]
                )
            }
            for load in plan.loads {
                try Self.upsert(load, db)
            }

            try db.execute(sql: "DELETE FROM paycheck")
            for paycheck in plan.paychecks {
                try Self.upsert(db, paycheck)
            }
            try db.execute(sql: "DELETE FROM diesel")
            for fill in plan.diesel {
                try Self.upsert(db, fill)
            }
            if plan.replaceMaintenance {
                try db.execute(sql: "DELETE FROM maintenance_task")
                try db.execute(sql: "DELETE FROM maintenance_archive")
                for task in plan.maintenanceTasks {
                    try Self.upsert(db, task)
                }
                for entry in plan.maintenanceArchive {
                    try Self.upsert(db, entry)
                }
            }
            // Only when the file carries the table; an older file leaves these rows alone.
            if let expenses = plan.miscExpenses {
                try db.execute(sql: "DELETE FROM misc_expense")
                for expense in expenses {
                    try Self.upsert(db, expense)
                }
            }
            if let overrides = plan.perDiemOverrides {
                try db.execute(sql: "DELETE FROM per_diem_override")
                for override in overrides {
                    try db.execute(
                        sql: "INSERT OR REPLACE INTO per_diem_override (isoDate, included) VALUES (?, ?)",
                        arguments: [override.isoDate, override.included ? 1 : 0]
                    )
                }
            }
            try Self.applyTax(db, settings: plan.taxSettings, payments: plan.taxPayments)
            return RemovedMedia(photos: [], scans: [])
        }
    }

    private static func unlinkMedia(_ db: Database, table: String, kept: [String]) throws {
        if kept.isEmpty {
            try db.execute(sql: "UPDATE \(table) SET loadId = NULL WHERE loadId IS NOT NULL AND loadId != ''")
            return
        }
        let marks = Array(repeating: "?", count: kept.count).joined(separator: ",")
        try db.execute(
            sql: "UPDATE \(table) SET loadId = NULL "
                + "WHERE loadId IS NOT NULL AND loadId != '' AND loadId NOT IN (\(marks))",
            arguments: StatementArguments(kept.map { $0 as (any DatabaseValueConvertible)? })
        )
    }

    // Tax profile and payments (v13). `queue` is private, so these live here, not in AppDatabaseTax.
    func saveTaxSettings(_ settings: TaxSettings) throws {
        try queue.write { db in try Self.upsertTaxSettings(db, settings) }
    }

    func saveTaxPayment(_ payment: TaxPayment) throws {
        try queue.write { db in try Self.upsertTaxPayment(db, payment) }
    }

    func deleteTaxPayment(id: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM tax_payments WHERE id = ?", arguments: [id])
        }
    }

    func save(_ paycheck: Paycheck) throws {
        try queue.write { try Self.upsert($0, paycheck) }
    }

    /// Many loads and paychecks in one transaction: one commit, one journal stamp (week refiling).
    func saveAll(loads: [Load], paychecks: [Paycheck]) throws {
        guard !loads.isEmpty || !paychecks.isEmpty else { return }
        try queue.write { db in
            for load in loads { try Self.upsert(load, db) }
            for paycheck in paychecks { try Self.upsert(db, paycheck) }
        }
    }

    func delete(_ paycheck: Paycheck) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM paycheck WHERE id = ?", arguments: [paycheck.id.uuidString])
        }
    }

    func save(_ fill: Diesel) throws {
        try queue.write { try Self.upsert($0, fill) }
    }

    func delete(_ fill: Diesel) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM diesel WHERE id = ?", arguments: [fill.id.uuidString])
        }
    }

    /// One transaction so a failed import does not delete the old week and then stop halfway.
    func replaceDiesel(removing existing: [Diesel], with fills: [Diesel]) throws {
        try queue.write { db in
            for fill in existing {
                try db.execute(sql: "DELETE FROM diesel WHERE id = ?", arguments: [fill.id.uuidString])
            }
            for fill in fills {
                try Self.upsert(db, fill)
            }
        }
    }

    func save(_ task: MaintenanceTask) throws {
        try queue.write { try Self.upsert($0, task) }
    }

    func delete(_ task: MaintenanceTask) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM maintenance_task WHERE id = ?", arguments: [task.id])
        }
    }

    func save(_ entry: MaintenanceArchiveEntry) throws {
        try queue.write { try Self.upsert($0, entry) }
    }

    /// "Done": the new visit lines and the rolled-over (or closed) reminder in one write.
    func logService(entries: [MaintenanceArchiveEntry], task: MaintenanceTask) throws {
        try queue.write { db in
            for entry in entries {
                try Self.upsert(db, entry)
            }
            try Self.upsert(db, task)
        }
    }

    /// Replaces the rows of one visit with the edited rows in a single write, so a failure
    /// leaves the old visit as it was. Receipt files are not touched.
    func replaceArchives(ids: [String], with entries: [MaintenanceArchiveEntry]) throws {
        try queue.write { db in
            for id in ids {
                try db.execute(sql: "DELETE FROM maintenance_archive WHERE id = ?", arguments: [id])
            }
            for entry in entries {
                try Self.upsert(db, entry)
            }
        }
    }

    /// Deletes archive rows and returns photo paths that no remaining row still uses.
    func deleteArchives(ids: [String]) throws -> [String] {
        try queue.write { db in
            let stored = try ids.compactMap { id -> String? in
                try String.fetchOne(
                    db,
                    sql: "SELECT photoPath FROM maintenance_archive WHERE id = ?",
                    arguments: [id]
                )
            }
            for id in ids {
                try db.execute(sql: "DELETE FROM maintenance_archive WHERE id = ?", arguments: [id])
            }
            return try Self.unusedArchivePhotos(db, candidates: stored.flatMap(MaintenancePhotoPaths.split))
        }
    }

    /// Sets the photo list on every line of one visit. `change` gets the visit's current list
    /// and returns the new one. Returns paths that no row uses after the change.
    func updateArchivePhotos(
        ids: [String],
        change: ([String]) -> [String]
    ) throws -> [String] {
        try queue.write { db in
            var before: [String] = []
            for id in ids {
                let stored = try String.fetchOne(
                    db,
                    sql: "SELECT photoPath FROM maintenance_archive WHERE id = ?",
                    arguments: [id]
                )
                let current = MaintenancePhotoPaths.split(stored)
                before.append(contentsOf: current)
                try db.execute(
                    sql: "UPDATE maintenance_archive SET photoPath = ? WHERE id = ?",
                    arguments: [MaintenancePhotoPaths.join(change(current)), id]
                )
            }
            return try Self.unusedArchivePhotos(db, candidates: before)
        }
    }

    private static func unusedArchivePhotos(_ db: Database, candidates: [String]) throws -> [String] {
        let remaining = try String.fetchAll(
            db,
            sql: "SELECT photoPath FROM maintenance_archive WHERE photoPath IS NOT NULL"
        )
        let used = Set(remaining.flatMap(MaintenancePhotoPaths.split))
        var seen = Set<String>()
        return candidates.filter { !used.contains($0) && seen.insert($0).inserted }
    }

    func save(_ photo: Photo) throws {
        try queue.write { try Self.upsert($0, photo) }
    }

    func delete(_ photo: Photo) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM photo WHERE id = ?", arguments: [photo.id.uuidString])
        }
    }

    func save(_ scan: Scan) throws {
        try queue.write { try Self.upsert($0, scan) }
    }

    func delete(_ scan: Scan) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM scan WHERE id = ?", arguments: [scan.id.uuidString])
        }
    }

    func save(_ profile: DriverProfile) throws {
        try queue.write { try Self.upsert($0, profile) }
    }

    func save(_ expense: MiscExpense) throws {
        try queue.write { try Self.upsert($0, expense) }
    }

    func delete(_ expense: MiscExpense) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM misc_expense WHERE id = ?", arguments: [expense.id.uuidString])
        }
    }

    func savePerDiemOverride(isoDate: String, included: Bool) throws {
        try queue.write { db in
            try db.execute(
                sql: """
                INSERT INTO per_diem_override (isoDate, included) VALUES (?, ?)
                ON CONFLICT(isoDate) DO UPDATE SET included = excluded.included
                """,
                arguments: [isoDate, included ? 1 : 0]
            )
        }
    }

    func deletePerDiemOverride(isoDate: String) throws {
        try queue.write { db in
            try db.execute(sql: "DELETE FROM per_diem_override WHERE isoDate = ?", arguments: [isoDate])
        }
    }

    /// Settings → Delete all data. Empties every journal table in one transaction.
    ///
    /// `meta` stays so the one-time SwiftData import does not run again and bring old rows back.
    func eraseJournal() throws {
        try queue.write { db in
            let tables = try String.fetchAll(
                db,
                sql: """
                SELECT name FROM sqlite_master
                WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT IN ('grdb_migrations', 'meta')
                """
            )
            // Children first, so foreign keys never point at a removed row mid-transaction.
            let children = ["stop", "penalty", "photo", "scan", "maintenance_archive"]
            for table in children where tables.contains(table) {
                try db.execute(sql: "DELETE FROM \"\(table)\"")
            }
            for table in tables where !children.contains(table) {
                try db.execute(sql: "DELETE FROM \"\(table)\"")
            }
        }
    }

    func markLegacyImportDone() throws {
        try queue.write { db in
            try Self.markLegacyImportDone(db)
        }
    }

    /// Copies a SwiftData journal in one transaction. The caller marks the import done
    /// only after the row counts match, so a mismatch can be tried again.
    func importLegacy(_ journal: LegacyJournal) throws {
        try queue.write { db in
            for load in journal.loads {
                try Self.upsert(load, db)
            }
            for paycheck in journal.paychecks {
                try Self.upsert(db, paycheck)
            }
            for fill in journal.diesel {
                try Self.upsert(db, fill)
            }
            for task in journal.maintenance {
                try Self.upsert(db, task)
            }
            for entry in journal.maintenanceArchive {
                try Self.upsert(db, entry)
            }
            for photo in journal.photos {
                try Self.upsert(db, photo)
            }
            for scan in journal.scans {
                try Self.upsert(db, scan)
            }
            if let profile = journal.profile {
                try Self.upsert(db, profile)
            }
        }
    }

    private static func markLegacyImportDone(_ db: Database) throws {
        try db.execute(
            sql: """
            INSERT INTO meta (key, value) VALUES (?, 'done')
            ON CONFLICT(key) DO UPDATE SET value = excluded.value
            """,
            arguments: [legacyImportKey]
        )
    }

    // MARK: - Graph

    struct RemovedMedia {
        var photos: [Photo]
        var scans: [Scan]
        var receiptPaths: [String] = []
    }

    struct StoredGraph {
        var loads: [Load]
        var paychecks: [Paycheck]
        var diesel: [Diesel]
        var maintenance: [MaintenanceTask]
        var maintenanceArchive: [MaintenanceArchiveEntry]
        var photos: [Photo]
        var scans: [Scan]
        var profile: DriverProfile?
        var expenses: [MiscExpense]
        var perDiemOverrides: [PerDiemOverride]
        var taxSettings: TaxSettings? = nil
        var taxPayments: [TaxPayment] = []
    }

}

/// Stamps the time of every committed journal write (not the meta table or migrations).
final class JournalMutationObserver: TransactionObserver {
    private let defaultsKey: String
    private var changed = false
    var suspended = false

    init(defaultsKey: String) {
        self.defaultsKey = defaultsKey
    }

    var lastCommitMillis: Int64 {
        Int64(UserDefaults.standard.double(forKey: defaultsKey))
    }

    func clear() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }

    func observes(eventsOfKind eventKind: DatabaseEventKind) -> Bool {
        eventKind.tableName != "meta" && !eventKind.tableName.hasPrefix("grdb_")
    }

    func databaseDidChange(with event: DatabaseEvent) {
        changed = true
    }

    func databaseDidCommit(_ db: Database) {
        defer { changed = false }
        guard changed, !suspended else { return }
        UserDefaults.standard.set((Date().timeIntervalSince1970 * 1000).rounded(), forKey: defaultsKey)
    }

    func databaseDidRollback(_ db: Database) {
        changed = false
    }
}
