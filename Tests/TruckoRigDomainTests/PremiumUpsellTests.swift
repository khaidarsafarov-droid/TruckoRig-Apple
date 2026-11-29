import XCTest
@testable import TruckoRigDomain

final class PremiumUpsellTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    private func at(day number: Int, hour: Double = 10) -> Date {
        start.addingTimeInterval(TimeInterval(number - 1) * day + hour * 3600)
    }

    private func due(
        _ now: Date,
        trigger: TrialTrigger,
        shown: Set<TrialTouch> = [],
        subscribed: Bool = false
    ) -> TrialTouch? {
        ReverseTrialPolicy.dueTouch(start: start, now: now, subscribed: subscribed, shown: shown, trigger: trigger)
    }

    func testTrialLastsFourteenDays() {
        XCTAssertEqual(ReverseTrialPolicy.days, 14)
        XCTAssertTrue(ReverseTrialPolicy.isOpen(start: start, now: start))
        XCTAssertTrue(ReverseTrialPolicy.isOpen(start: start, now: at(day: 14, hour: 23)))
        XCTAssertFalse(ReverseTrialPolicy.isOpen(start: start, now: at(day: 15, hour: 0)))
        XCTAssertFalse(ReverseTrialPolicy.isOpen(start: start, now: start.addingTimeInterval(-60)))
        XCTAssertFalse(ReverseTrialPolicy.isOpen(start: nil, now: start))
    }

    func testDaysLeftCountsDown() {
        XCTAssertEqual(ReverseTrialPolicy.daysLeft(start: start, now: start), 14)
        XCTAssertEqual(ReverseTrialPolicy.daysLeft(start: start, now: at(day: 7)), 8)
        XCTAssertEqual(ReverseTrialPolicy.daysLeft(start: start, now: at(day: 14, hour: 23)), 1)
        XCTAssertEqual(ReverseTrialPolicy.daysLeft(start: start, now: at(day: 15)), 0)
        XCTAssertEqual(ReverseTrialPolicy.daysLeft(start: nil, now: start), 0)
    }

    func testWeekRecapOnDaySevenAfterALoadSave() {
        XCTAssertNil(due(at(day: 6), trigger: .loadSaved))
        XCTAssertNil(due(at(day: 7), trigger: .appOpened))
        XCTAssertNil(due(at(day: 7), trigger: .analyticsOpened))
        XCTAssertEqual(due(at(day: 7), trigger: .loadSaved), .weekRecap)
        XCTAssertEqual(due(at(day: 11), trigger: .loadSaved), .weekRecap)
        XCTAssertNil(due(at(day: 8), trigger: .loadSaved, shown: [.weekRecap]))
    }

    func testValueReportFromDayTwelveOnLoadOrAnalytics() {
        XCTAssertNil(due(at(day: 12), trigger: .appOpened))
        XCTAssertEqual(due(at(day: 12), trigger: .loadSaved), .valueReport)
        XCTAssertEqual(due(at(day: 13), trigger: .analyticsOpened), .valueReport)
        // A recap missed before day 12 is not shown later.
        XCTAssertNil(due(at(day: 13), trigger: .loadSaved, shown: [.valueReport]))
    }

    func testEndedOnceOnFirstOpenAfterTheTrial() {
        XCTAssertEqual(due(at(day: 15), trigger: .appOpened), .ended)
        XCTAssertEqual(due(at(day: 40), trigger: .loadSaved), .ended)
        XCTAssertNil(due(at(day: 15), trigger: .appOpened, shown: [.ended]))
    }

    func testSubscriberSeesNoTouch() {
        XCTAssertNil(due(at(day: 7), trigger: .loadSaved, subscribed: true))
        XCTAssertNil(due(at(day: 12), trigger: .analyticsOpened, subscribed: true))
        XCTAssertNil(due(at(day: 15), trigger: .appOpened, subscribed: true))
    }

    func testTouchKeysAreStable() {
        XCTAssertEqual(TrialTouch.weekRecap.key, "trial.weekRecap")
        XCTAssertEqual(TrialTouch.valueReport.key, "trial.valueReport")
        XCTAssertEqual(TrialTouch.ended.key, "trial.ended")
    }

    func testRestoreKeepsTheEarliestStart() {
        let later = start.addingTimeInterval(5 * day)
        XCTAssertEqual(ReverseTrialPolicy.earliest(later, start), start)
        XCTAssertEqual(ReverseTrialPolicy.earliest(start, later), start)
        XCTAssertEqual(ReverseTrialPolicy.earliest(nil, start), start)
        XCTAssertEqual(ReverseTrialPolicy.earliest(start, nil), start)
        XCTAssertNil(ReverseTrialPolicy.earliest(nil, nil))
    }

    func testValueReportMath() {
        let report = TrialValueReport(loads: 9, gross: 12_400, diesel: 3_100, miles: 5_000)
        XCTAssertEqual(report.netAfterDiesel, 9_300, accuracy: 0.001)
        XCTAssertEqual(report.rpm ?? 0, 2.48, accuracy: 0.0001)
        XCTAssertNil(TrialValueReport(loads: 0, gross: 0, diesel: 0, miles: 0).rpm)
    }
}
