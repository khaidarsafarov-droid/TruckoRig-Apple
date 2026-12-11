import XCTest
@testable import TruckoRigDomain

/// Gemini review of the parser helpers: km overflow, Windows-1251 detection, and `mi` after a digit.
final class ParserHelpersReviewTests: XCTestCase {
    func testHugeKilometreFigureDoesNotCrash() {
        // 14843578533490147328 / 1.609344 rounds to exactly 2^63, one past Int.max.
        let text = "Distance: 14843578533490147328 km"
        XCTAssertEqual(ParserInput.kilometresToMiles(text), text)
        XCTAssertEqual(ParserInput.kilometresToMiles("Distance: 0.2 km"), "Distance: 0.2 km")
    }

    func testMixedEnglishAndRussianWindows1251Export() {
        let english = "Load ID: 112233445\nPickup: Columbus, OH\nDelivery: Dallas, TX\n"
        let data = Data(english.utf8) + Data([209, 242, 224, 226, 234, 224, 58, 32, 36, 50, 52, 48, 48])
        XCTAssertEqual(TextDecoding.decode(data), english + "Ставка: $2400")
    }

    func testWindows1252SymbolsAreNotReadAsCyrillic() {
        XCTAssertEqual(TextDecoding.decode(Data([52, 56, 215, 52, 48])), "48×40")
        XCTAssertEqual(TextDecoding.decode(Data([49, 189])), "1½")
        XCTAssertEqual(TextDecoding.decode(Data([233, 116, 233])), "été")
    }

    func testMichiganOnTheNextLineDoesNotBlockKilometres() {
        XCTAssertEqual(ParserInput.kilometresToMiles("12345 Ford Rd\nMI 48126\nDistance: 1,609 km"),
                       "12345 Ford Rd\nMI 48126\nDistance: 1000 mi")
        XCTAssertEqual(ParserInput.kilometresToMiles("Exit 10 MI-59\nDistance: 1,609 km"),
                       "Exit 10 MI-59\nDistance: 1000 mi")
        XCTAssertEqual(ParserInput.kilometresToMiles("Exit 10 MI – 59\nDistance: 1,609 km"),
                       "Exit 10 MI – 59\nDistance: 1000 mi")
    }

    func testMiLabelKeepsTheMilesFigure() {
        XCTAssertEqual(ParserInput.kilometresToMiles("Mi: 300 (483 km)"), "Mi: 300 (483 km)")
        XCTAssertEqual(ParserInput.kilometresToMiles("Total 300 mi (483 km)"), "Total 300 mi (483 km)")
    }
}
