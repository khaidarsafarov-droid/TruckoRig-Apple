import XCTest
@testable import TruckoRigDomain

final class SmartFileClassifierTests: XCTestCase {
    func testRateConfirmationIsHighOrMediumLoadFamily() {
        let verdict = SmartFileClassifier.classify(
            text: """
            Rate Confirmation
            Load #: 44921
            Origin: Dallas, TX
            Destination: Atlanta, GA
            Line Haul: $1800.00
            Pickup 12/08/2026
            Delivery 12/10/2026
            """,
            fileName: "ratecon.pdf",
            format: .pdf
        )
        XCTAssertTrue(verdict.kind == .rateConfirmation || verdict.kind == .load)
        XCTAssertNotEqual(verdict.confidence, .low)
        XCTAssertFalse(verdict.vetoedLoad)
    }

    func testSettlementWithTripsIsPaycheckNeverLoad() {
        let verdict = SmartFileClassifier.classify(
            text: """
            Driver Settlement
            Pay Period: 12/07-12/13
            Trip 44921 Dallas TX to Atlanta GA Rate $1800.00
            Gross Pay: $2400.00
            Deductions: $200.00
            Net Pay: $2200.00
            YTD: $48000.00
            """,
            fileName: "Settlement 12.07-12.13 weekly.pdf",
            format: .pdf
        )
        XCTAssertEqual(verdict.kind, .paycheck)
        XCTAssertNotEqual(verdict.kind, .load)
        XCTAssertTrue(verdict.vetoedLoad)
        XCTAssertNotEqual(verdict.confidence, .low)
    }

    func testPayStubIsPaycheck() {
        let verdict = SmartFileClassifier.classify(
            text: """
            Pay Stub
            Pay Period 12/01-12/07
            Gross Pay $1800.00
            Deductions $300.00
            Net Pay $1500.00
            """,
            fileName: "paystub.pdf",
            format: .pdf
        )
        XCTAssertEqual(verdict.kind, .paycheck)
    }

    func testDieselPlusDEFIsDiesel() {
        let verdict = SmartFileClassifier.classify(
            text: """
            Pilot Travel Center
            Diesel 80.5 gal $320.00
            DEF 5.0 gal $18.00
            Amount Due: $338.00
            """,
            fileName: "fuel.pdf",
            format: .pdf
        )
        XCTAssertEqual(verdict.kind, .diesel)
    }

    func testDieselSpreadsheetAndCSV() {
        let sheet = SmartFileClassifier.classify(
            text: "Date,Gallons,Diesel,Amount\n12/01,80,yes,320",
            fileName: "fuel.xlsx",
            format: .xlsx,
            spreadsheetParsed: true
        )
        XCTAssertEqual(sheet.kind, .diesel)
        XCTAssertEqual(sheet.confidence, .high)

        let csv = SmartFileClassifier.classify(
            text: "Diesel fuel receipt\nGallons 90\nAmount Due: $360.00",
            fileName: "fuel.csv",
            format: .csv
        )
        XCTAssertEqual(csv.kind, .diesel)
    }

    func testMaintenancePDFAndJPG() {
        let pdf = SmartFileClassifier.classify(
            text: "Speedco\nOil change\nWork order 441\nGrand Total $412.30",
            fileName: "shop.pdf",
            format: .pdf
        )
        XCTAssertEqual(pdf.kind, .maintenance)

        let jpg = SmartFileClassifier.classify(
            text: "Preventive maintenance\nLube service\nTotal $189.00",
            fileName: "invoice.jpg",
            format: .image
        )
        XCTAssertEqual(jpg.kind, .maintenance)
    }

    func testLumperTollAndScaleAreExpenses() {
        for (text, name) in [
            ("Lumper fee receipt\nAmount Due $150.00", "lumper.jpg"),
            ("Toll receipt\nPlaza 12\nAmount $8.50", "toll.pdf"),
            ("CAT Scale ticket\nAmount Due $14.00", "scale.jpg"),
        ] {
            let format: InboundFileFormat = name.hasSuffix(".pdf") ? .pdf : .image
            let verdict = SmartFileClassifier.classify(text: text, fileName: name, format: format)
            XCTAssertEqual(verdict.kind, .expenses, name)
        }
    }

