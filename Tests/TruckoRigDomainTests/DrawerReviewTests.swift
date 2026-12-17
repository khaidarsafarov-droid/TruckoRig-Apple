import XCTest
@testable import TruckoRigDomain

/// Side-menu review (Settings, Gallery, What to improve, About): rules behind the P0/P1 fixes.
final class DrawerReviewTests: XCTestCase {

    // MARK: What to improve

    func testFeedbackHeadingIsLocalizedNotHardCodedRussian() {
        let english = ImprovementFeedbackMail.compose(
            topic: .add, message: "Add DEF tracking", topicLabel: "Add",
            appVersion: "1.6.5 (7)", systemName: "iOS", systemRelease: "18.4", topicHeading: "Topic:"
        )
        XCTAssertTrue(english?.body.hasPrefix("Topic: Add") == true)
        XCTAssertFalse(english?.body.contains("Тема") == true)
        let spanish = ImprovementFeedbackMail.compose(
            topic: .add, message: "Agregar DEF", topicLabel: "Agregar",
            appVersion: "1.6.5 (7)", systemName: "iOS", systemRelease: "18.4", topicHeading: "Tema:"
        )
        XCTAssertTrue(spanish?.body.hasPrefix("Tema: Agregar") == true)
    }

    func testFeedbackDiagnosticsAddDeviceModelAndCanBeTurnedOff() {
        let withInfo = ImprovementFeedbackMail.compose(
            topic: .broken, message: "Camera fails", topicLabel: "Broken",
            appVersion: "1.6.5 (7)", systemName: "iOS", systemRelease: "18.4",
            topicHeading: "Topic:", deviceModel: "iPhone15,2"
        )
        XCTAssertTrue(withInfo?.body.contains("TruckoRig 1.6.5 (7)") == true)
        XCTAssertTrue(withInfo?.body.contains("iOS 18.4") == true)
        XCTAssertTrue(withInfo?.body.contains("iPhone15,2") == true)

        let without = ImprovementFeedbackMail.compose(
            topic: .broken, message: "Camera fails", topicLabel: "Broken",
            appVersion: "1.6.5 (7)", systemName: "iOS", systemRelease: "18.4",
            topicHeading: "Topic:", deviceModel: "iPhone15,2", includeDiagnostics: false
        )
        XCTAssertEqual(without?.body, "Topic: Broken\n\nCamera fails")
        XCTAssertEqual(
            ImprovementFeedbackMail.diagnosticsLine(
                appVersion: "1.6.5 (7)", systemName: "iOS", systemRelease: "18.4", deviceModel: " "
            ),
            "TruckoRig 1.6.5 (7) · iOS 18.4"
        )
    }

    func testOnlyAConfirmedSendShowsSent() {
        for outcome in [ImprovementFeedbackMail.Outcome.saved, .cancelled, .failed, .mailAppOpened, .noMailApp] {
            XCTAssertFalse(outcome.confirmsDelivery, "\(outcome)")
            XCTAssertFalse(outcome.clearsMessage, "\(outcome)")
        }
        XCTAssertTrue(ImprovementFeedbackMail.Outcome.sent.confirmsDelivery)
        XCTAssertTrue(ImprovementFeedbackMail.Outcome.sent.clearsMessage)
        XCTAssertTrue(ImprovementFeedbackMail.Outcome.noMailApp.offersFallback)
        XCTAssertTrue(ImprovementFeedbackMail.Outcome.failed.offersFallback)
        XCTAssertFalse(ImprovementFeedbackMail.Outcome.mailAppOpened.offersFallback)
    }

    func testShareTextCarriesAddressSubjectAndBody() {
        let draft = ImprovementFeedbackMail.Draft(to: "truckorig@gmail.com", subject: "[TruckoRig] Add", body: "Hi")
        XCTAssertEqual(ImprovementFeedbackMail.shareText(draft), "truckorig@gmail.com\n[TruckoRig] Add\n\nHi")
    }

    // MARK: Settings

