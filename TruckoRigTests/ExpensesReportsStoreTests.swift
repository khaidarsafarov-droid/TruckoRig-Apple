import XCTest
@testable import TruckoRig

/// Expenses + My numbers redesign on the encrypted journal: the v12 migration, createdAt kept on
/// edit, fill dates that edits do not move, and the backup fields that travel to and from Android.
@MainActor
final class ExpensesReportsStoreTests: XCTestCase {

    private let week = TruckingWeek(weekStart: .sunday)

    private func noon(_ year: Int, _ month: Int, _ day: Int) -> Date {
        week.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    private func day(_ iso: String) throws -> FinanceDate {
        try XCTUnwrap(FinanceDate(iso: iso))
    }

    private func draft(_ cents: Int64, _ iso: String, status: ReimbursementStatus = .none) throws -> MiscExpenseDraft {
        MiscExpenseDraft(
            amountCents: cents,
            description: "Scale",
            date: try day(iso),
            category: .scales,
            reimbStatus: status,
            loadId: nil,
            receiptFileName: nil
        )
    }

    // MARK: - Migration

    func testV12BackfillsCentsDatesAndCreatedAtAndKeepsOldColumns() throws {
        let (_, probe) = try AppDatabase.ephemeral(stoppingAt: AppDatabase.paycheckSettlementMigration)
        let spent = noon(2026, 12, 9)
        let updated = spent.addingTimeInterval(3_600)
        let expenseId = UUID().uuidString
        try probe.execute(
            """
            INSERT INTO misc_expense (id, amount, expenseDescription, date, receiptFileName, updatedAt)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            [
                expenseId, 19.99, "CAT scale", spent.timeIntervalSince1970, "receipts/r1.jpg",
                updated.timeIntervalSince1970
            ]
        )
        let fillId = UUID().uuidString
        try probe.execute(
            """
            INSERT INTO diesel (id, gallons, totalCost, pricePerGallon, date, updatedAt)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            [fillId, 100.0, 412.5, 4.125, noon(2026, 11, 20).timeIntervalSince1970, updated.timeIntervalSince1970]
        )
        XCTAssertFalse(try probe.columns(of: "misc_expense").contains("amountCents"))

        try probe.migrateRemaining()

        XCTAssertTrue(try probe.appliedMigrations().contains(AppDatabase.expensesReportsMigration))
        let columns = try probe.columns(of: "misc_expense")
        for column in ["amount", "date", "amountCents", "dateISO", "createdAt", "category", "reimbStatus", "loadId"] {
            XCTAssertTrue(columns.contains(column), column)
        }
        XCTAssertTrue(try probe.columns(of: "diesel").contains("fillDateISO"))
        let expense = try XCTUnwrap(try probe.expenses().first)
        XCTAssertEqual(expense.amountCents, 1_999)
        XCTAssertEqual(expense.dateISO, FinanceDate.of(date: spent).iso)
        XCTAssertEqual(expense.createdAt.timeIntervalSince1970, updated.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(expense.category, .other)
        XCTAssertEqual(expense.reimbStatus, .none)
        XCTAssertNil(expense.loadId)
        XCTAssertEqual(expense.receiptFileName, "r1.jpg")
        let fill = try XCTUnwrap(try probe.diesel().first)
        XCTAssertEqual(fill.fillDateISO, FinanceDate.of(date: noon(2026, 11, 20)).iso)
    }

    // MARK: - Repository

    func testEditKeepsCreatedAtAndOnlyMovesUpdatedAt() throws {
        let database = try AppDatabase.ephemeral()
        let repository = FinanceRepository(database: database, week: week)
        let created = Date(timeIntervalSince1970: 1_796_835_600)
        let expense = try repository.addExpense(try draft(1_550, "2026-12-09"), now: created)
        let later = created.addingTimeInterval(86_400)
        try repository.update(expense, with: try draft(1_750, "2026-12-08", status: .pending), now: later)

        let stored = try XCTUnwrap(try database.fetchGraph().expenses.first)
        XCTAssertEqual(stored.amountCents, 1_750)
        XCTAssertEqual(stored.dateISO, "2026-12-08")
        XCTAssertEqual(stored.reimbStatus, .pending)
        XCTAssertEqual(stored.createdAt.timeIntervalSince1970, created.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(stored.updatedAt.timeIntervalSince1970, later.timeIntervalSince1970, accuracy: 0.001)
    }

    func testEditingFuelAmountKeepsTheFillDate() throws {
        let database = try AppDatabase.ephemeral()
        let repository = FinanceRepository(database: database, week: week)
        let filled = noon(2026, 11, 20)
        let fill = try repository.addDiesel(
            gallons: 100, totalCost: 400, pricePerGallon: 4, location: nil, state: nil, date: filled, odometer: nil
        )
        let original = fill.fillDateISO
        try repository.update(
            fill, gallons: 100, totalCost: 412.5, pricePerGallon: 0, location: nil, state: nil,
            date: filled, odometer: nil
        )
        XCTAssertEqual(try database.fetchGraph().diesel.first?.fillDateISO, original)
        try repository.update(
            fill, gallons: 100, totalCost: 412.5, pricePerGallon: 0, location: nil, state: nil,
            date: noon(2026, 11, 18), odometer: nil
        )
        let moved = FinanceDate.of(date: noon(2026, 11, 18)).iso
        XCTAssertEqual(try database.fetchGraph().diesel.first?.fillDateISO, moved)
    }

    // MARK: - Backup

    private func fixture() throws -> (AppDatabase, AppSettings, BackupIdentityStore) {
        let database = try AppDatabase.ephemeral()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "expenses-redesign-\(UUID().uuidString)"))
        return (database, AppSettings(scope: .local, defaults: defaults), BackupIdentityStore(defaults: defaults))
    }

    func testAndroidRowsRoundTripWithCategoryStatusLoadLinkAndCreatedAt() throws {
        let (database, settings, identity) = try fixture()
        let json = #"{"schemaVersion":2,"accountId":"local_dev","#
            + #""loads":[{"id":"load-77","tripId":"T5002","date":"2026-12-04","totalRate":1500}],"#
            + #""miscExpenses":[{"id":42,"amountCents":1550,"description":"CAT scale","date":"2026-12-09","#
            + #""receiptPhotoPath":"/data/user/0/com.truckerload/files/receipts/exp_ab12.jpg","#
            + #""createdAt":1796835600000,"updatedAt":1796835900000},"#
            + #"{"id":43,"amountCents":17500,"description":"Columbus warehouse","date":"2026-12-05","#
            + #""category":"lumper","reimbStatus":"pending","loadId":"load-77","#
            + #""receiptFileName":"exp_a7f3.jpg","receiptPhotoPath":"exp_a7f3.jpg","#
            + #""createdAt":1796482800000,"updatedAt":1796562000000}]}"#
        let plan = BackupJournalMapper.importBackup(
            try BackupDataCodec.decode(json), settings: settings, identity: identity
        )
        _ = try database.applyBackupJournal(plan)
        BackupJournalMapper.commitSideEffects(plan, settings: settings, identity: identity)
        let graph = try database.fetchGraph()
        let legacy = try XCTUnwrap(graph.expenses.first { $0.amountCents == 1_550 })
        let lumper = try XCTUnwrap(graph.expenses.first { $0.amountCents == 17_500 })
        XCTAssertEqual(legacy.category, .other)
        XCTAssertEqual(legacy.reimbStatus, .none)
        XCTAssertEqual(legacy.receiptFileName, "exp_ab12.jpg")
        XCTAssertEqual(legacy.createdAt.timeIntervalSince1970 * 1000, 1_796_835_600_000, accuracy: 1)
        XCTAssertEqual(lumper.category, .lumper)
        XCTAssertEqual(lumper.reimbStatus, .pending)
        XCTAssertEqual(lumper.dateISO, "2026-12-05")
        XCTAssertEqual(lumper.loadId, graph.loads.first?.id)

        let exported = BackupJournalMapper.export(
            graph: graph, settings: settings, identity: identity, accountId: BackupAccount.localDev, exportedAt: 1
        )
        let decoded = try BackupDataCodec.decode(BackupDataCodec.encode(exported))
        let rows = try XCTUnwrap(decoded.miscExpenses)
        let out = try XCTUnwrap(rows.first { $0.amountCents == 17_500 })
        XCTAssertEqual(out.loadId, "load-77")
        XCTAssertEqual(out.category, "lumper")
        XCTAssertEqual(out.reimbStatus, "pending")
        XCTAssertEqual(out.receiptFileName, "exp_a7f3.jpg")
        XCTAssertEqual(out.receiptPhotoPath, "exp_a7f3.jpg")
        XCTAssertEqual(out.createdAt, 1_796_482_800_000)
        XCTAssertEqual(out.date, "2026-12-05")
        XCTAssertFalse((out.uuid ?? "").isEmpty)
    }
}
