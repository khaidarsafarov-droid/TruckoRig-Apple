import XCTest
@testable import TruckoRigDomain

/// Side-menu review, P1: Gallery sort, By load counts, storage clean up, and richer feedback diagnostics.
final class DrawerP1Tests: XCTestCase {

    private struct Item: Equatable {
        let name: String
        let date: Date
    }

    private let day: TimeInterval = 86_400

    func testGallerySortNewestAndOldestKeepTiesStable() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let items = [
            Item(name: "b", date: base),
            Item(name: "a", date: base.addingTimeInterval(day)),
            Item(name: "c", date: base),
        ]
        XCTAssertEqual(GalleryRules.sorted(items, by: .newest, date: \.date).map(\.name), ["a", "b", "c"])
        XCTAssertEqual(GalleryRules.sorted(items, by: .oldest, date: \.date).map(\.name), ["b", "c", "a"])
    }

    func testCountsByLoadSkipUnlinkedFiles() {
        let first = UUID()
        let second = UUID()
        let counts = GalleryRules.countsByLoad([first, nil, first, second, nil])
        XCTAssertEqual(counts[first], 2)
        XCTAssertEqual(counts[second], 1)
        XCTAssertEqual(counts.count, 2)
    }

    func testStorageUsageTotals() {
        let usage = GalleryRules.StorageUsage(photoBytes: 1_000, photoCount: 3, scanBytes: 500, scanCount: 2)
        XCTAssertEqual(usage.totalBytes, 1_500)
        XCTAssertEqual(usage.totalCount, 5)
    }

    func testCleanupPicksFilesOlderThanTwelveMonths() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let cutoff = GalleryRules.cleanupCutoff(now: now, calendar: calendar)
        let old = Item(name: "old", date: cutoff.addingTimeInterval(-day))
        let recent = Item(name: "recent", date: cutoff.addingTimeInterval(day))
        XCTAssertEqual(GalleryRules.olderThan([old, recent], cutoff: cutoff, date: \.date).map(\.name), ["old"])
        XCTAssertEqual(calendar.dateComponents([.month], from: cutoff, to: now).month, 12)
    }

    func testCleanupAsksForABackupWhenNoneIsRecent() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(GalleryRules.cleanupNeedsBackup(lastBackup: nil, now: now))
        XCTAssertTrue(GalleryRules.cleanupNeedsBackup(lastBackup: now.addingTimeInterval(-8 * day), now: now))
        XCTAssertFalse(GalleryRules.cleanupNeedsBackup(lastBackup: now.addingTimeInterval(-day), now: now))
    }

    func testFeedbackTopicsOrderAndLoveItOffersRating() {
        XCTAssertEqual(ImprovementFeedbackMail.Topic.displayOrder, [.broken, .improve, .add, .works])
        XCTAssertEqual(Set(ImprovementFeedbackMail.Topic.displayOrder), Set(ImprovementFeedbackMail.Topic.allCases))
        XCTAssertTrue(ImprovementFeedbackMail.Topic.works.offersStoreRating)
        XCTAssertFalse(ImprovementFeedbackMail.Topic.broken.offersStoreRating)
    }

    func testFeedbackDiagnosticsNamePlanAndLocaleInEnglish() {
        let line = ImprovementFeedbackMail.diagnosticsLine(
            appVersion: "1.6.5 (7)", systemName: "iOS", systemRelease: "18.4",
            deviceModel: "iPhone15,2", plan: "Premium", locale: "ru_RU"
        )
        XCTAssertEqual(line, "TruckoRig 1.6.5 (7) · iOS 18.4 · iPhone15,2 · Plan: Premium · Locale: ru_RU")
        let draft = ImprovementFeedbackMail.compose(
            topic: .works, message: "Great app", topicLabel: "Love it",
            appVersion: "1.6.5 (7)", systemName: "iOS", systemRelease: "18.4",
            topicHeading: "Topic:", deviceModel: "iPhone15,2", plan: "Free", locale: "en_US"
        )
        XCTAssertTrue(draft?.body.hasSuffix("iPhone15,2\nPlan: Free\nLocale: en_US") == true)
    }
}
