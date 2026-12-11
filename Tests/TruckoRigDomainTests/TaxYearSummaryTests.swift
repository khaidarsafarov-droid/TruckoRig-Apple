import Foundation
import XCTest
@testable import TruckoRigDomain

/// Screen-level tax rules (Android `TaxTrackerViewModel.compute`).
final class TaxYearSummaryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = testTimeZone
        return calendar
    }

    private func day(_ iso: String) throws -> FinanceDate { try XCTUnwrap(FinanceDate(iso: iso)) }

    func testYearBoundaryLoadKeepsDecemberDays() throws {
        // Dec 29 – Jan 3: the reporting week-year is 2027, but Dec 29–31 are 2026 per diem.
        let load = LoadSummary.spanning(rate: 3_000, from: makeDate(2026, 12, 29), to: makeDate(2027, 1, 3))
        let summary = TaxYearSummary.compute(
            records: FinanceRecords(),
            loads: [load],
            year: 2026,
            profile: TaxSettings(),
            overrides: PerDiemOverrideSnapshot(),
            today: makeDate(2027, 2, 1),
            calendar: calendar
        )
        XCTAssertEqual(summary.perDiemDates, ["2026-12-29", "2026-12-30", "2026-12-31"])
        XCTAssertEqual(summary.perDiem.deductibleCents, 19_200)
        let next = TaxYearSummary.compute(
            records: FinanceRecords(),
            loads: [load],
            year: 2027,
            profile: TaxSettings(),
            overrides: PerDiemOverrideSnapshot(),
            today: makeDate(2027, 2, 1),
            calendar: calendar
        )
        XCTAssertEqual(next.perDiemDates, ["2027-01-01", "2027-01-02", "2027-01-03"])
    }

    func testMissingGrossFallbackDefaultsOnUntilTheDriverDecides() throws {
        let records = FinanceRecords(paychecks: [
            FinancePaycheck(id: "p1", weekEndDate: try day("2026-03-07"), netCents: 150_000, grossCents: 250_000),
            FinancePaycheck(id: "p2", weekEndDate: try day("2026-03-14"), netCents: 140_000, grossCents: nil),
        ])
        func compute(_ profile: TaxSettings) -> TaxYearSummary {
            TaxYearSummary.compute(
                records: records, loads: [], year: 2026, profile: profile,
                overrides: PerDiemOverrideSnapshot(), today: makeDate(2026, 6, 1), calendar: calendar
            )
        }
        let undecided = compute(TaxSettings())
        XCTAssertTrue(undecided.allowNetFallback)
        XCTAssertEqual(undecided.income.incomeCents, 390_000)
        let strict = compute(TaxSettings(allowNetFallback: false))
        XCTAssertEqual(strict.income.incomeCents, 250_000)
        XCTAssertEqual(strict.income.missingGrossCount, 1)
    }

    func testW2IsSummaryOnlyAndAuthorityIsInferredFromLoads() throws {
        let records = FinanceRecords(loads: [
            FinanceLoad(id: "l1", tripId: "l1", loadDate: try day("2026-02-01"), rateCents: 500_000, loadedMiles: 900),
        ])
        let inferred = TaxYearSummary.compute(
            records: records, loads: [], year: 2026, profile: TaxSettings(),
            overrides: PerDiemOverrideSnapshot(), today: makeDate(2026, 6, 1), calendar: calendar
        )
        XCTAssertEqual(inferred.driverType, .ownerOperatorAuthority)
        XCTAssertTrue(inferred.driverTypeInferred)
        XCTAssertEqual(inferred.income.incomeCents, 500_000)
        let w2 = TaxYearSummary.compute(
            records: records, loads: [], year: 2026, profile: TaxSettings(driverType: .companyW2),
            overrides: PerDiemOverrideSnapshot(), today: makeDate(2026, 6, 1), calendar: calendar
        )
        XCTAssertTrue(w2.summaryOnly)
        XCTAssertEqual(w2.result.totalEstimatedTaxCents, 0)
    }
}
