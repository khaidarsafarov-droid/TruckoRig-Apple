import Foundation
import XCTest
@testable import TruckoRigDomain

/// Android Gemini universality and extras (#526, #527) on iOS: broker header cities, Russian city names,
/// facility names cut at a comma.
final class ParserUniversalityTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_795_000_000)

    func testBrokerHeaderCityIsNotThePickup() {
        let text = """
        RATE CONFIRMATION
        Broker: Lakeshore Freight Brokerage
        100 Main St, Chicago, IL 60601
        Load 778899
        Dallas, TX 75201
        Atlanta, GA 30301
        Total $2,100.00
        """
        let fields = LoadFieldsExtractor.extract(text, reference: reference)
        XCTAssertEqual(fields.pointA, "Dallas, TX")
        XCTAssertEqual(fields.pointB, "Atlanta, GA")
    }

    func testBrokerCityStaysWhenItIsTheOnlyOtherCity() {
        // Stripping the header would leave one city: keep reading the whole text.
        let text = "Remit to: Lakeshore Freight\nChicago, IL 60601\nDelivery city Atlanta, GA 30301"
        XCTAssertEqual(BrokerAddressLines.preferNonBroker(text) { body in
            ["Chicago", "Atlanta"].filter { body.contains($0) }
        }, ["Chicago", "Atlanta"])
    }

    func testRussianCityNames() {
        XCTAssertEqual(CyrillicCities.toLatin("Чикаго IL → Даллас"), "Chicago IL → Dallas, TX")
        XCTAssertEqual(CyrillicCities.toLatin("Лос Анджелес"), "Los Angeles, CA")
        XCTAssertEqual(CyrillicCities.toLatin("Погрузка завтра"), "Погрузка завтра")
        let fields = LoadFieldsExtractor.extract("Лос-Анджелес → Финикс 900$ 370 миль", reference: reference)
        XCTAssertEqual(fields.pointA, "Los Angeles, CA")
        XCTAssertEqual(fields.pointB, "Phoenix, AZ")
        XCTAssertEqual(fields.rate, 900, accuracy: 0.01)
        XCTAssertEqual(fields.miles, 370, accuracy: 0.01)
    }

    func testFacilityCutAtItsCommaIsNoPlace() {
        XCTAssertFalse(LoadFields.isPlace("Prairie Grain Co, SA"))
        XCTAssertFalse(LoadFields.isPlace("Northwind Cold Storage"))
        XCTAssertTrue(LoadFields.isPlace("Saskatoon, SK"))
        XCTAssertTrue(LoadFields.isPlace("Washington, DC"))
        XCTAssertTrue(LoadFields.isPlace("Denver, CO"))
    }
}
