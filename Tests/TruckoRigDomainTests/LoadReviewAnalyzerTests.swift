import Foundation
import XCTest
@testable import TruckoRigDomain

final class LoadReviewAnalyzerTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        return cal
    }

    private var today: Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 18, hour: 12)) ?? Date()
    }

    private func review(_ text: String, _ fields: LoadFields = LoadFields()) -> LoadReview {
        LoadReviewAnalyzer.analyze(text, fields: fields, today: today)
    }

    func testRatePerMileOutsideRangeIsFlagged() {
        XCTAssertTrue(review("x", LoadFields(rate: 200, miles: 500)).flags.contains(.rpmLow))
        XCTAssertTrue(review("x", LoadFields(rate: 2600, miles: 200)).flags.contains(.rpmHigh))
        XCTAssertTrue(review("x", LoadFields(rate: 1771.47, miles: 487.37)).flags.isEmpty)
    }

    func testRevisedConfirmationIsFlagged() {
        XCTAssertTrue(review("REVISED RATE CONFIRMATION\nTotal: $900").flags.contains(.revised))
    }

    func testPickupAfterDeliveryAndStopOrder() {
        let text = "Pickup: Dallas, TX 12/05/2026 08:00\nStop 2: Delivery Tulsa, OK 12/04/2026 10:00"
        let flags = review(text).flags
        XCTAssertTrue(flags.contains(.pickupAfterDelivery))
        XCTAssertTrue(flags.contains(.stopOrder))
    }

    func testBrokersFromLetterheadOrRelayLayout() {
        XCTAssertEqual(review("C.H. Robinson Contract Addendum and Carrier Load Confirmation").broker, "C.H. Robinson")
        let relay = "Trip ID : T-114R1S5MH\n1#: 115DZR7G2\nLoaded - Preloaded\nFri, Nov 27, 10:45 AM EST"
        XCTAssertEqual(review(relay).broker, "Amazon Relay")
        XCTAssertNil(review("Load 123 Dallas to Austin $900").broker)
    }

    func testWindowsFromBlocksRangesChatAndDottedDates() {
        let chr = """
            RECEIVER #1:     Anyco Clothes        Delivery Date:       7/15/21
            Address:         123 S. 2nd BLVD      *Scheduled Delivery*
                             Denver, CO 80014                          Delivery Time:       11:00-22:00
            SHIPPER #1:      Anyco                Pick Up Date:        7/12/21
            """
        let window = review(chr)
        XCTAssertEqual(window.deliveryWindow?.date, "2021-07-15")
        XCTAssertEqual(window.deliveryWindow?.start, "11:00")
        XCTAssertEqual(window.deliveryWindow?.end, "22:00")

        let relay = "Loaded - Preloaded\nFri, Nov 27, 10:45 AM EST\nEmpty - Drop\nFri, Nov 27, 10:09 PM EST"
        XCTAssertEqual(review(relay).deliveryWindow?.start, "22:09")

        let jb = "   Shipper :1        Pickup\n   SABERT RDC        2022-06-10 13:30 - 2022-06-10 15:30"
        XCTAssertEqual(review(jb).pickupWindow?.end, "15:30")

        let chat = "Load #45035571 · Baton Rouge, LA → Laredo, TX · Pickup 12/04 09:30 · Deliver 12/05 14:00 · $3,285"
        XCTAssertEqual(review(chat).deliveryWindow?.date, "2026-12-05")

        let ru = "Забор (Pick up): Macon, GA — 05.12.2026 14:00\nДоставка (Drop): Concord, NH — 07.12.2026 15:30"
        XCTAssertEqual(review(ru).deliveryWindow?.date, "2026-12-07")
        XCTAssertEqual(review(ru).deliveryWindow?.start, "15:30")
    }

    func testLabelledValuesAreHighAndMissingOnesLow() {
        let text = "Load # 7C54089\nTotal Rate: $1,100.00\n284 Miles\nPickup: Sayreville, NJ\nDelivery: Seabrook, NH"
        let fields = LoadFields(tripId: "7C54089", rate: 1100, miles: 300, pointA: "Sayreville, NJ",
                                pointB: "CHRW Billing")
        let conf = review(text, fields).confidence
        XCTAssertEqual(conf[.rate], .high)
        XCTAssertEqual(conf[.tripId], .high)
        XCTAssertEqual(conf[.pickup], .high)
        XCTAssertEqual(conf[.miles], .low)
        XCTAssertEqual(conf[.delivery], .low)
    }

    func testWindowSummary() {
        let window = TimeWindowText(date: "2026-12-05", start: "08:00", end: "16:00")
        XCTAssertEqual(window.summary, "2026-12-05 08:00–16:00")
        XCTAssertNil(TimeWindowText(date: nil, start: nil, end: nil).summary)
    }
}