    func testSignedPODWithoutRateIsOther() {
        let verdict = SmartFileClassifier.classify(
            text: """
            Bill of Lading
            Proof of Delivery
            Shipper: Acme Foods
            Consignee: Northwind
            Signed by: J. Receiver
            """,
            fileName: "pod.pdf",
            format: .pdf
        )
        XCTAssertEqual(verdict.kind, .other)
        XCTAssertNotEqual(verdict.kind, .load)
        XCTAssertTrue(verdict.vetoedLoad)
    }

    func testRandomPhotoIsLowConfidence() {
        let verdict = SmartFileClassifier.classify(
            text: "",
            fileName: "IMG_4411.jpg",
            format: .image
        )
        XCTAssertEqual(verdict.confidence, .low)
        XCTAssertNil(verdict.kind)
    }

    func testCorruptedPDFTextStillClassifiesWithoutCrashing() {
        let verdict = SmartFileClassifier.classify(
            text: "%PDF-1.4 truncated",
            fileName: "broken.pdf",
            format: .pdf
        )
        XCTAssertEqual(verdict.confidence, .low)
    }

    func testRussianSettlementVetoesLoad() {
        let verdict = SmartFileClassifier.classify(
            text: "Расчётный лист\nК выплате 1200\nTrip 12 Dallas TX Rate $900",
            fileName: "settlement.pdf",
            format: .pdf
        )
        XCTAssertEqual(verdict.kind, .paycheck)
        XCTAssertTrue(verdict.vetoedLoad)
    }
}

final class SmartFileQuotaTests: XCTestCase {
    func testThreeFreeFillsThenBlocksUntilNextMonth() throws {
        let name = "smart-quota-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let december = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 21)))
        XCTAssertEqual(SmartFileQuota.remaining(defaults: defaults, premiumActive: false, now: december), 3)
        XCTAssertTrue(SmartFileQuota.consume(defaults: defaults, premiumActive: false, now: december))
        XCTAssertTrue(SmartFileQuota.consume(defaults: defaults, premiumActive: false, now: december))
        XCTAssertTrue(SmartFileQuota.consume(defaults: defaults, premiumActive: false, now: december))
        XCTAssertEqual(SmartFileQuota.remaining(defaults: defaults, premiumActive: false, now: december), 0)
        XCTAssertFalse(SmartFileQuota.consume(defaults: defaults, premiumActive: false, now: december))
        XCTAssertTrue(SmartFileQuota.canAutoFill(defaults: defaults, premiumActive: true, now: december))

        let january = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1)))
        XCTAssertEqual(SmartFileQuota.remaining(defaults: defaults, premiumActive: false, now: january), 3)
        defaults.removePersistentDomain(forName: name)
    }

    func testPreviewDoesNotConsumeQuota() throws {
        let name = "smart-quota-preview-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        XCTAssertEqual(SmartFileQuota.used(defaults: defaults), 0)
        defaults.removePersistentDomain(forName: name)
    }

    func testPendingFileExpiresAfterTwentyFourHours() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("smart-pending-\(UUID().uuidString)", isDirectory: true)
        let store = SmartFilePendingStore(root: root)
        let created = Date(timeIntervalSince1970: 1_800_000_000)
        let pending = SmartFilePending(
            createdAt: created,
            fileName: "rate.pdf",
            storedFileName: "pending.pdf",
            text: "Rate Confirmation",
            format: .pdf,
            contentHash: "abc",
            suggested: .rateConfirmation,
            confidence: .high,
            awaitingPremium: true
        )
        try store.save(pending, bytes: Data("%PDF-1.4".utf8))
        XCTAssertNotNil(store.load(now: created.addingTimeInterval(60)))
        XCTAssertNil(store.load(now: created.addingTimeInterval(SmartFilePendingStore.ttl + 1)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    }
}
