import XCTest
@testable import TruckoRigDomain

/// Paycheck screen redesign (Gemini review 1–8): ledger math, missing weeks, duplicates, the
/// loads check, CSV export, parser fields and the backup fields shared with Android.
final class PaycheckRedesignTests: XCTestCase {

    private let trucking = TruckingWeek(weekStart: .sunday, timeZone: TimeZone(identifier: "UTC") ?? .current)

    private func day(_ year: Int, _ month: Int, _ dayOfMonth: Int, hour: Int = 12) -> Date {
        let components = DateComponents(year: year, month: month, day: dayOfMonth, hour: hour)
        return trucking.calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    private func week(_ year: Int, _ month: Int, _ dayOfMonth: Int) -> WeekRef {
        trucking.week(for: day(year, month, dayOfMonth))
    }

    private func item(
        _ id: String,
        _ week: WeekRef,
        net: Double,
        gross: Double? = nil,
        deductions: Double? = nil,
        miles: Double? = nil
    ) -> PaycheckFigures {
        PaycheckFigures(
            id: id,
            week: week,
            depositDate: trucking.endDate(of: week) ?? Date(),
            net: net,
            gross: gross,
            deductions: deductions,
            miles: miles
        )
    }

    // MARK: - 3. Net per mile and totals

    func testNetPerMileUsesOnlyPaychecksWithMiles() {
        let summary = PaycheckLedger.summary([
            item("a", week(2026, 12, 6), net: 2000, gross: 2600, miles: 1000),
            item("b", week(2026, 11, 29), net: 1000),
            item("c", week(2026, 11, 22), net: 1500, miles: 0),
        ])
        XCTAssertEqual(summary.count, 3)
        XCTAssertEqual(summary.net, 4500, accuracy: 0.001)
        XCTAssertEqual(summary.gross, 2600, accuracy: 0.001)
        XCTAssertEqual(summary.miles, 1000, accuracy: 0.001)
        XCTAssertEqual(summary.netPerMile ?? 0, 2.0, accuracy: 0.0001)
        XCTAssertEqual(summary.missingGross, 2)
        XCTAssertEqual(summary.deductions, 600, accuracy: 0.001)
        XCTAssertNil(PaycheckLedger.netPerMile(net: 1000, miles: nil))
        XCTAssertNil(PaycheckLedger.netPerMile(net: 1000, miles: 0))
        XCTAssertEqual(PaycheckLedger.netPerMile(net: 4180.55, miles: 2640) ?? 0, 1.5835, accuracy: 0.0001)
        XCTAssertNil(PaycheckLedger.summary([item("d", week(2026, 12, 6), net: 900)]).netPerMile)
    }

    func testDeductionsPreferTheStoredValueThenGrossMinusNet() {
        let current = week(2026, 12, 6)
        XCTAssertEqual(PaycheckLedger.effectiveDeductions(item("a", current, net: 2500, gross: 3000)) ?? 0, 500)
        XCTAssertEqual(
            PaycheckLedger.effectiveDeductions(item("b", current, net: 2500, gross: 3000, deductions: 400)) ?? 0,
            400
        )
        XCTAssertNil(PaycheckLedger.effectiveDeductions(item("c", current, net: 2500)))
        XCTAssertNil(PaycheckLedger.effectiveDeductions(item("d", current, net: 2500, gross: 2400)))
    }

    // MARK: - 5. Periods

    func testPeriodsBucketByPayPeriodEnd() {
        let now = day(2026, 12, 11)
        let items = [
            item("dec", week(2026, 12, 6), net: 1),
            item("nov", week(2026, 11, 15), net: 1),
            item("jul", week(2026, 7, 5), net: 1),
            item("last", week(2025, 12, 14), net: 1),
            // Dec 28 2025 – Jan 3 2026 ends in 2026, so it belongs to 2026.
            item("split", week(2025, 12, 28), net: 1),
        ]
        func ids(_ period: PaycheckPeriod, _ offset: Int = 0) -> Set<String> {
            Set(PaycheckLedger.filter(items, period: period, offset: offset, now: now, trucking: trucking).map(\.id))
        }
        XCTAssertEqual(ids(.week), ["dec"])
        XCTAssertEqual(ids(.week, -1), [])
        XCTAssertEqual(ids(.month), ["dec"])
        XCTAssertEqual(ids(.month, -1), ["nov"])
        XCTAssertEqual(ids(.quarter), ["dec", "nov"])
        XCTAssertEqual(ids(.quarter, -1), ["jul"])
        XCTAssertEqual(ids(.ytd), ["dec", "nov", "jul", "split"])
        XCTAssertEqual(ids(.ytd, -1), ["last"])
        XCTAssertEqual(ids(.all), ["dec", "nov", "jul", "last", "split"])
        XCTAssertNil(PaycheckLedger.interval(for: .all, now: now, trucking: trucking))
    }

    // MARK: - 4. Missing weeks and off duty

    func testMissingWeeksStartAtTheFirstPaycheckAndSkipTheCurrentWeek() {
        let now = day(2026, 12, 11)
        let paid = [week(2026, 11, 15), week(2026, 11, 29)]
        XCTAssertEqual(
            PaycheckLedger.missingWeeks(paid: paid, offDuty: [], now: now, trucking: trucking),
            [week(2026, 11, 22)]
        )
        XCTAssertEqual(
            PaycheckLedger.missingWeeks(paid: paid, offDuty: ["2026-11-22"], now: now, trucking: trucking),
            []
        )
        XCTAssertEqual(PaycheckLedger.missingWeeks(paid: [], offDuty: [], now: now, trucking: trucking), [])
        XCTAssertEqual(
            PaycheckLedger.missingWeeks(paid: [week(2026, 12, 6)], offDuty: [], now: now, trucking: trucking),
            []
        )
        let gaps = PaycheckLedger.missingWeeks(paid: [week(2026, 11, 1)], offDuty: [], now: now, trucking: trucking)
        XCTAssertEqual(gaps, [week(2026, 11, 29), week(2026, 11, 22), week(2026, 11, 15), week(2026, 11, 8)])
    }

    func testOffDutyKeysAreTheWeekStartDay() {
        let current = week(2026, 12, 9)
        XCTAssertEqual(PaycheckOffDuty.key(for: current, trucking: trucking), "2026-12-06")
        XCTAssertEqual(PaycheckOffDuty.week(forKey: "2026-12-06", trucking: trucking), current)
        XCTAssertTrue(PaycheckOffDuty.isWeekKey("2026-12-06"))
        XCTAssertFalse(PaycheckOffDuty.isWeekKey("2026-13-01"))
        XCTAssertFalse(PaycheckOffDuty.isWeekKey("2026-1-01"))
        XCTAssertFalse(PaycheckOffDuty.isWeekKey("abc"))
        let monday = TruckingWeek(weekStart: .monday, timeZone: TimeZone(identifier: "UTC") ?? .current)
        XCTAssertEqual(PaycheckOffDuty.key(for: monday.week(for: day(2026, 12, 9)), trucking: monday), "2026-12-07")
    }

    // MARK: - 6. Duplicate warning

    func testDuplicateWarningFindsOtherPaychecksOfTheSameWeek() {
        let current = week(2026, 12, 6)
        let items = [
            item("a", current, net: 1),
            item("b", current, net: 2),
            item("c", week(2026, 11, 29), net: 3),
        ]
        XCTAssertEqual(PaycheckLedger.duplicates(of: current, excluding: "a", in: items).map(\.id), ["b"])
        XCTAssertEqual(PaycheckLedger.duplicates(of: current, excluding: nil, in: items).map(\.id), ["a", "b"])
        XCTAssertEqual(PaycheckLedger.duplicates(of: week(2026, 11, 22), excluding: nil, in: items), [])
        XCTAssertEqual(PaycheckLedger.duplicates(of: week(2026, 11, 29), excluding: "c", in: items), [])
    }

    // MARK: - 4. Loads check

    func testLoadsCheckToleranceIsTwentyFiveDollarsOrTwoPercent() {
        XCTAssertEqual(PaycheckLedger.reconcile(gross: 1000, loadsTotal: 0, loadsCount: 0), .noLoads)
        let check = { (gross: Double?, total: Double, count: Int) in
            PaycheckLedger.reconcile(gross: gross, loadsTotal: total, loadsCount: count)
        }
        XCTAssertEqual(check(nil, 900, 2), .noGross(loads: 2, total: 900))
        XCTAssertEqual(check(1020, 1000, 1), .matches(loads: 1, total: 1000))
        XCTAssertEqual(check(4910, 5000, 3), .matches(loads: 3, total: 5000))
        XCTAssertEqual(
            PaycheckLedger.reconcile(gross: 4710, loadsTotal: 5000, loadsCount: 3),
            .differs(loads: 3, total: 5000, difference: -290)
        )
        XCTAssertEqual(
            PaycheckLedger.reconcile(gross: 1030, loadsTotal: 1000, loadsCount: 1),
            .differs(loads: 1, total: 1000, difference: 30)
        )
    }

    // MARK: - 8. CSV export

    func testCSVHasAHeaderQuotedFieldsAndATotalsRow() {
        var first = item("a", week(2026, 12, 6), net: 4180.55, gross: 5320, deductions: 1139.45, miles: 2640)
        first.company = "Landstar, Inc"
        first.notes = #"said "thanks""#
        first.sourceFileName = "receipts/settlement-w50.pdf"
        var second = item("b", week(2026, 11, 29), net: 1000)
        second.notes = "=HYPERLINK(1)"
        let csv = PaycheckLedger.csv([first, second], trucking: trucking)
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines[0], PaycheckLedger.csvHeader.joined(separator: ","))
        XCTAssertTrue(lines[1].hasPrefix("2026-11-29,2026-12-05,"), lines[1])
        XCTAssertTrue(lines[1].contains("'=HYPERLINK(1)"), lines[1])
        XCTAssertTrue(lines[2].contains(#""Landstar, Inc""#), lines[2])
        XCTAssertTrue(lines[2].contains(#""said ""thanks""""#), lines[2])
        XCTAssertTrue(lines[2].contains("5320.00,1139.45,4180.55,2640,1.58"), lines[2])
        XCTAssertTrue(lines[2].contains("settlement-w50.pdf"), lines[2])
        XCTAssertFalse(lines[2].contains("receipts/"), lines[2])
        XCTAssertTrue(lines[3].hasPrefix("Total,,2,"), lines[3])
        XCTAssertTrue(lines[3].contains("5180.55"), lines[3])
        XCTAssertTrue(csv.hasSuffix("\r\n"))
    }

    // MARK: - 3. Parser fields

    func testParserReadsMilesSettlementDateAndCarrier() throws {
        let text = """
        Driver Settlement
        Carrier: Landstar Ranger Inc
        Settlement Date: 12/15/2026
        Pay Period: 12/06/2026 - 12/12/2026
        Total Miles: 2,640
        Gross Pay: $5,320.00
        Total Deductions: $1,139.45
        Net Pay: $4,180.55
        """
        let parsed = try XCTUnwrap(PaycheckTextParser.parse(text, defaultYear: 2026))
        XCTAssertEqual(parsed.netAmount, 4180.55, accuracy: 0.001)
        XCTAssertEqual(parsed.grossAmount ?? 0, 5320, accuracy: 0.001)
        XCTAssertEqual(parsed.deductionsAmount ?? 0, 1139.45, accuracy: 0.001)
        XCTAssertEqual(parsed.miles ?? 0, 2640, accuracy: 0.001)
        XCTAssertEqual(parsed.settlementDate, "2026-12-15")
        XCTAssertEqual(parsed.company, "Landstar Ranger Inc")
        XCTAssertEqual(parsed.weekStartDate, "2026-12-06")
    }

    func testParserLeavesMissingFieldsEmpty() throws {
        let parsed = try XCTUnwrap(PaycheckTextParser.parse("Net Pay: $1,250.00", defaultYear: 2026))
        XCTAssertNil(parsed.miles)
        XCTAssertNil(parsed.settlementDate)
        XCTAssertNil(parsed.company)
    }

    func testStatementDatesParseToNoon() {
        let date = PaycheckDates.day(fromISO: "2026-12-15", calendar: trucking.calendar)
        XCTAssertEqual(date, day(2026, 12, 15))
        XCTAssertNil(PaycheckDates.day(fromISO: "2026-15-01"))
        XCTAssertEqual(PaycheckDates.defaultPayDate(for: week(2026, 12, 6), trucking: trucking), day(2026, 12, 12))
    }

    // MARK: - 2. Backup fields

    func testNewPaycheckFieldsRoundTrip() throws {
        let backup = BackupData(
            schemaVersion: 2,
            version: 2,
            exportedAt: 1,
            accountId: "user-abc",
            paychecks: [
                BackupPaycheck(
                    id: 7,
                    weekNumber: 50,
                    year: 2026,
                    weekLabel: "Dec 6 – Dec 12",
                    weekStartDate: "2026-12-06",
                    weekEndDate: "2026-12-12",
                    grossAmountCents: 532_000,
                    netAmountCents: 418_055,
                    addedAt: 1_765_800_000_000,
                    company: "Landstar",
                    notes: "fuel advance",
                    depositDate: 1_765_790_000_000,
                    deductions: 1139.45,
                    miles: 2640,
                    settlementDate: 1_765_780_000_000
                ),
            ],
            paycheckOffDutyWeeks: ["2026-11-22"]
        )
        let json = BackupDataCodec.encode(backup)
        XCTAssertTrue(json.contains(#""company":"Landstar""#), json)
        XCTAssertTrue(json.contains(#""notes":"fuel advance""#), json)
        XCTAssertTrue(json.contains(#""depositDate":1765790000000"#), json)
        XCTAssertTrue(json.contains(#""deductions":1139.45"#), json)
        XCTAssertTrue(json.contains(#""miles":2640.0"#), json)
        XCTAssertTrue(json.contains(#""settlementDate":1765780000000"#), json)
        XCTAssertTrue(json.contains(#""paycheckOffDutyWeeks":["2026-11-22"]"#), json)
        XCTAssertEqual(try BackupDataCodec.decode(json), backup)
    }

    /// What Android writes: deductions may be boxed `Money`, off-duty weeks may carry junk.
    func testAndroidStyleBackupDecodes() throws {
        let json = """
        {"schemaVersion":2,"version":2,"exportedAt":5,"accountId":"user-abc","loads":[],
        "paychecks":[{"id":3,"weekNumber":50,"year":2026,"weekLabel":"Week 50","weekStartDate":"2026-12-06",
        "weekEndDate":"2026-12-12","grossAmount":{"cents":532000},"netAmount":418055,"rawExtractedText":"",
        "addedAt":1765900000000,"company":"Landstar","notes":"n","depositDate":1765790000000,
        "deductions":{"cents":113945},"miles":2640.0,"settlementDate":1765780000000,"futureField":true}],
        "diesel":[],"maintenanceTasks":[],"maintenanceArchive":[],
        "paycheckOffDutyWeeks":["2026-11-22",5,"bad","2026-11-22","2026-11-08"]}
        """
        let decoded = try BackupDataCodec.decode(json)
        let paycheck = try XCTUnwrap(decoded.paychecks.first)
        XCTAssertEqual(paycheck.company, "Landstar")
        XCTAssertEqual(paycheck.notes, "n")
        XCTAssertEqual(paycheck.depositDate, 1_765_790_000_000)
        XCTAssertEqual(paycheck.deductions ?? 0, 1139.45, accuracy: 0.001)
        XCTAssertEqual(paycheck.miles ?? 0, 2640, accuracy: 0.001)
        XCTAssertEqual(paycheck.settlementDate, 1_765_780_000_000)
        XCTAssertEqual(paycheck.addedAt, 1_765_900_000_000)
        XCTAssertEqual(decoded.paycheckOffDutyWeeks, ["2026-11-08", "2026-11-22"])
    }

    func testOldBackupKeepsThePhonesOffDutyWeeks() throws {
        let old = """
        {"schemaVersion":2,"version":2,"exportedAt":5,"accountId":"user-abc","loads":[],
        "paychecks":[{"id":3,"weekNumber":50,"year":2026,"weekLabel":"Week 50","weekStartDate":"2026-12-06",
        "weekEndDate":"2026-12-12","netAmount":100000,"rawExtractedText":"","addedAt":1765900000000}],
        "diesel":[]}
        """
        let decoded = try BackupDataCodec.decode(old)
        let paycheck = try XCTUnwrap(decoded.paychecks.first)
        XCTAssertNil(paycheck.company)
        XCTAssertNil(paycheck.depositDate)
        XCTAssertNil(paycheck.deductions)
        XCTAssertNil(paycheck.miles)
        XCTAssertNil(decoded.paycheckOffDutyWeeks)
        XCTAssertFalse(BackupDataCodec.encode(decoded).contains("paycheckOffDutyWeeks"))

        let phone = BackupJournal(paycheckOffDutyWeeks: ["2026-11-01"])
        guard case .replaced(let kept) = BackupDataCodec.restore(
            decoded, onto: phone, activeAccountId: "user-abc", allowUnboundAccount: true
        ) else { return XCTFail("restore rejected") }
        XCTAssertEqual(kept.paycheckOffDutyWeeks, ["2026-11-01"])

        var withWeeks = decoded
        withWeeks.paycheckOffDutyWeeks = ["2026-11-22"]
        guard case .replaced(let replaced) = BackupDataCodec.restore(
            withWeeks, onto: phone, activeAccountId: "user-abc", allowUnboundAccount: true
        ) else { return XCTFail("restore rejected") }
        XCTAssertEqual(replaced.paycheckOffDutyWeeks, ["2026-11-22"])
    }
}
