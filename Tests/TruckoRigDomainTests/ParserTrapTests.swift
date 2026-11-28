import Foundation
import XCTest
@testable import TruckoRigDomain

/// Layouts that break naive readers: cargo value above the rate, "$1,800.00 TOTAL" written backwards, two columns,
/// revised rates, an on-time line that is part of the total, delivery listed before pickup, OCR in the label.
final class ParserTrapTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_795_000_000)

    private func fields(_ text: String) -> LoadFields { LoadFieldsExtractor.extract(text, reference: reference) }

    func testArriveCargoValueIsNotTheRate() {
        let text = """
            ARRIVE LOGISTICS CARRIER CONFIRMATION
            Load # 61245870
            Cargo Value: $100,000.00
            Pickup: Laredo, TX 12/04/2026
            Delivery: Memphis, TN 12/05/2026
            Linehaul $1,450.00
            Total Carrier Pay: $1,450.00
            """
        XCTAssertEqual(fields(text).rate, 1450)
    }

    func testSunteckTotalWrittenBackwards() {
        let text = """
            SUNTECK TRANSPORT RATE CONFIRMATION
            Load: 7731204
            Linehaul $1,650.00
            GUARANTEED SERVICE ON TIME DELIVERY $150.00
            $1,800.00 TOTAL
            Pickup: Dallas, TX 12/04/2026
            Delivery: Atlanta, GA 12/06/2026
            """
        XCTAssertEqual(fields(text).rate, 1800)
    }

    func testIncentiveLinesAreCutButOnTimeInTotalStays() {
        let text = """
            Load: 20529827
            Flat Rate: $1,770.00
            On-Time Delivery Incentive: up to $50.00 (paid only if delivered on time)
            Communication Incentive: $25.00 for check calls
            Bonus $200.00 only if early
            Pickup: Stockton, CA 12/15/2026
            Delivery: Dearborn, MI 12/16/2026
            """
        XCTAssertEqual(fields(text).rate, 1770)
    }

    func testTwoColumnHubGroupLayout() {
        let text = """
            HUB GROUP CARRIER RATE CONFIRMATION                 Load # 4410982
            Shipper: Acme Foods                                  Consignee: Beta Stores
            1200 Main St                                         88 Dock Rd
            Joliet, IL 60435                                     Columbus, OH 43215
            Pick Up Date: 12/04/2026                             Delivery Date: 12/05/2026
            Total Rate: $1,275.00                                Miles: 360
            """
        let out = fields(text)
        XCTAssertEqual(out.rate, 1275)
        XCTAssertEqual(out.miles, 360)
        XCTAssertTrue(out.pointA.contains("Joliet"), out.pointA)
    }

    func testRevisedRateWinsOverPrevious() {
        let text = """
            REVISED RATE CONFIRMATION
            Load #: 5521907
            Previous Rate: $900.00
            Revised Rate: $1,050.00
            Pickup: Gary, IN 12/04/2026
            Delivery: Louisville, KY 12/05/2026
            """
        let out = fields(text)
        XCTAssertEqual(out.rate, 1050)
        let review = LoadReviewAnalyzer.analyze(text, fields: out, today: reference)
        XCTAssertTrue(review.flags.contains(.revised))
    }

    func testDeliveryListedBeforePickup() {
        let text = """
            Load #: 3300112
            Delivery: Dallas, TX 12/05/2026 FCFS 8-3
            Pickup: Laredo, TX 12/04/2026 09:00
            Total Rate: $1,100.00
            """
        let out = fields(text)
        XCTAssertEqual(out.pointA, "Laredo, TX")
        XCTAssertEqual(out.pointB, "Dallas, TX")
        let details = LoadDetailsExtractor.extract(text, fields: out, reference: reference)
        XCTAssertTrue(details.warnings.contains(.deliveryBeforePickup))
        XCTAssertEqual(details.stops.first?.role, .pickup)
        XCTAssertEqual(details.stops.last?.timeKind, .fcfs)
        XCTAssertEqual(details.stops.last?.timeStart, "08:00")
        XCTAssertEqual(details.stops.last?.timeEnd, "15:00")
    }

    func testOCRTotalLabelUsesExplicitCharacterClasses() {
        for label in ["Total", "Totai", "T0tal", "Tota1", "Tota|"] {
            XCTAssertEqual(fields("Load # 1234567\n\(label) Rate: $1,250.00\nMiles: 400").rate, 1250, label)
        }
        // A look-alike word is not a total label.
        XCTAssertNotEqual(fields("Load # 1234567\nTotem pole count $9,999.00\nRate: $1,250.00").rate, 9999)
    }
}
