import XCTest
@testable import TruckoRig

/// Paycheck redesign on the encrypted journal: the v11 migration, the pay date that an edit must
/// not rewrite, replace / undo, and the backup fields that travel to and from Android.
@MainActor
final class PaycheckRedesignStoreTests: XCTestCase {

    private let week = TruckingWeek(weekStart: .sunday)

    private func noon(_ year: Int, _ month: Int, _ day: Int) -> Date {
        week.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    private func input(_ amount: Double, _ date: Date) -> FinanceRepository.PaycheckInput {
        FinanceRepository.PaycheckInput(amount: amount, date: date)
    }

    // MARK: - Migration

    func testSettlementMigrationKeepsOldRowsAndAddsTheNewColumns() throws {
        let (_, probe) = try AppDatabase.ephemeral(stoppingAt: "v8_profile_truck")
        let paid = noon(2026, 12, 12)
        try probe.execute(
            """
            INSERT INTO paycheck (
                id, amount, date, company, notes, weekNumber, year, updatedAt,
                grossAmount, driverName, rawText, sourceFileName
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            [
                UUID().uuidString, 4180.55, paid.timeIntervalSince1970, "Landstar", "old note", 50, 2026,
                paid.timeIntervalSince1970 + 86_400, 5320.0, "Driver", "raw", "receipts/a.pdf",
            ]
        )
        XCTAssertFalse(try probe.columns(of: "paycheck").contains("deductions"))

        try probe.migrateRemaining()

        XCTAssertTrue(try probe.appliedMigrations().contains(AppDatabase.paycheckSettlementMigration))
        let columns = try probe.columns(of: "paycheck")
        XCTAssertTrue(columns.contains("deductions"))
        XCTAssertTrue(columns.contains("miles"))
        XCTAssertTrue(columns.contains("settlementDate"))
        let row = try XCTUnwrap(try probe.paychecks().first)
        XCTAssertEqual(row.amount, 4180.55, accuracy: 0.001)
        XCTAssertEqual(row.date.timeIntervalSince1970, paid.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(row.company, "Landstar")
        XCTAssertEqual(row.grossAmount ?? 0, 5320, accuracy: 0.001)
        XCTAssertNil(row.deductions)
        XCTAssertNil(row.miles)
        XCTAssertNil(row.settlementDate)
    }

    func testNewFieldsAreStoredAndReadBack() throws {
        let database = try AppDatabase.ephemeral()
        let repository = FinanceRepository(database: database, week: week)
        var fields = input(4180.55, noon(2026, 12, 12))
        fields.grossAmount = 5320
        fields.deductions = 1139.45
        fields.miles = 2640
        fields.settlementDate = noon(2026, 12, 15)
        fields.company = "Landstar"
        try repository.addPaycheck(fields)
        let stored = try XCTUnwrap(try database.fetchGraph().paychecks.first)
        XCTAssertEqual(stored.deductions ?? 0, 1139.45, accuracy: 0.001)
        XCTAssertEqual(stored.miles ?? 0, 2640, accuracy: 0.001)
        XCTAssertEqual(stored.settlementDate, noon(2026, 12, 15))
        XCTAssertEqual(stored.company, "Landstar")
    }

    // MARK: - 1. Pay date

    func testEditingTheAmountKeepsThePayDateAndWeek() throws {
        let database = try AppDatabase.ephemeral()
        let repository = FinanceRepository(database: database, week: week)
        let paid = noon(2026, 11, 20)
        let paycheck = try repository.addPaycheck(input(1000, paid))
        let original = paycheck.weekRef

        var edited = input(1200, paid)
        edited.grossAmount = 1500
        try repository.update(paycheck, with: edited)

        let stored = try XCTUnwrap(try database.fetchGraph().paychecks.first)
        XCTAssertEqual(stored.date, paid)
        XCTAssertEqual(stored.weekRef, original)
        XCTAssertEqual(stored.amount, 1200, accuracy: 0.001)
        XCTAssertEqual(stored.grossAmount ?? 0, 1500, accuracy: 0.001)
    }

    func testAnImportedWeekStaysWhenTheDateIsUnchanged() throws {
        let database = try AppDatabase.ephemeral()
        let repository = FinanceRepository(database: database, week: week)
        // Android: paid on Dec 16 for the week of Dec 6 – Dec 12.
        let paycheck = Paycheck(amount: 900, date: noon(2026, 12, 16), weekNumber: 50, year: 2026)
        try database.save(paycheck)
        try repository.update(paycheck, with: input(950, noon(2026, 12, 16)))
        XCTAssertEqual(try database.fetchGraph().paychecks.first?.weekRef, WeekRef(weekNumber: 50, year: 2026))

        try repository.update(paycheck, with: input(950, noon(2026, 12, 9)))
        XCTAssertEqual(try database.fetchGraph().paychecks.first?.weekRef, week.week(for: noon(2026, 12, 9)))
    }

    // MARK: - Replace and undo

    func testReplaceDropsTheOldPaycheckWithItsGrossAndFile() throws {
        let database = try AppDatabase.ephemeral()
        let repository = FinanceRepository(database: database, week: week)
        var oldFields = input(1000, noon(2026, 12, 10))
        oldFields.grossAmount = 1400
        oldFields.sourceFileName = "receipts/old.pdf"
        let old = try repository.addPaycheck(oldFields)

        try repository.addPaycheck(input(1100, noon(2026, 12, 11)), replacing: [old])

        let rows = try database.fetchGraph().paychecks
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].amount, 1100, accuracy: 0.001)
        XCTAssertNil(rows[0].grossAmount)
        XCTAssertNil(rows[0].sourceFileName)
    }

    func testUndoPutsTheSameRowBack() throws {
        let database = try AppDatabase.ephemeral()
        let repository = FinanceRepository(database: database, week: week)
        var fields = input(1000, noon(2026, 12, 10))
        fields.company = "Carrier"
        fields.miles = 2000
        let paycheck = try repository.addPaycheck(fields)
        let copy = paycheck.copy()
        try repository.delete(paycheck)
        XCTAssertTrue(try database.fetchGraph().paychecks.isEmpty)

        try repository.restore(copy)
        let back = try XCTUnwrap(try database.fetchGraph().paychecks.first)
        XCTAssertEqual(back.id, paycheck.id)
        XCTAssertEqual(back.date, paycheck.date)
        XCTAssertEqual(back.company, "Carrier")
        XCTAssertEqual(back.miles ?? 0, 2000, accuracy: 0.001)
    }

    // MARK: - 2. Backup both ways

    func testExportWritesTheNewFieldsAndOffDutyWeeks() throws {
        let database = try AppDatabase.ephemeral()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "paycheck-export-\(UUID().uuidString)"))
        let settings = AppSettings(scope: .local, defaults: defaults)
        settings.paycheckOffDutyWeeks = ["2026-11-22"]
        let paycheck = Paycheck(
            amount: 4180.55,
            date: noon(2026, 12, 15),
            company: "Landstar",
            notes: "fuel advance",
            weekNumber: 50,
            year: 2026,
            grossAmount: 5320,
            deductions: 1139.45,
            miles: 2640,
            settlementDate: noon(2026, 12, 14)
        )
        try database.save(paycheck)
        let backup = BackupJournalMapper.export(
            graph: try database.fetchGraph(),
            settings: settings,
            identity: BackupIdentityStore(defaults: defaults),
            accountId: BackupAccount.localDev,
            exportedAt: 1
        )
        let row = try XCTUnwrap(backup.paychecks.first)
        XCTAssertEqual(row.company, "Landstar")
        XCTAssertEqual(row.notes, "fuel advance")
        XCTAssertEqual(row.depositDate, Int64((noon(2026, 12, 15).timeIntervalSince1970 * 1000).rounded()))
        XCTAssertEqual(row.deductions ?? 0, 1139.45, accuracy: 0.001)
        XCTAssertEqual(row.miles ?? 0, 2640, accuracy: 0.001)
        XCTAssertNotNil(row.settlementDate)
        // The week is the stored pay week, not the week of the later deposit.
        XCTAssertEqual(row.weekNumber, 50)
        let weekStart = try XCTUnwrap(settings.truckingWeek.startDate(of: paycheck.weekRef))
        XCTAssertEqual(row.weekStartDate, DateUtils.isoDay(weekStart))
        XCTAssertEqual(backup.paycheckOffDutyWeeks, ["2026-11-22"])
    }

    func testAndroidBackupKeepsThePayDateCompanyAndOffDutyWeeks() throws {
        let database = try AppDatabase.ephemeral()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "paycheck-import-\(UUID().uuidString)"))
        let settings = AppSettings(scope: .local, defaults: defaults)
        let identity = BackupIdentityStore(defaults: defaults)
        let deposit = noon(2026, 12, 16)
        let millis = Int64((deposit.timeIntervalSince1970 * 1000).rounded())
        let json = """
        {"schemaVersion":2,"version":2,"exportedAt":5,"accountId":"local_dev","loads":[],
        "paychecks":[{"id":3,"weekNumber":50,"year":2026,"weekLabel":"Week 50","weekStartDate":"2026-12-06",
        "weekEndDate":"2026-12-12","grossAmount":{"cents":532000},"netAmount":418055,"rawExtractedText":"",
        "addedAt":1765900000000,"company":"Landstar","notes":"n","depositDate":\(millis),
        "deductions":1139.45,"miles":2640.0},
        {"id":4,"weekNumber":49,"year":2026,"weekLabel":"Week 49","weekStartDate":"2026-11-29",
        "weekEndDate":"2026-12-05","netAmount":100000,"rawExtractedText":"","addedAt":1765900000000}],
        "diesel":[],"paycheckOffDutyWeeks":["2026-11-22"]}
        """
        let backup = try BackupDataCodec.decode(json)
        let plan = BackupJournalMapper.importBackup(backup, settings: settings, identity: identity)
        _ = try database.applyBackupJournal(plan)
        BackupJournalMapper.commitSideEffects(plan, settings: settings, identity: identity)

        let rows = try database.fetchGraph().paychecks
        let new = try XCTUnwrap(rows.first { $0.weekNumber == 50 })
        XCTAssertEqual(new.date.timeIntervalSince1970, deposit.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(new.company, "Landstar")
        XCTAssertEqual(new.notes, "n")
        XCTAssertEqual(new.deductions ?? 0, 1139.45, accuracy: 0.001)
        XCTAssertEqual(new.miles ?? 0, 2640, accuracy: 0.001)
        // An older Android row without depositDate still lands on its week start, as before.
        let old = try XCTUnwrap(rows.first { $0.weekNumber == 49 })
        XCTAssertEqual(DateUtils.isoDay(old.date), "2026-11-29")
        XCTAssertEqual(settings.paycheckOffDutyWeeks, ["2026-11-22"])
    }
}
