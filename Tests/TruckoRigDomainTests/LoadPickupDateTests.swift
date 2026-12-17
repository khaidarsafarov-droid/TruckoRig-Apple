import Foundation
import XCTest
@testable import TruckoRigDomain

/// Pickup alarms start from the stored pickup date; document imports keep the date printed on them.
/// Same cases as Android `LoadPickupDateTest`.
final class LoadPickupDateTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/New_York") ?? .current
    private var today: Date { FinanceDate(iso: "2026-12-11")?.noon(in: zone) ?? Date() }

    func testReadsTheFirstStopsPickupDate() {
        let text = "RATE CONFIRMATION\nPickup: Acme Foods, Dallas TX\n12/14/2026 08:00\n"
            + "Delivery: Atlanta GA\n12/16/2026"
        XCTAssertEqual(LoadPickupDate.fromDocument(text, today: today, timeZone: zone), "2026-12-14")
    }

    func testDocumentWithoutPickupDateIsNil() {
        XCTAssertNil(LoadPickupDate.fromDocument("Invoice 123\nTotal $1,500.00", today: today, timeZone: zone))
    }

    func testAlarmDayPrefersPickupDateAndFallsBackToLoadDate() {
        XCTAssertEqual(LoadPickupDate.alarmDay(pickupDate: "2026-12-14", loadDate: "2026-12-16"), "2026-12-14")
        XCTAssertEqual(LoadPickupDate.alarmDay(pickupDate: nil, loadDate: "2026-12-16"), "2026-12-16")
        XCTAssertEqual(LoadPickupDate.alarmDay(pickupDate: "tomorrow", loadDate: "2026-12-16"), "2026-12-16")
        XCTAssertEqual(LoadPickupDate.alarmDay(pickupDate: "2026-02-30", loadDate: "2026-12-16"), "2026-12-16")
    }

    /// GB-138 7.4: no 00:00 fallback and no phantom alarm for a pickup that already started.
    func testNotificationInstantNeedsAnExactFutureTime() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(LoadPickupDate.notificationInstant(firstPickupAt: nil, now: now))
        XCTAssertNil(LoadPickupDate.notificationInstant(firstPickupAt: now.addingTimeInterval(-600), now: now))
        XCTAssertNil(LoadPickupDate.notificationInstant(firstPickupAt: now.addingTimeInterval(30), now: now))
        let later = now.addingTimeInterval(3 * 3600)
        XCTAssertEqual(LoadPickupDate.notificationInstant(firstPickupAt: later, now: now), later)
    }

    func testAlarmInstant() throws {
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(LoadPickupDate.alarmInstant(firstPickupAt: time, pickupDate: "2026-12-14", now: today), time)
        let start = try XCTUnwrap(
            LoadPickupDate.alarmInstant(firstPickupAt: nil, pickupDate: "2026-12-14", now: today, timeZone: zone)
        )
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        XCTAssertEqual(calendar.dateComponents([.year, .month, .day, .hour], from: start).hour, 0)
        XCTAssertEqual(FinanceDate.of(date: start, zone: zone).iso, "2026-12-14")
        // A pickup day already gone, or no pickup day at all: no notification.
        XCTAssertNil(LoadPickupDate.alarmInstant(firstPickupAt: nil, pickupDate: "2026-12-01", now: today))
        XCTAssertNil(LoadPickupDate.alarmInstant(firstPickupAt: nil, pickupDate: nil, now: today))
    }

    /// Android `getFirstPickUpMillis`: no pickup date (or an invalid one) -> the load date's start of day.
    func testAlarmFallsBackToLoadDate() throws {
        for pickup in [nil, "", "tomorrow", "2026-02-30"] {
            let start = try XCTUnwrap(LoadPickupDate.alarmInstant(
                firstPickupAt: nil, pickupDate: pickup, loadDate: "2026-12-16", now: today, timeZone: zone
            ))
            XCTAssertEqual(FinanceDate.of(date: start, zone: zone).iso, "2026-12-16")
        }
        // The pickup date still wins over the load date.
        let picked = try XCTUnwrap(LoadPickupDate.alarmInstant(
            firstPickupAt: nil, pickupDate: "2026-12-14", loadDate: "2026-12-16", now: today, timeZone: zone
        ))
        XCTAssertEqual(FinanceDate.of(date: picked, zone: zone).iso, "2026-12-14")
        // A load date already gone: no notification, like a past pickup date.
        XCTAssertNil(
            LoadPickupDate.alarmInstant(firstPickupAt: nil, pickupDate: nil, loadDate: "2026-12-01", now: today)
        )
        // A parsed pickup time beats both days.
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(
            LoadPickupDate.alarmInstant(firstPickupAt: time, pickupDate: nil, loadDate: "2026-12-16", now: today),
            time
        )
    }
}
