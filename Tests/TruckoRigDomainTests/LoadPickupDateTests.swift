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
}