    func testPremiumPriceLineNeverLoadsForever() {
        XCTAssertEqual(PremiumPriceLine.state(price: nil, didRefresh: false, timedOut: false), .loading)
        XCTAssertEqual(PremiumPriceLine.state(price: nil, didRefresh: false, timedOut: true), .unavailable)
        XCTAssertEqual(PremiumPriceLine.state(price: nil, didRefresh: true, timedOut: false), .unavailable)
        XCTAssertEqual(PremiumPriceLine.state(price: "  ", didRefresh: true, timedOut: false), .unavailable)
        XCTAssertEqual(PremiumPriceLine.state(price: nil, didRefresh: true, timedOut: true, retrying: true), .loading)
        XCTAssertEqual(PremiumPriceLine.state(price: "$4.99", didRefresh: false, timedOut: false), .ready("$4.99"))
        XCTAssertTrue(PremiumPriceLine.unavailable.showsRetry)
        XCTAssertFalse(PremiumPriceLine.loading.showsRetry)
    }

    func testBackupStatusSummary() {
        typealias Summary = BackupStatusSummary
        XCTAssertEqual(Summary.make(icloud: .unknown, autoBackupOn: true, lastSyncMillis: 5), .checking)
        XCTAssertEqual(Summary.make(icloud: .unavailable, autoBackupOn: true, lastSyncMillis: 5), .icloudUnavailable)
        XCTAssertEqual(Summary.make(icloud: .available, autoBackupOn: false, lastSyncMillis: 5), .icloudOff)
        XCTAssertEqual(Summary.make(icloud: .available, autoBackupOn: true, lastSyncMillis: 0), .icloudOnNever)
        let on = BackupStatusSummary.make(icloud: .available, autoBackupOn: true, lastSyncMillis: 1_000_000)
        XCTAssertEqual(on, .icloudOn(lastBackupMillis: 1_000_000))
        XCTAssertTrue(on.isProtected)
        XCTAssertFalse(BackupStatusSummary.icloudOff.isProtected)
        let last = Date(timeIntervalSince1970: 1_000)
        XCTAssertFalse(on.isStale(now: last.addingTimeInterval(3600)))
        XCTAssertTrue(on.isStale(now: last.addingTimeInterval(8 * 24 * 3600)))
        XCTAssertFalse(BackupStatusSummary.icloudOff.isStale(now: Date()))
        // GB-138 5.19: a week-old copy is amber, not green.
        XCTAssertEqual(on.level(now: last.addingTimeInterval(3600)), .protected)
        XCTAssertEqual(on.level(now: last.addingTimeInterval(8 * 24 * 3600)), .stale)
        XCTAssertEqual(BackupStatusSummary.icloudOff.level(now: Date()), .unprotected)
    }

    // MARK: Gallery

    func testGallerySearchMatchesEveryWordAcrossFields() {
        let fields: [String?] = ["T-116KYL6KW", "Garner, NC → Dallas, TX", "IMG_1.jpg", nil, "LOAD"]
        XCTAssertTrue(GalleryRules.matches(query: "", fields: fields))
        XCTAssertTrue(GalleryRules.matches(query: "  ", fields: fields))
        XCTAssertTrue(GalleryRules.matches(query: "116kyl", fields: fields))
        XCTAssertTrue(GalleryRules.matches(query: "dallas garner", fields: fields))
        XCTAssertTrue(GalleryRules.matches(query: "load", fields: fields))
        XCTAssertFalse(GalleryRules.matches(query: "dallas houston", fields: fields))
        XCTAssertTrue(GalleryRules.matches(query: "montreal", fields: ["Montréal, QC"]))
    }

    func testGalleryEmptyKind() {
        XCTAssertEqual(GalleryRules.emptyKind(totalCount: 0, visibleCount: 0), .nothingYet)
        XCTAssertEqual(GalleryRules.emptyKind(totalCount: 3, visibleCount: 0), .noMatches)
        XCTAssertEqual(GalleryRules.emptyKind(totalCount: 3, visibleCount: 2), .hasItems)
    }

    func testGallerySelectAllAndPrune() {
        XCTAssertEqual(GalleryRules.toggleAll(selected: [1], all: [1, 2, 3]), [1, 2, 3])
        XCTAssertEqual(GalleryRules.toggleAll(selected: [1, 2, 3], all: [1, 2, 3]), [])
        XCTAssertEqual(GalleryRules.toggleAll(selected: Set<Int>(), all: []), [])
        XCTAssertEqual(GalleryRules.prune(selected: [1, 2, 9], visible: [1, 2, 3]), [1, 2])
    }
}
