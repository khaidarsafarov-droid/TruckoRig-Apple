import Foundation
import XCTest
@testable import TruckoRigDomain

/// Runs every case in `tax_engine_vectors_v1.json` with 0-cent tolerance. The file is a byte-for-byte
/// copy of Android `truckerload/app/src/test/resources/tax_engine_vectors_v1.json`.
final class TaxEngineVectorTests: XCTestCase {
    private typealias JSON = [String: Any]

    private func root() throws -> JSON {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "tax_engine_vectors_v1", withExtension: "json"))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? JSON)
        XCTAssertEqual(root["schema"] as? String, "tax_engine_vectors_v1")
        return root
    }

    private func cases(_ op: String) throws -> [JSON] {
        let all = try XCTUnwrap(try root()["cases"] as? [JSON])
        return all.filter { $0["op"] as? String == op }
    }

    private func int64(_ value: Any?) -> Int64? {
        guard let number = value as? NSNumber, !(value is NSNull) else { return nil }
        return number.int64Value
    }

    private func int(_ value: Any?) -> Int? { int64(value).map(Int.init) }

    private func date(_ value: Any?, _ id: String) throws -> FinanceDate {
        try XCTUnwrap((value as? String).flatMap(FinanceDate.init(iso:)), id)
    }

    private func paycheck(_ item: JSON, _ id: String) throws -> FinancePaycheck {
        FinancePaycheck(
            id: item["id"] as? String ?? "",
            weekEndDate: try date(item["weekEndDate"], id),
            netCents: int64(item["netCents"]) ?? 0,
            grossCents: int64(item["grossCents"]),
            depositDate: (item["depositDate"] as? String).flatMap(FinanceDate.init(iso:)),
            settlementDate: (item["settlementDate"] as? String).flatMap(FinanceDate.init(iso:))
        )
    }

    func testYearShiftCases() throws {
        let rows = try cases("yearShifts")
        XCTAssertFalse(rows.isEmpty)
        for row in rows {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let paychecks = try XCTUnwrap(input["paychecks"] as? [JSON], id).map { try paycheck($0, id) }
            let shifts = TaxIncomeRules.yearShifts(
                FinanceRecords(paychecks: paychecks), year: try XCTUnwrap(int(input["year"]), id)
            )
            let expect = try XCTUnwrap(row["expect"] as? JSON, id)
            XCTAssertEqual(int(expect["movedInCount"]), shifts.movedInCount, id)
            XCTAssertEqual(int64(expect["movedInCents"]), shifts.movedInCents, id)
            XCTAssertEqual(int(expect["movedOutCount"]), shifts.movedOutCount, id)
            XCTAssertEqual(int64(expect["movedOutCents"]), shifts.movedOutCents, id)
        }
    }

    func testQuarterlyPlanCases() throws {
        let rows = try cases("quarterlyPlan")
        XCTAssertGreaterThanOrEqual(rows.count, 8)
        for row in rows {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let payments = try XCTUnwrap(input["payments"] as? [JSON], id).map { item in
                TaxPayment(
                    id: item["id"] as? String ?? "",
                    taxYear: int(item["taxYear"]) ?? 0,
                    quarter: int(item["quarter"]) ?? 0,
                    amountCents: int64(item["amountCents"]) ?? 0,
                    paidDate: item["paidDate"] as? String ?? ""
                )
            }
            let plan = TaxQuarterlyPlanner.plan(
                taxYear: try XCTUnwrap(int(input["taxYear"]), id),
                mode: QuarterlyMode(key: input["mode"] as? String),
                ytdTaxCents: int64(input["ytdTaxCents"]) ?? 0,
                priorYearTaxCents: int64(input["priorYearTaxCents"]),
                priorYearHighAgi: try XCTUnwrap(input["priorYearHighAgi"] as? Bool, id),
                payments: payments,
                today: try date(input["today"], id)
            )
            let expect = try XCTUnwrap(row["expect"] as? JSON, id)
            XCTAssertEqual(int64(expect["targetCents"]), plan.targetCents, id)
            XCTAssertEqual(int64(expect["paidCents"]), plan.paidCents, id)
            XCTAssertEqual(int64(expect["remainingCents"]), plan.remainingCents, id)
            XCTAssertEqual(expect["notRequired"] as? Bool, plan.notRequired, id)
            XCTAssertEqual(expect["missingPriorYear"] as? Bool, plan.missingPriorYear, id)
            let quarters = try XCTUnwrap(expect["quarters"] as? [JSON], id)
            for (index, quarter) in quarters.enumerated() {
                let actual = plan.quarters[index]
                let tag = "\(id).q\(index + 1)"
                XCTAssertEqual(quarter["dueDate"] as? String, actual.dueDate.iso, tag)
                XCTAssertEqual(int64(quarter["installmentCents"]), actual.installmentCents, tag)
                XCTAssertEqual(int64(quarter["paidCents"]), actual.paidCents, tag)
                XCTAssertEqual(int64(quarter["owedCents"]), actual.owedCents, tag)
                XCTAssertEqual(quarter["status"] as? String, actual.status.rawValue, tag)
            }
        }
    }

    func testTablesMatchBundledTables() throws {
        let rows = try XCTUnwrap(try root()["tables"] as? [JSON])
        XCTAssertEqual(rows.count, TaxTables.all.count)
        for row in rows {
            let year = try XCTUnwrap(int(row["year"]))
            let table = TaxTables.table(for: year, status: FilingStatus(key: row["filingStatus"] as? String))
            XCTAssertEqual(table.year, year)
            XCTAssertEqual(int64(row["standardDeductionCents"]), table.standardDeductionCents)
            XCTAssertEqual(int64(row["oasdiWageBaseCents"]), table.oasdiWageBaseCents)
            XCTAssertEqual(int64(row["addlMedicareThresholdCents"]), table.addlMedicareThresholdCents)
            let brackets = try XCTUnwrap(row["brackets"] as? [JSON])
            XCTAssertEqual(brackets.count, table.brackets.count)
            for (index, bracket) in table.brackets.enumerated() {
                XCTAssertEqual(int64(brackets[index]["upToCents"]), bracket.upToCents)
                XCTAssertEqual(int64(brackets[index]["rateBp"]), bracket.rateBp)
            }
        }
    }

    func testEstimateCases() throws {
        let rows = try cases("estimate")
        XCTAssertGreaterThanOrEqual(rows.count, 20)
        for row in rows {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let result = TaxEngine.estimate(
                TaxInput(
                    year: try XCTUnwrap(int(input["year"]), id),
                    filingStatus: FilingStatus(key: input["status"] as? String ?? "single"),
                    driverType: try XCTUnwrap(
                        DriverType(key: input["driver"] as? String ?? "owner_operator_leased"), id
                    ),
                    incomeCents: int64(input["income"]) ?? 0,
                    fuelCents: int64(input["fuel"]) ?? 0,
                    maintenanceCents: int64(input["maint"]) ?? 0,
                    otherExpensesCents: int64(input["other"]) ?? 0,
                    perDiemCents: int64(input["perDiem"]) ?? 0
                )
            )
            let expect = try XCTUnwrap(row["expect"] as? JSON, id)
            XCTAssertEqual(int(expect["tableYear"]), result.tableYear, id)
            XCTAssertEqual(expect["usesLatestTable"] as? Bool, result.usesLatestTable, id)
            XCTAssertEqual(expect["summaryOnly"] as? Bool, result.summaryOnly, id)
            let actual: [String: Int64] = [
                "deductionsCents": result.deductionsCents,
                "scheduleCProfitCents": result.scheduleCProfitCents,
                "seEarningsCents": result.seEarningsCents,
                "oasdiCents": result.oasdiCents,
                "medicareCents": result.medicareCents,
                "addlMedicareCents": result.addlMedicareCents,
                "seTaxCents": result.seTaxCents,
                "halfSeDeductionCents": result.halfSeDeductionCents,
                "standardDeductionCents": result.standardDeductionCents,
                "taxableIncomeCents": result.taxableIncomeCents,
                "federalIncomeTaxCents": result.federalIncomeTaxCents,
                "totalEstimatedTaxCents": result.totalEstimatedTaxCents,
            ]
            for (key, value) in actual {
                XCTAssertEqual(int64(expect[key]), value, "\(id).\(key)")
            }
            XCTAssertEqual(result.seTaxCents + result.federalIncomeTaxCents, result.totalEstimatedTaxCents, id)
        }
    }

    func testBracketTaxCases() throws {
        let rows = try cases("bracketTax")
        XCTAssertFalse(rows.isEmpty)
        for row in rows {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let table = TaxTables.table(
                for: try XCTUnwrap(int(input["year"]), id),
                status: FilingStatus(key: input["status"] as? String)
            )
            let expect = try XCTUnwrap(row["expect"] as? JSON, id)
            XCTAssertEqual(
                int64(expect["federalIncomeTaxCents"]),
                TaxEngine.bracketTaxCents(try XCTUnwrap(int64(input["taxableCents"]), id), brackets: table.brackets),
                id
            )
        }
    }

    func testPerDiemCases() throws {
        let totals = try cases("perDiemTotals")
        XCTAssertFalse(totals.isEmpty)
        for row in totals {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let dates = try XCTUnwrap(input["dates"] as? [String], id).compactMap(FinanceDate.init(iso:))
            let result = TaxEngine.perDiemTotals(dates)
            let expect = try XCTUnwrap(row["expect"] as? JSON, id)
            XCTAssertEqual(int(expect["days"]), result.days, id)
            XCTAssertEqual(int64(expect["fullCents"]), result.fullCents, id)
            XCTAssertEqual(int64(expect["deductibleCents"]), result.deductibleCents, id)
        }
        let days = try cases("perDiemDays")
        XCTAssertFalse(days.isEmpty)
        for row in days {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let intervals = try XCTUnwrap(input["intervals"] as? [JSON], id).map { item in
                TaxEngine.DutyInterval(start: try date(item["start"], id), end: try date(item["end"], id))
            }
            let result = TaxEngine.perDiemDays(
                intervals,
                year: try XCTUnwrap(int(input["year"]), id),
                today: try date(input["today"], id)
            )
            let expect = try XCTUnwrap(row["expect"] as? JSON, id)
            XCTAssertEqual(expect["dates"] as? [String], result.sorted().map(\.iso), id)
            XCTAssertEqual(int64(expect["deductibleCents"]), TaxEngine.perDiemTotals(result).deductibleCents, id)
        }
    }

    func testDueDateCases() throws {
        let due = try cases("dueDate")
        XCTAssertFalse(due.isEmpty)
        for row in due {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let expect = try XCTUnwrap(row["expect"] as? JSON, id)
            let actual = QuarterlyTaxDates.dueDate(
                taxYear: try XCTUnwrap(int(input["taxYear"]), id),
                quarter: try XCTUnwrap(int(input["quarter"]), id)
            )
            XCTAssertEqual(expect["date"] as? String, actual.iso, id)
        }
        let next = try cases("nextDue")
        XCTAssertFalse(next.isEmpty)
        for row in next {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let expect = try XCTUnwrap(row["expect"] as? JSON, id)
            let actual = QuarterlyTaxDates.next(today: try date(input["today"], id))
            XCTAssertEqual(int(expect["taxYear"]), actual.taxYear, id)
            XCTAssertEqual(int(expect["quarter"]), actual.quarter, id)
            XCTAssertEqual(expect["date"] as? String, actual.date.iso, id)
            XCTAssertEqual(int(expect["daysUntil"]), actual.daysUntil, id)
        }
    }

    func testIncomeCases() throws {
        let rows = try cases("income")
        XCTAssertFalse(rows.isEmpty)
        for row in rows {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let loads = try XCTUnwrap(input["loads"] as? [JSON], id).map { item in
                FinanceLoad(
                    id: item["id"] as? String ?? "",
                    tripId: item["id"] as? String ?? "",
                    loadDate: try date(item["loadDate"], id),
                    deliveryDate: (item["deliveryDate"] as? String).flatMap(FinanceDate.init(iso:)),
                    rateCents: int64(item["rateCents"]) ?? 0,
                    loadedMiles: (item["loadedMiles"] as? NSNumber)?.doubleValue ?? 0,
                    penaltiesCents: int64(item["penaltiesCents"]) ?? 0
                )
            }
            let paychecks = try XCTUnwrap(input["paychecks"] as? [JSON], id).map { try paycheck($0, id) }
            let result = TaxIncomeRules.income(
                FinanceRecords(loads: loads, paychecks: paychecks),
                year: try XCTUnwrap(int(input["year"]), id),
                driverType: try XCTUnwrap(DriverType(key: input["driverType"] as? String), id),
                allowNetFallback: try XCTUnwrap(input["allowNetFallback"] as? Bool, id)
            )
            let expect = try XCTUnwrap(row["expect"] as? JSON, id)
            XCTAssertEqual(int64(expect["incomeCents"]), result.incomeCents, id)
            XCTAssertEqual(int(expect["paycheckCount"]), result.paycheckCount, id)
            XCTAssertEqual(int64(expect["paychecksGrossCents"]), result.paychecksGrossCents, id)
            XCTAssertEqual(int64(expect["paychecksNetCents"]), result.paychecksNetCents, id)
            XCTAssertEqual(int(expect["missingGrossCount"]), result.missingGrossCount, id)
            XCTAssertEqual(int64(expect["missingGrossNetCents"]), result.missingGrossNetCents, id)
            XCTAssertEqual(expect["netFallbackUsed"] as? Bool, result.netFallbackUsed, id)
            XCTAssertEqual(int64(expect["loadGrossCents"]), result.loadGrossCents, id)
            XCTAssertEqual(int64(expect["loadPenaltiesCents"]), result.loadPenaltiesCents, id)
        }
        let infer = try cases("inferDriverType")
        XCTAssertFalse(infer.isEmpty)
        for row in infer {
            let id = row["id"] as? String ?? "?"
            let input = try XCTUnwrap(row["input"] as? JSON, id)
            let expect = try XCTUnwrap(row["expect"] as? JSON, id)
            let actual = DriverType.inferred(
                hasLoads: try XCTUnwrap(input["hasLoads"] as? Bool, id),
                hasPaychecks: try XCTUnwrap(input["hasPaychecks"] as? Bool, id)
            )
            XCTAssertEqual(expect["driverType"] as? String, actual.key, id)
        }
    }

    /// The iOS P0 from the Gemini review: $100k profit, 2026 single. The old formula (no standard
    /// deduction, no half-SE, 2024 brackets on profit) said about $32.2k; the engine says $25.6k.
    func testOldIosFormulaOverstatementIsGone() {
        let result = TaxEngine.estimate(TaxInput(year: 2026, incomeCents: 10_000_000))
        XCTAssertEqual(result.standardDeductionCents, 1_610_000)
        XCTAssertGreaterThan(result.halfSeDeductionCents, 0)
        XCTAssertLessThan(result.totalEstimatedTaxCents, 3_000_000)
        XCTAssertEqual(TaxEngine.perDiemRateChange.iso, "2024-10-01")
    }

    /// Fuel by fill date and only out-of-pocket expenses reach the tax deductions.
    func testDeductionsComeFromFinanceMetrics() throws {
        let records = FinanceRecords(
            fuel: [
                FinanceFuel(id: "f1", fillDate: try XCTUnwrap(FinanceDate(iso: "2025-12-31")), totalCents: 50_000),
                FinanceFuel(id: "f2", fillDate: try XCTUnwrap(FinanceDate(iso: "2026-01-02")), totalCents: 40_000),
            ],
            expenses: [
                FinanceExpense(id: "e1", date: try XCTUnwrap(FinanceDate(iso: "2026-03-01")), amountCents: 1_000),
                FinanceExpense(
                    id: "e2", date: try XCTUnwrap(FinanceDate(iso: "2026-03-02")), amountCents: 2_000,
                    reimbStatus: .pending
                ),
                FinanceExpense(
                    id: "e3", date: try XCTUnwrap(FinanceDate(iso: "2026-03-03")), amountCents: 3_000,
                    reimbStatus: .reimbursed
                ),
            ],
            maintenance: [
                FinanceMaintenance(
                    id: "m1", serviceDate: try XCTUnwrap(FinanceDate(iso: "2026-05-05")), amountCents: 7_000
                ),
            ]
        )
        let deductions = TaxIncomeRules.deductions(records, year: 2026)
        XCTAssertEqual(deductions, TaxDeductions(fuelCents: 40_000, maintenanceCents: 7_000, otherExpensesCents: 1_000))
        XCTAssertEqual(TaxIncomeRules.deductions(records, year: 2025).fuelCents, 50_000)
    }
}
