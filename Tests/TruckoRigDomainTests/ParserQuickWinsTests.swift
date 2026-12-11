import Foundation
import XCTest
@testable import TruckoRigDomain

/// Android Gemini quick wins (#525–#527) on iOS: provinces, Mexican codes, money, kilometres, accents, encodings.
final class ParserQuickWinsTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_795_000_000)

    private func rateCon(pickup: String, delivery: String) -> String {
        """
        RATE CONFIRMATION
        Northwind Logistics
        12 Harbor Way
        Cincinnati, OH 45202
        Load #: 7788991
        Total Rate: $2,450.00
        Total Miles: 780
        Stop 1: Pick Up
        \(pickup)
        Date: 12/14/2026
        Stop 2: Delivery
        \(delivery)
        Date: 12/16/2026
        """
    }

    func testEveryCanadianProvinceIsAStop() {
        for (pickup, delivery) in [
            ("Regina, SK S4P 3Y2", "Atlanta, GA 30301"),
            ("Dallas, TX 75201", "Saskatoon, SK S7K 1J5"),
            ("Dallas, TX 75201", "Charlottetown, PE C1A 1H8"),
            ("St. John's, NL A1C 5T8", "Atlanta, GA 30301"),
            ("Dallas, TX 75201", "Whitehorse, YT Y1A 1B1"),
        ] {
            let text = rateCon(pickup: pickup, delivery: delivery)
            let fields = LoadFieldsExtractor.extract(text, reference: reference)
            let from = pickup.prefix { $0 != "," }, to = delivery.prefix { $0 != "," }
            XCTAssertTrue(fields.pointA.hasPrefix(from), "pickup \(pickup): \(fields.pointA)")
            XCTAssertTrue(fields.pointB.hasPrefix(to), "delivery \(delivery): \(fields.pointB)")
        }
    }

    func testAccentedCitiesStayWhole() {
        let fields = LoadFieldsExtractor.extract(
            rateCon(pickup: "Dallas, TX 75201", delivery: "Montréal, QC H3B 2Y5"), reference: reference
        )
        XCTAssertEqual(fields.pointB, "Montréal, QC")
        // A decomposed "é" (as some PDFs export it) reads the same.
        let decomposed = "Montre\u{301}al, QC H3B 2Y5"
        let again = LoadFieldsExtractor.extract(
            rateCon(pickup: "Dallas, TX 75201", delivery: decomposed), reference: reference
        )
        XCTAssertEqual(again.pointB, "Montréal, QC")
    }

    func testMexicanDeliveryCode() {
        let fields = LoadFieldsExtractor.extract(
            rateCon(pickup: "Laredo, TX 78040", delivery: "Cancún, QR 77500"), reference: reference
        )
        XCTAssertEqual(fields.pointB, "Cancún, QR")
    }

    func testCanadianDollarAndEuroRates() {
        for rate in ["C$2,400.00", "CA$2,400.00", "CAD$2,400.00", "€2,400.00", "EUR 2,400.00", "2,400.00 €"] {
            let text = "Load ID: 112233445\nPickup: Toronto, ON M5H 2N2\nDelivery: Chicago, IL 60601\n" +
                "Total Rate: \(rate)\nMiles: 1,000"
            let loads = InboundLoadParser.parseAll(text, reference: reference)
            XCTAssertEqual(loads.first?.totalRate ?? 0, 2400, accuracy: 0.01, rate)
        }
        XCTAssertEqual(ParserInput.normalizeMoney("Rate: CAD $1485.00"), "Rate: CAD $1485.00")
    }

    func testKilometresBecomeMilesOnlyWithoutMiles() {
        XCTAssertEqual(ParserInput.kilometresToMiles("Distance: 1,609 km"), "Distance: 1000 mi")
        XCTAssertEqual(ParserInput.kilometresToMiles("Расстояние 805 км"), "Расстояние 500 mi")
        XCTAssertEqual(ParserInput.kilometresToMiles("Miles: 300 (483 km)"), "Miles: 300 (483 km)")
        XCTAssertEqual(ParserInput.kilometresToMiles("$1.10/km"), "$1.10/km")
        // Michigan is not the miles unit, and the Russian plural is a real unit.
        let michigan = "Delivery: Dearborn, MI\nDistance: 1,609 km"
        XCTAssertEqual(ParserInput.kilometresToMiles(michigan), "Delivery: Dearborn, MI\nDistance: 1000 mi")
        XCTAssertEqual(ParserInput.kilometresToMiles("805 километры"), "500 mi")
        XCTAssertEqual(
            ParserInput.kilometresToMiles("Distance: 99999999999999999999 km"),
            "Distance: 99999999999999999999 km"
        )
        let text = "Load ID: 112233445\nPickup: Columbus, OH 43215\nDelivery: Dallas, TX 75201\n" +
            "Total Rate: $2,400.00\nDistance: 1,609 km"
        XCTAssertEqual(LoadFieldsExtractor.extract(text, reference: reference).miles, 1000, accuracy: 0.5)
    }

    func testByteOrderMarkAndWindows1251() throws {
        let body = "Load ID: 1\nRate: $5"
        XCTAssertEqual(TextDecoding.decode(Data([0xEF, 0xBB, 0xBF]) + Data(body.utf8)), body)
        // "Ставка 2400" in Windows-1251.
        let cp1251 = Data([0xD1, 0xF2, 0xE0, 0xE2, 0xEA, 0xE0, 0x20, 0x32, 0x34, 0x30, 0x30])
        XCTAssertEqual(TextDecoding.decode(cp1251), "Ставка 2400")
        // Windows-1252 "Montréal" must not be read as Cyrillic "Montrйal".
        let montreal = Data("Montr".utf8) + Data([0xE9]) + Data("al, QC".utf8)
        XCTAssertEqual(TextDecoding.decode(montreal), "Montréal, QC")
        XCTAssertEqual(ParserInput.prepare("\u{FEFF}Load ID: 1"), "Load ID: 1")
        let utf16 = try XCTUnwrap(body.data(using: .utf16))
        XCTAssertEqual(TextDecoding.decode(utf16), body)
    }
}

extension ParserQuickWinsTests {
    func testBinaryBytesAreNotTextWithoutLatin1() {
        let binary = Data([0x00, 0x9F, 0x92, 0x96, 0x81, 0xFE])
        XCTAssertNil(TextDecoding.decode(binary, latin1Fallback: false))
        XCTAssertNotNil(TextDecoding.decode(binary))
    }
}
