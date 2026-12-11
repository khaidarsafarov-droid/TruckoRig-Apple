import XCTest
@testable import TruckoRigDomain

/// Camera/Scan Stage 0: the same cases as Android `LoadBusinessDateTest` and `MediaNamesTest`.
final class CameraScanStage0Tests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC") ?? .current
    /// 2026-12-11 00:00 UTC.
    private let reference = Date(timeIntervalSince1970: 1_796_947_200)

    private func resolve(_ text: String, draft: String) -> (String, Bool) {
        LoadBusinessDate.resolveISO(text: text, draftISO: draft, reference: reference, timeZone: utc)
    }

    func testDeliveryDateWinsOverPickup() {
        let text = """
        Rate Confirmation
        Pickup: ABC Foods, Allentown, PA
        Date: 12/10/2026 08:00
        Delivery: XYZ Market, Dallas, TX
        Date: 12/14/2026 14:00
        Rate: $2,400.00
        """
        let result = resolve(text, draft: "2026-12-10")
        XCTAssertEqual(result.0, "2026-12-14")
        XCTAssertFalse(result.1)
    }

    func testLastDeliveryStopWins() {
        let text = """
        Pickup 12/08/2026 Reading, PA
        Stop 2 Delivery 12/09/2026 Columbus, OH
        Stop 3 Delivery 12/11/2026 Chicago, IL
        """
        XCTAssertEqual(DeliveryDateFinder.find(text, today: ParserDay(reference, timeZone: utc))?.iso, "2026-12-11")
    }

    func testPickupOnlyDocumentKeepsDraftAndFlagsIt() {
        let text = """
        Pickup: ABC Foods, Allentown, PA
        Date: 12/10/2026 08:00
        Rate: $1,800.00
        """
        XCTAssertNil(DeliveryDateFinder.find(text, today: ParserDay(reference, timeZone: utc)))
        let result = resolve(text, draft: "2026-12-10")
        XCTAssertEqual(result.0, "2026-12-10")
        XCTAssertTrue(result.1)
    }

    func testDeliveryBeforePickupIsIgnored() {
        let text = """
        Pickup: ABC Foods
        Date: 12/10/2026
        Delivery: XYZ Market
        Date: 12/01/2026
        """
        XCTAssertEqual(resolve(text, draft: "2026-12-10").0, "2026-12-10")
    }

    func testInstructionLinesWithoutDateAreSkipped() {
        let text = """
        Pickup: ABC Foods
        Date: 12/10/2026
        Delivery instructions: call 1 hour ahead
        Consignee: XYZ Market
        12/12/2026 07:30
        """
        XCTAssertEqual(DeliveryDateFinder.find(text, today: ParserDay(reference, timeZone: utc))?.iso, "2026-12-12")
    }

    func testPhotoAndScanStampsUseUsFormat() {
        XCTAssertEqual(PhotoMetadataDisplay.dateTimePattern, "MM/dd/yyyy h:mm a")
        let stamp = PhotoMetadataDisplay.dateLine(
            timestamp: reference.addingTimeInterval(9 * 3600 + 5 * 60),
            timeZone: utc,
            locale: Locale(identifier: "ru_RU")
        )
        XCTAssertEqual(stamp, "12/11/2026 9:05 AM")
    }
}

final class CameraScanMediaNamesTests: XCTestCase {
    func testBareNameMatchesTheSharedPattern() {
        let utc = TimeZone(identifier: "UTC") ?? .current
        let now = Date(timeIntervalSince1970: 1_796_979_907)
        let name = MediaNames.bare(prefix: "rcpt", extension: "JPG", now: now, timeZone: utc)
        XCTAssertTrue(name.hasPrefix("rcpt_20261211_090507_"), name)
        XCTAssertTrue(name.hasSuffix(".jpg"))
        XCTAssertTrue(MediaNames.isBare(name))
        XCTAssertTrue(MediaNames.bare(prefix: "doc", extension: "").hasSuffix(".bin"))
    }

    func testRejectsFoldersSpacesAndUnknownPrefixes() {
        XCTAssertFalse(MediaNames.isBare("misc/rcpt_20261211_090507_abcdef.jpg"))
        XCTAssertFalse(MediaNames.isBare("receipt-1234.jpg"))
        XCTAssertFalse(MediaNames.isBare("pic_20261211_090507_abcdef.jpg"))
        XCTAssertTrue(MediaNames.isBare("scan_20261211_090507_0a1b2c.pdf"))
        XCTAssertEqual(MediaNames.prefix(forExtension: "PDF"), "scan")
        XCTAssertEqual(MediaNames.prefix(forExtension: "heic"), "rcpt")
        XCTAssertEqual(MediaNames.prefix(forExtension: "docx"), "doc")
    }

    func testOcrPagesAreFirstEightPlusLast() {
        XCTAssertEqual(OCRPageSelection.indices(pageCount: 0), [])
        XCTAssertEqual(OCRPageSelection.indices(pageCount: 3), [0, 1, 2])
        XCTAssertEqual(OCRPageSelection.indices(pageCount: 8), Array(0..<8))
        XCTAssertEqual(OCRPageSelection.indices(pageCount: 12), Array(0..<8) + [11])
    }
}

final class CameraScanDieselTests: XCTestCase {
    func testPrintedTotalDeltaIsPrintedMinusPumpMath() {
        let calculated = DieselPurchaseMath.paidTotal(
            gallons: 112.345,
            pricePerGallon: 3.899,
            discountPricePerGallon: nil
        )
        XCTAssertEqual(DieselPurchaseMath.printedDeltaCents(printed: 438.02, calculated: calculated), -1)
        XCTAssertEqual(DieselPurchaseMath.printedDeltaCents(printed: 438.01, calculated: 438.01), 0)
        XCTAssertNil(DieselPurchaseMath.printedDeltaCents(printed: 0, calculated: 438.01))
        XCTAssertNil(DieselPurchaseMath.printedDeltaCents(printed: 438.02, calculated: nil))
    }

    func testPrintedTotalIsWhatGetsSaved() {
        guard case .success(let draft) = DieselPurchaseMath.commit(
            gallons: 112.345,
            pricePerGallon: 3.899,
            discountPricePerGallon: 0,
            totalCost: 438.02
        ) else { return XCTFail("commit failed") }
        XCTAssertEqual(draft.totalCost, 438.02, accuracy: 0.0001)
    }

    func testUnsavedPhotosAskBeforeLeaving() {
        XCTAssertTrue(PhotoCapture.needsUnsavedConfirmation(unsavedCount: 2))
        XCTAssertFalse(PhotoCapture.needsUnsavedConfirmation(unsavedCount: 0))
    }
}

final class CameraScanEntryTests: XCTestCase {
    func testLoadDieselAndPaycheckScansOpenTheirAddScreens() {
        XCTAssertEqual(ScanEntryKind.forCategory(.load), .load)
        XCTAssertEqual(ScanEntryKind.forCategory(.diesel), .diesel)
        XCTAssertEqual(ScanEntryKind.forCategory(.paycheck), .paycheck)
        XCTAssertNil(ScanEntryKind.forCategory(.truck))
        XCTAssertNil(ScanEntryKind.forCategory(.other))
    }
}
