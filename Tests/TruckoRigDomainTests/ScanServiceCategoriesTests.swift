import Foundation
import XCTest
@testable import TruckoRigDomain

/// Repair and Expense scan categories, the scan link keys, and the form seeds read from a receipt.
/// Same cases as Android `ScanServiceCategoriesTest`.
final class ScanServiceCategoriesTests: XCTestCase {

    func testInfersRepairAndExpense() {
        XCTAssertEqual(
            ScanDocumentFinder.infer(
                loadId: nil, fileName: "shop.pdf", ocrText: "Repair order 4411\nLabor 2.0 hrs\nParts: oil filter"
            ),
            .maintenance
        )
        XCTAssertEqual(
            ScanDocumentFinder.infer(loadId: nil, fileName: "r.pdf", ocrText: "Capstone Logistics lumper receipt"),
            .expense
        )
    }

    func testStoredValuesRoundTripAndUnknownIsOther() {
        XCTAssertEqual(ScanDocumentCategory.fromStored("maintenance"), .maintenance)
        XCTAssertEqual(ScanDocumentCategory.fromStored("EXPENSE"), .expense)
        XCTAssertEqual(ScanDocumentCategory.fromStored("REPAIRS"), .other)
        XCTAssertEqual(ScanEntryKind.forCategory(.expense), .expense)
        XCTAssertEqual(ScanEntryKind.forCategory(.maintenance), .maintenance)
        XCTAssertNil(ScanEntryKind.forCategory(.truck))
    }

    func testLinkKeysMatchAndroid() {
        XCTAssertEqual(ScanLinkType.allCases.map(\.rawValue), ["load", "diesel", "paycheck", "maintenance", "expense"])
        XCTAssertEqual(ScanLinkType.fromKey(" Expense "), .expense)
        XCTAssertNil(ScanLinkType.fromKey("truck"))
    }

    func testLumperSeedIsPendingReimbursement() {
        let seed = ExpenseScanSeed.from("Capstone Logistics\nLumper fee\n12/03/2026\nTotal $185.00")
        XCTAssertEqual(seed.totalCents, 18_500)
        XCTAssertEqual(seed.categoryKey, "lumper")
        XCTAssertTrue(seed.reimbursable)
    }

    func testTollSeedIsNotReimbursable() {
        let seed = ExpenseScanSeed.from("E-ZPass toll plaza\n12/03/2026\nAmount $14.50")
        XCTAssertEqual(seed.categoryKey, "tolls")
        XCTAssertFalse(seed.reimbursable)
    }

    func testRepairSeedReadsTotal() {
        let seed = MaintenanceScanSeed.from("Speedco\nOil change\n12/01/2026\nGrand Total $412.30")
        XCTAssertEqual(seed.totalCents, 41_230)
    }

    func testBlankTextGivesEmptySeeds() {
        XCTAssertNil(ExpenseScanSeed.from("").totalCents)
        XCTAssertNil(MaintenanceScanSeed.from("  ").date)
    }
}
