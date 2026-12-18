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

    func testDieselDedupKeyDoesNotMergeBlankRawTextManualFills() {
        let day = Date(timeIntervalSince1970: 1_785_000_000)
        let first = TelegramFingerprint.dieselDedupKey(
            id: UUID(), rawText: nil, salt: nil, date: day, totalCost: 350.0, gallons: 100.0
        )
        let second = TelegramFingerprint.dieselDedupKey(
            id: UUID(), rawText: "   ", salt: nil, date: day, totalCost: 350.0, gallons: 100.0
        )
        XCTAssertTrue(first.hasPrefix("unique:"))
        XCTAssertTrue(second.hasPrefix("unique:"))
        XCTAssertNotEqual(first, second)
    }

    func testDieselDedupKeyDistinguishesDifferentDatesAndGallons() {
        let day1 = Date(timeIntervalSince1970: 1_785_000_000)
        let day2 = day1.addingTimeInterval(86_400)
        let a = TelegramFingerprint.dieselDedupKey(
            id: UUID(), rawText: "Pilot #123 $350.00", salt: nil, date: day1, totalCost: 350.0, gallons: 100.0
        )
        let b = TelegramFingerprint.dieselDedupKey(
            id: UUID(), rawText: "Pilot #123 $350.00", salt: nil, date: day1, totalCost: 350.0, gallons: 100.0
        )
        let differentDay = TelegramFingerprint.dieselDedupKey(
            id: UUID(), rawText: "Pilot #123 $350.00", salt: nil, date: day2, totalCost: 350.0, gallons: 100.0
        )
        let differentGallons = TelegramFingerprint.dieselDedupKey(
            id: UUID(), rawText: "Pilot #123 $350.00", salt: nil, date: day1, totalCost: 350.0, gallons: 95.5
        )
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, differentDay)
        XCTAssertNotEqual(a, differentGallons)
    }
}
