import XCTest
@testable import TruckoRigDomain

/// Same cases as Android `ScanReviewTest` and `ScanReviewFormatTest`.
final class ScanReviewTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC") ?? .current

    private func review(_ text: String, _ kind: ReceiptKind) throws -> ScanReview {
        let day = try XCTUnwrap(ParserDay(year: 2026, month: 12, day: 11))
        let noon = try XCTUnwrap(day.date(timeZone: utc, hour: 12))
        return ScanReview.of(ReceiptParsingEngine.read(text, kind: kind, reference: noon, timeZone: utc))
    }

    private func badges(_ review: ScanReview) -> [String: ReviewBadge] {
        Dictionary(uniqueKeysWithValues: review.fields.map { ($0.key, $0.badge) })
    }

    func testLabeledDieselIsConfirmedWithMediumGallons() throws {
        let r = try review("PILOT\nDATE: 12/09/2026\nDIESEL 112.345 GAL @ $3.899/GAL\nFUEL TOTAL $438.02", .diesel)
        XCTAssertEqual(r.dateRole, "fill_date")
        XCTAssertEqual(
            badges(r),
            ["date": .confirmed, "totalCents": .confirmed, "gallonsMilli": .check, "ppgMilli": .check]
        )
        XCTAssertTrue(r.missing.isEmpty)
    }

    func testPumpDisplayWithoutDateMissesTheDate() throws {
        XCTAssertEqual(try review("GALLONS\n45.230\nPRICE/GAL\n$3.899", .diesel).missing, ["date"])
    }

    func testPickupOnlyLoadAsksToConfirmDelivery() throws {
        let r = try review("Pickup: 12/10/2026 Dallas, TX", .load)
        XCTAssertEqual(r.dateRole, "delivery_date")
        XCTAssertEqual(badges(r)["date"], .check)
        XCTAssertTrue(r.needsDeliveryConfirm)
    }

    func testDeliveredLoadIsConfirmed() throws {
        let r = try review("PU 12/09/2026\nDEL 12/11/2026", .load)
        XCTAssertEqual(badges(r)["date"], .confirmed)
        XCTAssertFalse(r.needsDeliveryConfirm)
    }

    func testPaycheckWithoutNetMissesNetAndWeek() throws {
        let r = try review("Hello", .paycheck)
        XCTAssertEqual(r.dateRole, "week_ending")
        XCTAssertEqual(r.missing, ["weekEndDate", "netCents"])
    }

    func testOtherPapersHaveNoFields() {
        let r = ScanReview.of(ReceiptReading(kind: ScanReview.kind(for: .truck)))
        XCTAssertNil(r.dateRole)
        XCTAssertTrue(r.fields.isEmpty)
    }

    func testFormatsEngineValuesForUSDrivers() {
        XCTAssertEqual(ScanReviewFormat.value(key: "totalCents", raw: "43802"), "$438.02")
        XCTAssertEqual(ScanReviewFormat.value(key: "netCents", raw: "145000"), "$1,450.00")
        XCTAssertEqual(ScanReviewFormat.value(key: "gallonsMilli", raw: "112345"), "112.345")
        XCTAssertEqual(ScanReviewFormat.value(key: "ppgMilli", raw: "3899"), "$3.899")
        XCTAssertEqual(ScanReviewFormat.value(key: "date", raw: "2026-12-09"), "Dec 9, 2026")
        XCTAssertEqual(ScanReviewFormat.value(key: "date", raw: "garbage"), "garbage")
    }

    func testKeywordsMatchWholeWordsOnly() {
        let symbol = ScanDocumentFinder.infer(loadId: nil, fileName: "a.pdf", ocrText: "Hazmat symbol chart")
        XCTAssertEqual(symbol, .other)
        XCTAssertEqual(ScanDocumentFinder.infer(loadId: nil, fileName: "a.pdf", ocrText: "Wheel bolt torque"), .other)
        XCTAssertEqual(ScanDocumentFinder.infer(loadId: nil, fileName: "a.pdf", ocrText: "BOL #4471 signed"), .load)
        XCTAssertEqual(ScanDocumentFinder.infer(loadId: nil, fileName: "a.pdf", ocrText: "Товарная накладная"), .load)
    }

    func testDuplicateKeysComeFromTheBusinessDateAndAmount() {
        let text = "PILOT\nDATE: 12/09/2026\nDIESEL 112.345 GAL @ $3.899/GAL\nFUEL TOTAL $438.02"
        let diesel = ScanReview.of(ReceiptParsingEngine.read(text, kind: .diesel))
        XCTAssertEqual(diesel.businessDate, "2026-12-09")
        XCTAssertEqual(diesel.amountCents, 43_802)
        let load = ScanReview.of(ReceiptParsingEngine.read("Pickup: 12/10/2026 Dallas, TX", kind: .load))
        XCTAssertNil(load.amountCents)
    }
}
