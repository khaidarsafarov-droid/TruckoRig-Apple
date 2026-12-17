import XCTest
@testable import TruckoRigDomain

/// Area 1 parity 10: the pickup alarm offer follows Android LoadAlarmPlanner.
final class LoadAlarmPlannerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testBothPresetsWhenPickupIsFarAhead() throws {
        let offer = try XCTUnwrap(LoadAlarmPlanner.buildOffer(pickup: now.addingTimeInterval(5 * 3600), now: now))
        XCTAssertEqual(offer.availablePresets, [.twoHours, .oneHour])
    }

    func testPassedPresetsAreLeftOutButCustomStaysPossible() throws {
        let offer = try XCTUnwrap(LoadAlarmPlanner.buildOffer(pickup: now.addingTimeInterval(90 * 60), now: now))
        XCTAssertEqual(offer.availablePresets, [.oneHour])
        let soon = try XCTUnwrap(LoadAlarmPlanner.buildOffer(pickup: now.addingTimeInterval(30 * 60), now: now))
        XCTAssertEqual(soon.availablePresets, [])
    }

    func testNoOfferForPastOrMissingPickup() {
        XCTAssertNil(LoadAlarmPlanner.buildOffer(pickup: now.addingTimeInterval(-60), now: now))
        XCTAssertNil(LoadAlarmPlanner.buildOffer(pickup: now, now: now))
        XCTAssertNil(LoadAlarmPlanner.buildOffer(pickup: nil, now: now))
    }

    func testCustomTimeMustBeAfterNowAndBeforePickup() {
        let pickup = now.addingTimeInterval(3 * 3600)
        XCTAssertTrue(LoadAlarmPlanner.isValid(trigger: now.addingTimeInterval(60), pickup: pickup, now: now))
        XCTAssertFalse(LoadAlarmPlanner.isValid(trigger: now, pickup: pickup, now: now))
        XCTAssertFalse(LoadAlarmPlanner.isValid(trigger: pickup, pickup: pickup, now: now))
    }

    func testPickupInstantUsesStopTimeElseStartOfPickupDay() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let stop = now.addingTimeInterval(7200)
        XCTAssertEqual(
            LoadAlarmPlanner.pickupInstant(
                firstPickupStop: stop, pickupDate: "2026-12-20", loadDate: nil, timeZone: zone
            ),
            stop
        )
        let day = try XCTUnwrap(
            LoadAlarmPlanner.pickupInstant(firstPickupStop: nil, pickupDate: "2026-12-20", loadDate: "2026-12-01",
                                           timeZone: zone)
        )
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day, .hour], from: day)
        XCTAssertEqual([parts.year, parts.month, parts.day, parts.hour], [2026, 12, 20, 0])
        XCTAssertNil(
            LoadAlarmPlanner.pickupInstant(firstPickupStop: nil, pickupDate: nil, loadDate: "bad", timeZone: zone)
        )
    }
}
