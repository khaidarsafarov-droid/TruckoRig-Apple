import Foundation
import XCTest
@testable import TruckoRigDomain

/// Runs every case in `finance_test_vectors.json` (shared byte-for-byte with Android JUnit).
final class FinanceVectorTests: XCTestCase {
    private typealias JSON = [String: Any]

    private func loadCases() throws -> [JSON] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "finance_test_vectors", withExtension: "json"))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? JSON)
        XCTAssertEqual(root["schema"] as? String, "truckorig.finance-test-vectors.v1")
        return try XCTUnwrap(root["cases"] as? [JSON])
    }

    func testEveryVectorCaseRuns() throws {
        let cases = try loadCases()
        XCTAssertEqual(cases.count, 19)
        var seen = Set<String>()
        for item in cases {
            let id = item["id"] as? String ?? "?"
            let op = try XCTUnwrap(item["op"] as? String, id)
            let input = try XCTUnwrap(item["input"] as? JSON, id)
            let expected = try XCTUnwrap(item["expected"] as? JSON, id)
            try run(op: op, id: id, input: input, expected: expected)
            seen.insert(op)
        }
        XCTAssertEqual(seen.count, 17, "every op is dispatched")
    }

    // MARK: - Dispatch

    private func run(op: String, id: String, input: JSON, expected: JSON) throws {
        switch op {
        case "periodWindows": try periodWindows(input, expected)
        case "weekBuckets": try weekBuckets(input, expected)
        case "weeklyChart": try weeklyChart(input, expected)
        case "periodTotals": try periodTotals(id, input, expected)
        case "editFuel": try editFuel(input, expected)
        case "expenseSummary": try expenseSummary(input, expected)
        case "netAndKpis": try netAndKpis(input, expected)
        case "kpiScenarios": try kpiScenarios(input, expected)
        case "deltaVsPrior": try deltaVsPrior(input, expected)
        case "goalEarned": try goalEarned(input, expected)
        case "taxDeductions": try taxDeductions(input, expected)
        case "localDateStability": try localDateStability(input, expected)
        case "legacyMigration": try legacyMigration(input, expected)
        case "parseBackupDate": try parseBackupDate(input, expected)
        case "receiptName": try receiptName(input, expected)
        case "backupRoundTrip": try backupRoundTrip(input, expected)
        case "expenseCsv": try expenseCsv(input, expected)
        default: XCTFail("unknown op \(op) in \(id)")
        }
    }

    // MARK: - Parsing helpers

    private func date(_ value: Any?, _ context: String = "") throws -> FinanceDate {
        try XCTUnwrap(
            (value as? String).flatMap(FinanceDate.init(iso:)),
            "bad date \(String(describing: value)) \(context)"
        )
    }

    private func optionalDate(_ value: Any?) -> FinanceDate? {
        (value as? String).flatMap(FinanceDate.init(iso:))
    }

    private func int64(_ value: Any?) -> Int64? {
        if value == nil || value is NSNull { return nil }
        return (value as? NSNumber)?.int64Value
    }

    private func double(_ value: Any?) -> Double? {
        if value == nil || value is NSNull { return nil }
        return (value as? NSNumber)?.doubleValue
    }

    private func string(_ value: Any?) -> String? {
        if value == nil || value is NSNull { return nil }
        return value as? String
    }

    private func weekStart(_ value: Any?) throws -> FinanceWeekStart {
        try XCTUnwrap((value as? String).flatMap(FinanceWeekStart.init(rawValue:)))
    }

    private func kind(_ value: Any?) throws -> FinancePeriodKind {
        try XCTUnwrap((value as? String).flatMap(FinancePeriodKind.init(rawValue:)))
    }

    private func records(_ value: Any?) throws -> FinanceRecords {
        let row = value as? JSON ?? [:]
        let loads = try (row["loads"] as? [JSON] ?? []).map { load in
            FinanceLoad(
                id: string(load["id"]) ?? "",
                tripId: string(load["tripId"]) ?? "",
                loadDate: try date(load["loadDate"]),
                deliveryDate: optionalDate(load["deliveryDate"]),
                rateCents: int64(load["rateCents"]) ?? 0,
                loadedMiles: double(load["loadedMiles"]) ?? 0,
                deadheadMiles: double(load["deadheadMiles"]) ?? 0,
                penaltiesCents: int64(load["penaltiesCents"]) ?? 0
            )
        }
        let fuel = try (row["fuel"] as? [JSON] ?? []).map(fuelRecord)
        let expenses = try (row["expenses"] as? [JSON] ?? []).map { item in
            FinanceExpense(
                id: string(item["id"]) ?? "",
                date: try date(item["date"]),
                amountCents: int64(item["amountCents"]) ?? 0,
                category: ExpenseCategory(raw: string(item["category"])),
                reimbStatus: ReimbursementStatus(raw: string(item["reimbStatus"])),
                loadId: string(item["loadId"])
            )
        }
        let maintenance = try (row["maintenance"] as? [JSON] ?? []).map { item in
            FinanceMaintenance(
                id: string(item["id"]) ?? "",
                serviceDate: try date(item["serviceDate"]),
                amountCents: int64(item["amountCents"]) ?? 0
            )
        }
        let paychecks = try (row["paychecks"] as? [JSON] ?? []).map { item in
            FinancePaycheck(
                id: string(item["id"]) ?? "",
                weekEndDate: try date(item["weekEndDate"]),
                netCents: int64(item["netCents"]) ?? 0,
                grossCents: int64(item["grossCents"])
            )
        }
        return FinanceRecords(
            loads: loads, fuel: fuel, expenses: expenses, maintenance: maintenance, paychecks: paychecks
        )
    }

    private func fuelRecord(_ item: JSON) throws -> FinanceFuel {
        FinanceFuel(
            id: string(item["id"]) ?? "",
            fillDate: try date(item["fillDate"]),
            totalCents: int64(item["totalCents"]) ?? 0,
            gallons: double(item["gallons"])
        )
    }

    private func totalsJSON(_ total: FinanceTotals) -> JSON {
        [
            "loadCount": total.loadCount, "grossCents": total.grossCents, "penaltiesCents": total.penaltiesCents,
            "miles": total.miles, "fuelCents": total.fuelCents, "otherExpensesCents": total.otherExpensesCents,
            "pendingExcludedCents": total.pendingExcludedCents,
            "reimbursedExcludedCents": total.reimbursedExcludedCents,
            "maintenanceCents": total.maintenanceCents, "estOperatingNetCents": total.estOperatingNetCents,
            "paychecksNetCents": total.paychecksNetCents, "paycheckCount": total.paycheckCount,
        ]
    }

    private func kpisJSON(_ kpis: FinanceKpis) -> JSON {
        [
            "mpgTenths": kpis.mpgTenths as Any, "fuelPerMileCents": kpis.fuelPerMileCents as Any,
            "grossPerMileCents": kpis.grossPerMileCents as Any, "costPerMileCents": kpis.costPerMileCents as Any,
            "netPerMileCents": kpis.netPerMileCents as Any, "avgPerLoadCents": kpis.avgPerLoadCents as Any,
            "bestWeekGrossCents": kpis.bestBucketGrossCents as Any, "operatingCostsCents": kpis.operatingCostsCents,
        ]
    }

    /// Every expected key must exist in `actual` with an equal value (numbers compared as Double).
    private func assertMatches(
        _ actual: JSON, _ expected: JSON, _ context: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        for (key, want) in expected {
            guard let got = actual[key] else {
                XCTFail("\(context): missing key \(key)", file: file, line: line)
                continue
            }
            XCTAssertTrue(same(got, want), "\(context).\(key): got \(got), want \(want)", file: file, line: line)
        }
    }

    private func same(_ lhs: Any, _ rhs: Any) -> Bool {
        let leftNil = lhs is NSNull || isNilOptional(lhs)
        let rightNil = rhs is NSNull || isNilOptional(rhs)
        if leftNil || rightNil { return leftNil && rightNil }
        if let left = unwrap(lhs) as? String, let right = unwrap(rhs) as? String { return left == right }
        if let left = numeric(unwrap(lhs)), let right = numeric(unwrap(rhs)) { return abs(left - right) < 1e-9 }
        return false
    }

    private func isNilOptional(_ value: Any) -> Bool {
        let mirror = Mirror(reflecting: value)
        return mirror.displayStyle == .optional && mirror.children.isEmpty
    }

    private func unwrap(_ value: Any) -> Any {
        let mirror = Mirror(reflecting: value)
        if mirror.displayStyle == .optional, let child = mirror.children.first { return child.value }
        return value
    }

    private func numeric(_ value: Any) -> Double? {
        switch value {
        case let number as Int: return Double(number)
        case let number as Int64: return Double(number)
        case let number as Double: return number
        case let number as NSNumber: return number.doubleValue
        default: return nil
        }
    }

    // MARK: - Ops

    private func periodWindows(_ input: JSON, _ expected: JSON) throws {
        for item in try XCTUnwrap(input["windows"] as? [JSON]) {
            let name = try XCTUnwrap(item["name"] as? String)
            let periodKind = try kind(item["kind"])
            let window = FinanceMetrics.window(
                kind: periodKind,
                anchor: try date(item["anchor"]),
                step: Int(int64(item["k"]) ?? 0),
                weekStart: try weekStart(item["weekStartDay"]),
                earliest: optionalDate(item["earliestRecord"]),
                latest: optionalDate(item["latestRecord"])
            )
            let want = try XCTUnwrap(expected[name] as? JSON)
            XCTAssertEqual(window.start.iso, want["start"] as? String, name)
            XCTAssertEqual(window.end.iso, want["end"] as? String, name)
            let prior = FinanceMetrics.prior(kind: periodKind, of: window)
            if let wantPrior = want["prior"] as? JSON {
                XCTAssertEqual(prior?.start.iso, wantPrior["start"] as? String, "\(name) prior")
                XCTAssertEqual(prior?.end.iso, wantPrior["end"] as? String, "\(name) prior")
            } else {
                XCTAssertNil(prior, "\(name) prior")
            }
        }
    }

    private func weekBuckets(_ input: JSON, _ expected: JSON) throws {
        let window = FinanceWindow(start: try date(input["start"]), end: try date(input["end"]))
        let buckets = FinanceMetrics.weekBuckets(window, weekStart: try weekStart(input["weekStartDay"]))
        let want = try XCTUnwrap(expected["buckets"] as? [JSON])
        XCTAssertEqual(buckets.count, want.count)
        XCTAssertEqual(buckets.count, Int(int64(expected["bucketCount"]) ?? -1))
        for (bucket, row) in zip(buckets, want) {
            XCTAssertEqual(bucket.weekStart.iso, row["weekStart"] as? String)
            XCTAssertEqual(bucket.weekEnd.iso, row["weekEnd"] as? String)
            XCTAssertEqual(bucket.from.iso, row["from"] as? String)
            XCTAssertEqual(bucket.to.iso, row["to"] as? String)
        }
        let covered = buckets.reduce(0) { $0 + $1.window.dayCount }
        XCTAssertEqual(covered, Int(int64(expected["coveredDays"]) ?? -1))
    }

    private func weeklyChart(_ input: JSON, _ expected: JSON) throws {
        let start = try weekStart(input["weekStartDay"])
        let window = FinanceMetrics.window(
            kind: try kind(input["kind"]), anchor: try date(input["anchor"]), step: 0, weekStart: start
        )
        XCTAssertEqual(window.start.iso, expected["start"] as? String)
        XCTAssertEqual(window.end.iso, expected["end"] as? String)
        let recs = try records(input["records"])
        let buckets = FinanceMetrics.chartBuckets(kind: .twelveWeeks, window: window, weekStart: start)
        XCTAssertEqual(buckets.count, Int(int64(expected["bucketCount"]) ?? -1))
        XCTAssertEqual(buckets.map(\.weekStart.iso), expected["bucketWeekStarts"] as? [String])
        let series = FinanceMetrics.grossByBucket(recs, buckets: buckets)
        XCTAssertEqual(series, (expected["grossByBucketCents"] as? [NSNumber])?.map(\.int64Value))
        let last = try XCTUnwrap(buckets.last)
        let lastCount = Int(int64(expected["lastBucketLoadCount"]) ?? -1)
        XCTAssertEqual(FinanceMetrics.loads(in: recs, last.window).count, lastCount)
        XCTAssertEqual(series.last, int64(expected["lastBucketGrossCents"]))
    }

    private func periodTotals(_ id: String, _ input: JSON, _ expected: JSON) throws {
        let recs = try records(input["records"])
        for query in try XCTUnwrap(input["queries"] as? [JSON]) {
            let name = try XCTUnwrap(query["name"] as? String)
            let window = FinanceWindow(start: try date(query["start"]), end: try date(query["end"]))
            let total = FinanceMetrics.totals(recs, window)
            assertMatches(totalsJSON(total), try XCTUnwrap(expected[name] as? JSON), "\(id).\(name)")
        }
    }

    private func editFuel(_ input: JSON, _ expected: JSON) throws {
        let initialRow = try XCTUnwrap(input["initial"] as? JSON)
        var fill = DieselFillRecord(
            fillDate: try date(initialRow["fillDate"]),
            addedAtMillis: int64(initialRow["addedAtMs"]) ?? 0,
            totalCents: int64(initialRow["totalCents"]) ?? 0
        )
        let edits = try XCTUnwrap(input["edits"] as? [JSON])
        let queries = try XCTUnwrap(input["periodQueries"] as? [JSON])
        for (index, edit) in edits.enumerated() {
            fill = fill.edited(
                totalCents: int64(edit["totalCents"]) ?? fill.totalCents,
                fillDate: optionalDate(edit["fillDate"])
            )
            let want = try XCTUnwrap(expected["afterEdit\(index + 1)"] as? JSON)
            XCTAssertEqual(fill.fillDate.iso, want["fillDate"] as? String)
            XCTAssertEqual(fill.addedAtMillis, int64(want["addedAtMs"]))
            XCTAssertEqual(fill.totalCents, int64(want["totalCents"]))
            let wantPeriods = try XCTUnwrap(expected["afterEdit\(index + 1)Periods"] as? JSON)
            let fuel = FinanceFuel(id: "F1", fillDate: fill.fillDate, totalCents: fill.totalCents)
            let recs = FinanceRecords(fuel: [fuel])
            for query in queries {
                let name = try XCTUnwrap(query["name"] as? String)
                let window = FinanceWindow(start: try date(query["start"]), end: try date(query["end"]))
                let want = try XCTUnwrap(wantPeriods[name] as? JSON)
                assertMatches(totalsJSON(FinanceMetrics.totals(recs, window)), want, name)
            }
        }
    }

    private func expenseSummary(_ input: JSON, _ expected: JSON) throws {
        let recs = try records(input["records"])
        let window = FinanceWindow(start: try date(input["start"]), end: try date(input["end"]))
        let summary = FinanceMetrics.expenseSummary(recs.expenses, window)
        let total = FinanceMetrics.totals(recs, window)
        let tax = FinanceMetrics.taxDeductions(recs, year: window.start.year)
        assertMatches([
            "myCostCents": summary.myCostCents, "pendingCents": summary.pendingCents,
            "reimbursedCents": summary.reimbursedCents, "totalLoggedCents": summary.totalLoggedCents,
            "entryCount": summary.entryCount, "estOperatingNetCents": total.estOperatingNetCents,
            "taxDeductibleMiscCents": tax.miscCents,
        ], expected.filter { $0.key != "byCategoryAllStatusesCents" }, "expenseSummary")
        let byCategory = try XCTUnwrap(expected["byCategoryAllStatusesCents"] as? JSON)
        XCTAssertEqual(byCategory.count, summary.byCategoryAllStatusesCents.count)
        for (key, value) in byCategory {
            let category = try XCTUnwrap(ExpenseCategory(rawValue: key))
            XCTAssertEqual(summary.byCategoryAllStatusesCents[category], int64(value), key)
        }
    }

    private func netAndKpis(_ input: JSON, _ expected: JSON) throws {
        let recs = try records(input["records"])
        let window = FinanceWindow(start: try date(input["start"]), end: try date(input["end"]))
        let buckets = FinanceMetrics.weekBuckets(window, weekStart: try weekStart(input["weekStartDay"]))
        var actual = totalsJSON(FinanceMetrics.totals(recs, window))
        actual.merge(kpisJSON(FinanceMetrics.kpis(recs, window, buckets: buckets))) { _, new in new }
        assertMatches(actual, expected, "netAndKpis")
    }

    private func kpiScenarios(_ input: JSON, _ expected: JSON) throws {
        let start = try weekStart(input["weekStartDay"])
        for scenario in try XCTUnwrap(input["scenarios"] as? [JSON]) {
            let name = try XCTUnwrap(scenario["name"] as? String)
            let recs = try records(scenario["records"])
            let window = FinanceWindow(start: try date(scenario["start"]), end: try date(scenario["end"]))
            var actual = totalsJSON(FinanceMetrics.totals(recs, window))
            let kpis = FinanceMetrics.kpis(recs, window, buckets: FinanceMetrics.weekBuckets(window, weekStart: start))
            actual.merge(kpisJSON(kpis)) { _, new in new }
            assertMatches(actual, try XCTUnwrap(expected[name] as? JSON), name)
        }
    }

    private func deltaVsPrior(_ input: JSON, _ expected: JSON) throws {
        let start = try weekStart(input["weekStartDay"])
        let recs = try records(input["records"])
        let periodKind = try kind(input["kind"])
        let window = FinanceMetrics.window(
            kind: periodKind, anchor: try date(input["anchor"]), step: Int(int64(input["k"]) ?? 0), weekStart: start
        )
        let prior = try XCTUnwrap(FinanceMetrics.prior(kind: periodKind, of: window))
        let net = FinanceMetrics.totals(recs, window).estOperatingNetCents
        let priorNet = FinanceMetrics.totals(recs, prior).estOperatingNetCents
        assertMatches([
            "periodStart": window.start.iso, "periodEnd": window.end.iso,
            "priorStart": prior.start.iso, "priorEnd": prior.end.iso,
            "netCents": net, "priorNetCents": priorNet,
            "deltaTenthsPercent": FinanceMetrics.deltaTenthsPercent(net: net, priorNet: priorNet) as Any,
        ], expected.filter { $0.key != "extraResults" }, "delta")
        let extras = try XCTUnwrap(expected["extraResults"] as? JSON)
        for extra in input["extra"] as? [JSON] ?? [] {
            let name = try XCTUnwrap(extra["name"] as? String)
            let extraKind = try kind(extra["kind"])
            let extraWindow = FinanceMetrics.window(
                kind: extraKind, anchor: try date(extra["anchor"]), step: Int(int64(extra["k"]) ?? 0), weekStart: start
            )
            let extraPrior = FinanceMetrics.prior(kind: extraKind, of: extraWindow)
            let extraNet = FinanceMetrics.totals(recs, extraWindow).estOperatingNetCents
            let extraPriorNet = extraPrior.map { FinanceMetrics.totals(recs, $0).estOperatingNetCents } ?? 0
            let delta = extraPrior == nil
                ? nil : FinanceMetrics.deltaTenthsPercent(net: extraNet, priorNet: extraPriorNet)
            assertMatches(["deltaTenthsPercent": delta as Any], try XCTUnwrap(extras[name] as? JSON), name)
        }
        XCTAssertNil(FinanceMetrics.prior(kind: .all, of: window), "All has no prior")
    }

    private func goalEarned(_ input: JSON, _ expected: JSON) throws {
        let gross = int64(input["grossCents"]) ?? 0
        let diesel = int64(input["dieselCents"]) ?? 0
        let other = int64(input["otherExpensesCents"]) ?? 0
        let maintenance = int64(input["maintenanceCents"]) ?? 0
        let penalties = int64(input["penaltiesCents"]) ?? 0
        let fixed = int64(input["fixedCostsCents"]) ?? 0
        let thresholds = try XCTUnwrap(expected["breakevenThresholdCents"] as? JSON)
        for basis in GoalBasis.allCases {
            let earned = FinanceMetrics.goalEarned(
                basis: basis, grossCents: gross, dieselCents: diesel, otherExpensesCents: other,
                maintenanceCents: maintenance, penaltiesCents: penalties
            )
            XCTAssertEqual(earned, int64(expected[basis.rawValue]), basis.rawValue)
            XCTAssertEqual(
                FinanceMetrics.breakevenThreshold(basis: basis, fixedCostsCents: fixed, dieselCents: diesel),
                int64(thresholds[basis.rawValue]), basis.rawValue
            )
        }
        XCTAssertEqual(GoalBasis(saved: "somethingNew"), .gross)
    }

    private func taxDeductions(_ input: JSON, _ expected: JSON) throws {
        let recs = try records(input["records"])
        for year in try XCTUnwrap(input["years"] as? [NSNumber]).map(\.intValue) {
            let tax = FinanceMetrics.taxDeductions(recs, year: year)
            assertMatches(
                ["dieselCents": tax.dieselCents, "miscCents": tax.miscCents, "maintenanceCents": tax.maintenanceCents],
                try XCTUnwrap(expected[String(year)] as? JSON), "tax \(year)"
            )
        }
    }

    private func localDateStability(_ input: JSON, _ expected: JSON) throws {
        let expense = try XCTUnwrap(input["expense"] as? JSON)
        let stored = try XCTUnwrap(expense["date"] as? String)
        let window = FinanceWindow(start: try date(input["periodStart"]), end: try date(input["periodEnd"]))
        for zoneName in try XCTUnwrap(input["deviceZones"] as? [String]) {
            let zone = try XCTUnwrap(TimeZone(identifier: zoneName))
            // The row is read back through the backup rules in this zone; the stored string wins.
            let parsed = try XCTUnwrap(ExpenseRecordRules.parseBackupDate(
                rawString: stored, rawEpochMillis: nil, zone: zone, createdAtMillis: int64(expense["createdAtMs"])
            ))
            let want = try XCTUnwrap(expected[zoneName] as? JSON)
            XCTAssertEqual(parsed.iso, want["date"] as? String, zoneName)
            XCTAssertEqual(window.contains(parsed), want["inPeriod"] as? Bool, zoneName)
            XCTAssertEqual(parsed.year, (want["taxYear"] as? NSNumber)?.intValue, zoneName)
            XCTAssertEqual(parsed.iso, want["displayIso"] as? String, zoneName)
        }
    }

    private func legacyMigration(_ input: JSON, _ expected: JSON) throws {
        let dates = try XCTUnwrap(expected["dates"] as? JSON)
        for row in try XCTUnwrap(input["dates"] as? [JSON]) {
            let name = try XCTUnwrap(row["name"] as? String)
            let zone = try XCTUnwrap(TimeZone(identifier: try XCTUnwrap(row["zone"] as? String)))
            let millis = try XCTUnwrap(int64(row["instantMs"]))
            let local = LegacyExpenseMigration.localDate(epochMillis: millis, zone: zone)
            XCTAssertEqual(local, dates[name] as? String, name)
        }
        let amounts = try XCTUnwrap(input["amounts"] as? [JSON]).map { double($0["legacyDollars"]) ?? -1 }
        let cents = amounts.map(LegacyExpenseMigration.cents(fromDollars:))
        XCTAssertEqual(cents, (expected["amountsCents"] as? [NSNumber])?.map(\.int64Value))
    }

    private func parseBackupDate(_ input: JSON, _ expected: JSON) throws {
        for row in try XCTUnwrap(input["rows"] as? [JSON]) {
            let name = try XCTUnwrap(row["name"] as? String)
            let zone = try XCTUnwrap(TimeZone(identifier: try XCTUnwrap(row["zone"] as? String)))
            let parsed = ExpenseRecordRules.parseBackupDate(
                rawString: string(row["rawString"]),
                rawEpochMillis: int64(row["rawEpochMs"]),
                zone: zone,
                createdAtMillis: int64(row["createdAtMs"])
            )
            XCTAssertEqual(parsed?.iso, expected[name] as? String, name)
        }
    }

    private func receiptName(_ input: JSON, _ expected: JSON) throws {
        let paths = try XCTUnwrap(input["cases"] as? [JSON]).map { string($0["path"]) }
        let names = try XCTUnwrap(expected["names"] as? [Any])
        XCTAssertEqual(paths.count, names.count)
        for (path, want) in zip(paths, names) {
            XCTAssertEqual(ExpenseRecordRules.receiptName(path), want as? String, path ?? "nil")
        }
        let precedence = try XCTUnwrap(input["precedence"] as? JSON)
        XCTAssertEqual(
            ExpenseRecordRules.receiptName(
                fileName: string(precedence["receiptFileName"]), photoPath: string(precedence["receiptPhotoPath"])
            ),
            expected["precedenceResult"] as? String
        )
    }

    private func modelJSON(_ model: ExpenseBackupModel) -> JSON {
        [
            "amountCents": model.amountCents, "description": model.description, "dateIso": model.date.iso,
            "category": model.category.rawValue, "reimbStatus": model.reimbStatus.rawValue,
            "loadId": model.loadId as Any, "receiptFileName": model.receiptFileName as Any,
            "createdAtMs": model.createdAtMillis, "updatedAtMs": model.updatedAtMillis,
        ]
    }

    private func backupRoundTrip(_ input: JSON, _ expected: JSON) throws {
        let zone = try XCTUnwrap(TimeZone(identifier: try XCTUnwrap(input["iosDeviceZone"] as? String)))
        let androidRows = try XCTUnwrap(input["androidRows"] as? [JSON])
        // Android file -> iOS import (real codec).
        let file = try JSONSerialization.data(
            withJSONObject: ["schemaVersion": 2, "version": 2, "loads": [], "miscExpenses": androidRows]
        )
        let imported = try BackupDataCodec.decode(String(decoding: file, as: UTF8.self))
        let models = try XCTUnwrap(imported.miscExpenses).map { ExpenseBackupModel(row: $0, zone: zone) }
        let wantModels = try XCTUnwrap(expected["iosModels"] as? [JSON])
        XCTAssertEqual(models.count, wantModels.count)
        for (model, want) in zip(models, wantModels) { assertMatches(modelJSON(model), want, "iosModel") }
        // iOS export (real codec), then the Android side reads it back.
        let rows = models.enumerated().map { index, model in
            model.backupRow(id: index + 1, uuid: UUID().uuidString)
        }
        let exportJSON = BackupDataCodec.encode(BackupData(miscExpenses: rows))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(exportJSON.utf8)) as? JSON)
        let exported = try XCTUnwrap(root["miscExpenses"] as? [JSON])
        let wantExport = try XCTUnwrap(expected["iosExportRows"] as? [JSON])
        let required = try XCTUnwrap(expected["oldReaderRequiredKeys"] as? [String])
        for (row, want) in zip(exported, wantExport) {
            var comparable = row
            if comparable["loadId"] == nil { comparable["loadId"] = NSNull() }
            assertMatches(comparable, want, "iosExport")
            for key in required { XCTAssertNotNil(row[key], "old reader key \(key)") }
            XCTAssertFalse((row["uuid"] as? String ?? "").isEmpty)
            XCTAssertGreaterThan(int64(row["id"]) ?? 0, 0)
        }
        let reimported = try XCTUnwrap(try BackupDataCodec.decode(exportJSON).miscExpenses)
            .map { ExpenseBackupModel(row: $0, zone: zone) }
        let wantAfter = try XCTUnwrap(expected["androidModelsAfterRoundTrip"] as? [JSON])
        for (model, want) in zip(reimported, wantAfter) { assertMatches(modelJSON(model), want, "roundTrip") }
    }

    private func expenseCsv(_ input: JSON, _ expected: JSON) throws {
        let refs = input["loadRefs"] as? [String: String] ?? [:]
        let rows = try XCTUnwrap(input["expenses"] as? [JSON]).map { item in
            ExpenseRecordRules.CsvRow(
                date: try date(item["date"]),
                createdAtMillis: int64(item["createdAtMs"]) ?? 0,
                category: ExpenseCategory(raw: string(item["category"])),
                description: string(item["description"]) ?? "",
                amountCents: int64(item["amountCents"]) ?? 0,
                reimbStatus: ReimbursementStatus(raw: string(item["reimbStatus"])),
                loadRef: string(item["loadId"]).flatMap { refs[$0] },
                receiptFileName: string(item["receiptFileName"])
            )
        }
        XCTAssertEqual(ExpenseRecordRules.csvText(rows), expected["text"] as? String)
        let data = ExpenseRecordRules.csvData(rows)
        XCTAssertEqual(Array(data.prefix(3)), (expected["bom"] as? Bool ?? false) ? [0xEF, 0xBB, 0xBF] : [])
        let names = try XCTUnwrap(input["periodFile"] as? [JSON]).map { item in
            ExpenseRecordRules.csvFileName(
                kind: try kind(item["kind"]),
                window: FinanceWindow(start: try date(item["start"]), end: try date(item["end"])),
                today: try date(item["today"])
            )
        }
        XCTAssertEqual(names, expected["fileNames"] as? [String])
    }
}
