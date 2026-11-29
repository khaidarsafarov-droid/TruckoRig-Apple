import XCTest
@testable import TruckoRigDomain

final class PremiumUpsellTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return cal
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h)) ?? Date()
    }

    func testFirstLoadOfferWaitsForALoad() {
        XCTAssertFalse(UpsellPolicy.firstLoadOfferDue(loadCount: 0, subscribed: false, offerAlreadyHandled: false))
        XCTAssertFalse(UpsellPolicy.firstLoadOfferDue(loadCount: 1, subscribed: false, offerAlreadyHandled: false))
        XCTAssertFalse(UpsellPolicy.firstLoadOfferDue(loadCount: 2, subscribed: false, offerAlreadyHandled: false))
        XCTAssertTrue(UpsellPolicy.firstLoadOfferDue(loadCount: 3, subscribed: false, offerAlreadyHandled: false))
        XCTAssertEqual(UpsellPolicy.firstOfferLoadCount, 3)
        XCTAssertFalse(UpsellPolicy.firstLoadOfferDue(loadCount: 3, subscribed: true, offerAlreadyHandled: false))
        XCTAssertFalse(UpsellPolicy.firstLoadOfferDue(loadCount: 3, subscribed: false, offerAlreadyHandled: true))
    }

    func testOpenWeekLastsSevenDaysThenOneEndOffer() {
        let start = date(2026, 11, 29, 10)
        let day: TimeInterval = 24 * 60 * 60
        XCTAssertEqual(OpenWeekPolicy.days, 7)
        XCTAssertTrue(OpenWeekPolicy.isOpen(start: start, now: start))
        XCTAssertEqual(OpenWeekPolicy.daysLeft(start: start, now: start), 7)
        XCTAssertEqual(OpenWeekPolicy.daysLeft(start: start, now: start.addingTimeInterval(6.5 * day)), 1)
        XCTAssertFalse(OpenWeekPolicy.isOpen(start: start, now: start.addingTimeInterval(7 * day)))
        XCTAssertEqual(OpenWeekPolicy.daysLeft(start: start, now: start.addingTimeInterval(7 * day)), 0)
        // A clock set back does not reopen it; no start (tests, previews) means closed.
        XCTAssertFalse(OpenWeekPolicy.isOpen(start: start, now: start.addingTimeInterval(-day)))
        XCTAssertFalse(OpenWeekPolicy.isOpen(start: nil, now: start))
        let after = start.addingTimeInterval(8 * day)
        XCTAssertTrue(OpenWeekPolicy.endOfferDue(start: start, now: after, subscribed: false, alreadyShown: false))
        XCTAssertFalse(OpenWeekPolicy.endOfferDue(start: start, now: after, subscribed: true, alreadyShown: false))
        XCTAssertFalse(OpenWeekPolicy.endOfferDue(start: start, now: after, subscribed: false, alreadyShown: true))
        XCTAssertFalse(OpenWeekPolicy.endOfferDue(start: start, now: start, subscribed: false, alreadyShown: false))
    }

    func testUnlockUntilThirdLoadIsOffByDefaultAndStopsAtThree() {
        XCTAssertFalse(UpsellPolicy.unlockPremiumUntilFirstOffer)
        XCTAssertFalse(UpsellPolicy.premiumUnlockedByLoads(loadCount: 0))
        XCTAssertTrue(UpsellPolicy.premiumUnlockedByLoads(loadCount: 0, enabled: true))
        XCTAssertTrue(UpsellPolicy.premiumUnlockedByLoads(loadCount: 2, enabled: true))
        XCTAssertFalse(UpsellPolicy.premiumUnlockedByLoads(loadCount: 3, enabled: true))
    }

    func testWeekCloseOnlyOnTheLastAfternoonOncePerWeek() {
        let saturday = date(2026, 11, 28, 0)
        let afternoon = date(2026, 11, 28, 16)
        let morning = date(2026, 11, 28, 9)
        let friday = date(2026, 11, 27, 18)
        func due(
            _ now: Date,
            gross: Double = 4_200,
            premium: Bool = false,
            record: UpsellRecord = UpsellRecord()
        ) -> Bool {
            UpsellPolicy.weekCloseDue(
                now: now, weekEnd: saturday, calendar: calendar, weekGross: gross,
                weekKey: "2026-W48", premiumActive: premium, record: record
            )
        }
        XCTAssertTrue(due(afternoon))
        XCTAssertFalse(due(morning))
        XCTAssertFalse(due(friday))
        XCTAssertFalse(due(afternoon, gross: 0))
        XCTAssertFalse(due(afternoon, premium: true))
        let weekKey = UpsellPolicy.key(.weekClose, period: "2026-W48")
        let shown = UpsellPolicy.recordShown(UpsellRecord(), key: weekKey, now: afternoon)
        XCTAssertFalse(due(afternoon, record: shown))
    }

    func testDieselHintAfterThirdReceiptAndRateLimit() {
        let now = date(2026, 11, 20, 10)
        func hint(_ count: Int, _ premium: Bool, _ record: UpsellRecord) -> Bool {
            UpsellPolicy.dieselHintDue(dieselCount: count, premiumActive: premium, record: record, now: now)
        }
        XCTAssertFalse(hint(2, false, UpsellRecord()))
        XCTAssertTrue(hint(3, false, UpsellRecord()))
        XCTAssertFalse(hint(3, true, UpsellRecord()))
        let recent = UpsellRecord(lastShownAt: now.addingTimeInterval(-3_600), handled: [])
        XCTAssertFalse(hint(5, false, recent))
        let old = UpsellRecord(lastShownAt: now.addingTimeInterval(-4 * 86_400), handled: [])
        XCTAssertTrue(hint(5, false, old))
        let future = UpsellRecord(lastShownAt: now.addingTimeInterval(86_400), handled: [])
        XCTAssertTrue(UpsellPolicy.gapAllows(future, now: now))
        let done = UpsellRecord(lastShownAt: nil, handled: [UpsellPolicy.key(.dieselReceipts)])
        XCTAssertFalse(hint(5, false, done))
    }

    func testTrialValueCardDay25UntilTheReminder() {
        let end = date(2026, 12, 30, 12)
        func value(_ premium: Bool, _ trialEnd: Date?, _ now: Date, _ dismissed: Bool) -> Bool {
            TrialValuePolicy.due(premiumActive: premium, trialEnd: trialEnd, now: now, dismissed: dismissed)
        }
        XCTAssertFalse(value(true, end, end.addingTimeInterval(-6 * 86_400), false))
        XCTAssertTrue(value(true, end, end.addingTimeInterval(-5 * 86_400), false))
        XCTAssertTrue(value(true, end, end.addingTimeInterval(-4 * 86_400), false))
        XCTAssertFalse(value(true, end, end.addingTimeInterval(-3 * 86_400), false))
        XCTAssertFalse(value(true, end, end.addingTimeInterval(-4 * 86_400), true))
        XCTAssertFalse(value(true, nil, end, false))
        XCTAssertFalse(value(false, end, end.addingTimeInterval(-4 * 86_400), false))
    }
}
