import XCTest
@testable import TruckoRigDomain

/// Port of Android #651 plus the Gemini review cases: label words before a state code are not cities.
final class ChatLabelWordsTests: XCTestCase {
    private func extract(_ text: String) throws -> ExtractedLoadFields? {
        ChatLoadParser.extract(text, today: try XCTUnwrap(ParserDay(year: 2026, month: 11, day: 18)))
    }

    func testLabelWordsAreNotCities() throws {
        let parsed = try extract("Load ID: 99812. Trip OK. Rate IN. PU: Dallas TX DEL: Denver CO. Rate: $2100")
        XCTAssertEqual(parsed?.pickup, "Dallas, TX")
        XCTAssertEqual(parsed?.delivery, "Denver, CO")
    }

    func testUnlabeledArrowWithLeadingLabelsKeepsTheCities() throws {
        let parsed = try extract("Load ID: 99812. Trip OK. Rate IN. Dallas TX -> Denver CO $2100")
        XCTAssertEqual(parsed?.pickup, "Dallas, TX")
        XCTAssertEqual(parsed?.delivery, "Denver, CO")
    }

    func testLabelWordsOnlyGiveNoStops() throws {
        let parsed = try extract("Load ID: 99812. Trip OK. Rate IN. Total Miles OR. Tour ID 5. All IN $2400")
        XCTAssertNil(parsed?.pickup)
        XCTAssertNil(parsed?.delivery)
    }

    func testLabelInFrontOfACityIsDropped() throws {
        let parsed = try extract("Pickup Dallas TX -> Delivery Denver CO $2100")
        XCTAssertEqual(parsed?.pickup, "Dallas, TX")
        XCTAssertEqual(parsed?.delivery, "Denver, CO")
    }

    func testMilesCityAndAccentedCitiesStay() throws {
        let parsed = try extract("Miles City MT -> Montréal QC $3100")
        XCTAssertEqual(parsed?.pickup, "Miles City, MT")
        XCTAssertEqual(parsed?.delivery, "Montréal, QC")
        let peru = try extract("Perú IL -> Denver CO $1900")
        XCTAssertEqual(peru?.pickup, "Perú, IL")
    }
}
