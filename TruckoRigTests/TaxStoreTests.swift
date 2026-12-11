import XCTest
@testable import TruckoRig

/// Taxes stage 2 on the encrypted journal: the v13 tables (Android Room 49→50), profile and
/// payment round trips, and the backup restore rule (file payments replace all valid rows).
@MainActor
final class TaxStoreTests: XCTestCase {

    func testV13AddsTaxTablesWithAndroidColumns() throws {
        let (_, probe) = try AppDatabase.ephemeral(stoppingAt: AppDatabase.expensesReportsMigration)
        try probe.migrateRemaining()
        XCTAssertTrue(try probe.appliedMigrations().contains(AppDatabase.taxProfileMigration))
        XCTAssertEqual(
            Set(try probe.columns(of: "tax_profile")),
            [
                "id", "driverType", "filingStatus", "allowNetFallback", "quarterlyMode",
                "priorYearTaxCentsByYear", "priorYearHighAgiByYear",
            ]
        )
        XCTAssertEqual(
            Set(try probe.columns(of: "tax_payments")),
            ["id", "taxYear", "quarter", "amountCents", "paidDate", "confirmationNote"]
        )
    }

    func testProfileAndPaymentsRoundTrip() throws {
        let (database, _) = try AppDatabase.ephemeral(stoppingAt: AppDatabase.taxProfileMigration)
        XCTAssertNil(try database.fetchSlice(.tax).taxSettings)
        let settings = TaxSettings(
            driverType: .ownerOperatorLeased,
            filingStatus: .headOfHousehold,
            allowNetFallback: true,
            quarterlyMode: .safeHarbor,
            priorYearTaxCentsByYear: [2025: 1_200_000],
            priorYearHighAgiByYear: [2025: true]
        )
        try database.saveTaxSettings(settings)
        try database.saveTaxPayment(
            TaxPayment(
                id: "a", taxYear: 2026, quarter: 1, amountCents: 300_000, paidDate: "2026-04-15", confirmationNote: "X1"
            )
        )
        let graph = try database.fetchSlice(.tax)
        XCTAssertEqual(graph.taxSettings, settings)
        XCTAssertEqual(graph.taxPayments.map(\.id), ["a"])
        try database.deleteTaxPayment(id: "a")
        XCTAssertTrue(try database.fetchSlice(.tax).taxPayments.isEmpty)
    }

    func testRestoreReplacesPaymentsAndKeepsProfileWhenFileHasNone() throws {
        let (database, _) = try AppDatabase.ephemeral(stoppingAt: AppDatabase.taxProfileMigration)
        let local = TaxSettings(driverType: .companyW2)
        try database.saveTaxSettings(local)
        try database.saveTaxPayment(
            TaxPayment(id: "old", taxYear: 2026, quarter: 2, amountCents: 1_000, paidDate: "2026-06-15")
        )
        var plan = BackupJournalPlan(
            loads: [], paychecks: [], diesel: [], replaceMaintenance: false,
            maintenanceTasks: [], maintenanceArchive: []
        )
        plan.taxPayments = [
            TaxPayment(id: "new", taxYear: 2026, quarter: 1, amountCents: 5_000, paidDate: "2026-04-15"),
        ]
        _ = try database.applyBackupJournal(plan)
        let graph = try database.fetchSlice(.tax)
        XCTAssertEqual(graph.taxSettings, local)
        XCTAssertEqual(graph.taxPayments.map(\.id), ["new"])
    }

    func testDepositDateSkipsTheOldWeekStartStandIn() throws {
        let week = TruckingWeek(weekStart: .sunday)
        let calendar = week.calendar
        let deposit = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 12)))
        let paycheck = Paycheck(amount: 1_000, date: deposit)
        paycheck.refreshWeek(week: week)
        XCTAssertEqual(FinanceRecordsBuilder.depositDate(paycheck, week: week)?.iso, "2026-01-02")
        let start = try XCTUnwrap(week.startDate(of: paycheck.weekRef))
        let standIn = Paycheck(amount: 1_000, date: start.addingTimeInterval(12 * 3_600))
        standIn.refreshWeek(week: week)
        XCTAssertNil(FinanceRecordsBuilder.depositDate(standIn, week: week))
    }
}
