import Foundation
import XCTest
@testable import TruckoRigDomain

/// Backup `taxProfile`, `taxPayments` and `rateMapPrefs`: same keys and rules as Android
/// `BackupTaxModels` (absent = keep the phone's; payments present = replace all valid rows).
final class BackupTaxFieldsTests: XCTestCase {
    private let androidJSON = """
    {"schemaVersion":2,"version":2,"exportedAt":1,"accountId":"acc","loads":[],"paychecks":[],"diesel":[],
    "maintenanceTasks":[],"maintenanceArchive":[],
    "taxProfile":{"driverType":"owner_operator_authority","filingStatus":"married_joint",
    "allowNetFallbackOnMissingGross":false,"quarterlyMode":"safe_harbor",
    "priorYearTaxCentsByYear":{"2025":1234500},"priorYearHighAgiByYear":{"2025":true}},
    "taxPayments":[{"id":"p1","taxYear":2026,"quarter":1,"amountCents":300000,"paidDate":"2026-04-15",
    "confirmationNote":"EFTPS"},{"id":"","taxYear":2026,"quarter":2,"amountCents":1,"paidDate":"2026-06-15"},
    {"id":"p3","taxYear":2026,"quarter":5,"amountCents":1,"paidDate":"2026-06-15"}],
    "rateMapPrefs":{"direction":"inbound","period":"quarter","milesBasis":"loaded_only","selectedState":" tx "}}
    """

    func testDecodesAndroidFields() throws {
        let backup = try BackupDataCodec.decode(androidJSON)
        let settings = try XCTUnwrap(backup.taxProfile).settings
        XCTAssertEqual(settings.driverType, .ownerOperatorAuthority)
        XCTAssertEqual(settings.filingStatus, .marriedJoint)
        XCTAssertEqual(settings.allowNetFallback, false)
        XCTAssertEqual(settings.quarterlyMode, .safeHarbor)
        XCTAssertEqual(settings.priorYearTax(for: 2026), 1_234_500)
        XCTAssertTrue(settings.priorYearHighAgi(for: 2026))
        XCTAssertEqual(backup.taxPayments?.count, 3)
        XCTAssertEqual(backup.taxPayments?.filter(\.isValid).map(\.id), ["p1"])
        let prefs = try XCTUnwrap(backup.rateMapPrefs).prefs
        let expected = RateMapPrefs(direction: .inbound, period: .quarter, milesBasis: .loadedOnly, selectedState: "TX")
        XCTAssertEqual(prefs, expected)
    }

    func testRoundTripKeepsFields() throws {
        let backup = try BackupDataCodec.decode(androidJSON)
        let again = try BackupDataCodec.decode(BackupDataCodec.encode(backup))
        XCTAssertEqual(again.taxProfile, backup.taxProfile)
        XCTAssertEqual(again.taxPayments, backup.taxPayments)
        XCTAssertEqual(again.rateMapPrefs, backup.rateMapPrefs)
        let json = BackupDataCodec.encode(backup)
        XCTAssertTrue(json.contains("\"priorYearTaxCentsByYear\":{\"2025\":1234500}"))
        XCTAssertTrue(json.contains("\"allowNetFallbackOnMissingGross\":false"))
    }

    func testOldFileKeepsPhoneValues() throws {
        let old = """
        {"schemaVersion":2,"version":2,"exportedAt":1,"accountId":"acc","loads":[],"paychecks":[],"diesel":[]}
        """
        let backup = try BackupDataCodec.decode(old)
        XCTAssertNil(backup.taxProfile)
        XCTAssertNil(backup.taxPayments)
        XCTAssertNil(backup.rateMapPrefs)
        XCTAssertFalse(BackupDataCodec.encode(backup).contains("taxProfile"))
        let local = BackupJournal()
        guard case .replaced(let next) = BackupDataCodec.restore(
            backup, onto: local, activeAccountId: "acc", allowUnboundAccount: true
        ) else { return XCTFail("rejected") }
        XCTAssertNil(next.taxPayments)
        XCTAssertNil(next.taxProfile)
    }

    func testRestoreReplacesPaymentsWithValidRowsOnly() throws {
        let backup = try BackupDataCodec.decode(androidJSON)
        guard case .replaced(let next) = BackupDataCodec.restore(
            backup, onto: BackupJournal(), activeAccountId: "acc", allowUnboundAccount: true
        ) else { return XCTFail("rejected") }
        XCTAssertEqual(next.taxPayments?.map(\.id), ["p1"])
    }

    func testUnknownKeysFallBackToDefaults() {
        let profile = BackupTaxProfile(driverType: "pilot", filingStatus: "??", quarterlyMode: "weekly")
        XCTAssertNil(profile.settings.driverType)
        XCTAssertEqual(profile.settings.filingStatus, .single)
        XCTAssertEqual(profile.settings.quarterlyMode, .actualYtd)
        let prefs = BackupRateMapPrefs(direction: "up", period: "decade", milesBasis: "x", selectedState: "Texas").prefs
        XCTAssertEqual(prefs, RateMapPrefs())
    }

    func testSettingPriorYearStoresUnderPreviousYear() {
        let settings = TaxSettings().settingPriorYear(taxYear: 2027, taxCents: 500_000, highAgi: true)
        XCTAssertEqual(settings.priorYearTaxCentsByYear, [2026: 500_000])
        XCTAssertEqual(settings.priorYearHighAgiByYear, [2026: true])
        let cleared = settings.settingPriorYear(taxYear: 2027, taxCents: nil, highAgi: false)
        XCTAssertNil(cleared.priorYearTax(for: 2027))
        XCTAssertFalse(cleared.priorYearHighAgi(for: 2027))
    }
}
