import XCTest
@testable import TruckoRigDomain

final class MyNumbersPageTests: XCTestCase {

    private func day(_ iso: String) throws -> FinanceDate { try XCTUnwrap(FinanceDate(iso: iso)) }

    private func records() throws -> FinanceRecords {
        FinanceRecords(
            loads: [
                FinanceLoad(id: "L1", tripId: "T1", loadDate: try day("2026-12-07"),
                            deliveryDate: try day("2026-12-08"),
                            rateCents: 300_000, loadedMiles: 1_000, deadheadMiles: 100, penaltiesCents: 5_000),
                FinanceLoad(id: "L2", tripId: "T2", loadDate: try day("2026-12-01"), deliveryDate: nil,
                            rateCents: 200_000, loadedMiles: 900, deadheadMiles: 0, penaltiesCents: 0),
                FinanceLoad(id: "L3", tripId: "T3", loadDate: try day("2026-12-01"), deliveryDate: nil,
                            rateCents: 100_000, loadedMiles: 400, deadheadMiles: 0, penaltiesCents: 0),
            ],
            fuel: [FinanceFuel(id: "F1", fillDate: try day("2026-12-08"), totalCents: 60_000, gallons: 150)],
            expenses: [
                FinanceExpense(id: "E1", date: try day("2026-12-09"), amountCents: 1_550, category: .scales,
                               reimbStatus: .none, loadId: nil),
                FinanceExpense(id: "E2", date: try day("2026-12-09"), amountCents: 17_500, category: .lumper,
                               reimbStatus: .pending, loadId: "L1"),
            ],
            maintenance: [FinanceMaintenance(id: "M1", serviceDate: try day("2026-11-30"), amountCents: 40_000)],
            paychecks: [FinancePaycheck(id: "P1", weekEndDate: try day("2026-12-12"), netCents: 210_000)]
        )
    }

    func testWeekPageNetsCostsAndComparesWithThePriorWeek() throws {
        let page = MyNumbersPage.build(
            try records(), kind: .week, anchor: try day("2026-12-11"), step: 0, weekStart: .sunday
        )
        XCTAssertEqual(page.window, FinanceWindow(start: try day("2026-12-06"), end: try day("2026-12-12")))
        XCTAssertEqual(page.totals.grossCents, 300_000)
        // 300,000 - 5,000 penalties - 60,000 fuel - 1,550 out of pocket (pending stays out).
        XCTAssertEqual(page.totals.estOperatingNetCents, 233_450)
        XCTAssertEqual(page.buckets.count, 7)
        XCTAssertTrue(page.hasAnyData)
        // Prior week: 300,000 gross, 40,000 maintenance -> 260,000; delta = -10.2%.
        XCTAssertEqual(page.priorTotals?.estOperatingNetCents, 260_000)
        XCTAssertEqual(page.deltaTenthsPercent, -102)
        XCTAssertEqual(page.totals.paychecksNetCents, 210_000)
    }

    func testWeekdaysAverageOverActiveDaysByDeliveryDate() throws {
        let window = FinanceWindow(start: try day("2026-11-01"), end: try day("2026-12-31"))
        let stats = MyNumbersPage.weekdayStats(try records(), window)
        let tuesday = try XCTUnwrap(stats.first { $0.isoWeekday == 2 })
        // Dec 1 (two loads, 300,000) and Dec 8 (300,000): two active Tuesdays.
        XCTAssertEqual(tuesday.totalCents, 600_000)
        XCTAssertEqual(tuesday.loadCount, 3)
        XCTAssertEqual(tuesday.activeDays, 2)
        XCTAssertEqual(tuesday.avgPerActiveDayCents, 300_000)
        XCTAssertEqual(stats.first { $0.isoWeekday == 1 }?.avgPerActiveDayCents, 0)
    }

    func testAllHasNoDeltaAndExportLinesCarryTheNet() throws {
        let page = MyNumbersPage.build(
            try records(), kind: .all, anchor: try day("2026-12-11"), step: 0, weekStart: .sunday
        )
        XCTAssertNil(page.deltaTenthsPercent)
        let labels = MyNumbersExportLines.Labels(
            section: "My numbers", net: "Est. operating net", gross: "Gross", fuel: "Fuel", other: "Other",
            maintenance: "Maintenance", penalties: "Penalties", netPerMile: "Net/mi", costPerMile: "Cost/mi",
            fuelPerMile: "Fuel/mi", mpg: "MPG", paychecks: "Paychecks", noCosts: "No costs logged"
        )
        let text = MyNumbersExportLines.text(page, labels: labels)
        XCTAssertTrue(text.contains("Est. operating net: 4934.50"), text)
        XCTAssertTrue(text.contains("MPG: 16.0"), text)
        XCTAssertEqual(MyNumbersPage.yearsWithData(try records(), today: try day("2026-12-11")), [2026])
    }
}
