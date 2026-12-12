import XCTest
@testable import TruckoRigDomain

/// A receipt scanned with the camera and later sent to the bot must not be saved twice.
/// Same cases as Android `TelegramDieselDuplicateTest`; `TelegramEngine.writeReceipt` applies this rule.
final class TelegramDieselDuplicateTests: XCTestCase {
    private let saved = [SavedAmount(id: "7", date: "2026-12-10", totalCents: 51_234)]

    func testSameTotalNextDayIsDuplicate() {
        XCTAssertEqual(ScanDuplicateGuard.find(date: "2026-12-11", totalCents: 51_234, saved: saved)?.id, "7")
    }

    func testDifferentTotalIsSaved() {
        XCTAssertNil(ScanDuplicateGuard.find(date: "2026-12-10", totalCents: 49_810, saved: saved))
    }
}
