import XCTest
@testable import TruckoRigDomain

/// Cases from the Gemini review of the shared parser core (#139).
final class GeminiCoreReviewTests: XCTestCase {
    // MARK: MoneyScan

    func testTrailingParenthesisDoesNotCrash() {
        XCTAssertTrue(MoneyScan.amounts(in: "Fuel (").isEmpty)
        XCTAssertTrue(MoneyScan.amounts(in: "Fuel (   ").isEmpty)
        XCTAssertTrue(MoneyScan.amounts(in: "(").isEmpty)
    }

    func testMinusBeforeCurrencyKeepsTheSign() {
        XCTAssertEqual(MoneyScan.amounts(in: "Fuel Advance: -$450.00").map(\.value), [-450])
        XCTAssertEqual(MoneyScan.amounts(in: "Total: $50.00-").map(\.value), [-50])
        XCTAssertEqual(MoneyScan.amounts(in: "refund ($469.99)").map(\.canonical), ["-469.99"])
    }

    func testRangeIsNotNegative() {
        XCTAssertEqual(MoneyScan.amounts(in: "Rate $1,500-$2,000").map(\.value), [1500, 2000])
        XCTAssertEqual(MoneyScan.amounts(in: "I-80 exit, $45.00").map(\.value), [45])
    }

    func testCurrencyCodeAfterTheNumber() {
        XCTAssertEqual(MoneyScan.amounts(in: "Total 2500 USD").map(\.value), [2500])
        XCTAssertEqual(MoneyScan.amounts(in: "Load 12345678 USD").map(\.value), [])
        XCTAssertEqual(MoneyScan.amounts(in: "USD 2,500.00").map(\.value), [2500])
    }

    // MARK: DecimalInput

    func testDoubleNegativeIsRejectedNotFlipped() {
        XCTAssertNil(DecimalInput.parse("(-50.00)"))
        XCTAssertNil(DecimalInput.parse("(-$50.00)"))
        XCTAssertNil(DecimalInput.parse("($50.00-)"))
        XCTAssertNil(DecimalInput.parse("-50.00-"))
        XCTAssertEqual(DecimalInput.parse("($50.00)"), -50)
        XCTAssertEqual(DecimalInput.parse("-$50.00"), -50)
        XCTAssertEqual(DecimalInput.parse("$50.00-"), -50)
    }

    func testMilesUnitIsNotMoney() {
        XCTAssertNil(DecimalInput.parse("500 miles", kind: .amount))
        XCTAssertEqual(DecimalInput.parse("500 miles", kind: .miles), 500)
        XCTAssertEqual(NumberParsing.parseMiles("450mi"), 450)
        XCTAssertEqual(NumberParsing.parseMiles("1,200mi."), 1200)
        XCTAssertEqual(NumberParsing.parseMiles("1,200 miles"), 1200)
    }

    func testNoBreakSpaceThousands() {
        XCTAssertEqual(DecimalInput.parse("2\u{00A0}500"), 2500)
        XCTAssertEqual(DecimalInput.parse("USD\u{00A0}2,500"), 2500)
        XCTAssertNil(DecimalInput.parse("100\n200"))
    }

    // MARK: Dates

    func testPricesAndVersionsAreNotDates() {
        XCTAssertEqual(ReceiptDateParser.normalize("Price $12.05", defaultYear: 2026), "")
        XCTAssertEqual(ReceiptDateParser.normalize("Diesel $3.29", defaultYear: 2026), "")
        XCTAssertEqual(ReceiptDateParser.normalize("1.2.3", defaultYear: 2026), "")
        XCTAssertEqual(ReceiptDateParser.normalize("Open 12/7/365", defaultYear: 2026), "")
        XCTAssertEqual(ReceiptDateParser.normalize("INV-05-12-12345", defaultYear: 2026), "")
        XCTAssertEqual(ReceiptDateParser.normalize("24/7", defaultYear: 2026), "")
    }

    func testRealNumericDatesStillParse() {
        XCTAssertEqual(ReceiptDateParser.normalize("03/15/2026", defaultYear: 2026), "2026-03-15")
        XCTAssertEqual(ReceiptDateParser.normalize("3/15", defaultYear: 2026), "2026-03-15")
        XCTAssertEqual(ReceiptDateParser.normalize("04.03.26", defaultYear: 2026), "2026-03-04")
        XCTAssertEqual(ReceiptDateParser.normalize("15.03.2026", defaultYear: 2026), "2026-03-15")
        XCTAssertEqual(ReceiptDateParser.normalize("03-15-26", defaultYear: 2026), "2026-03-15")
        XCTAssertEqual(ReceiptDateParser.normalize("Ref 02/30/2026 Date: 03/01/2026", defaultYear: 2026), "2026-03-01")
    }

    func testTextMonthDates() {
        XCTAssertEqual(ReceiptDateParser.normalize("Nov 27, 10 AM", defaultYear: 2026), "2026-11-27")
        XCTAssertEqual(ReceiptDateParser.normalize("Dec 23 1400", defaultYear: 2026), "2026-12-23")
        XCTAssertEqual(ReceiptDateParser.normalize("Nov 27th, 2025", defaultYear: 2026), "2025-11-27")
        XCTAssertEqual(ReceiptDateParser.normalize("27th Nov 2025", defaultYear: 2026), "2025-11-27")
        XCTAssertEqual(ReceiptDateParser.normalize("Pickup: 15 Jul 2026", defaultYear: 2025), "2026-07-15")
        XCTAssertEqual(ReceiptDateParser.normalize("Delivery may arrive May 5, 2026", defaultYear: 2025), "2026-05-05")
        XCTAssertEqual(ReceiptDateParser.normalize("Nov 27, 10:45", defaultYear: 2026), "2026-11-27")
    }

    func testInferYearAroundNewYearAndLeapDay() throws {
        let calendar = StrictDateCore.calendar
        let december = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20)))
        let january = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 2)))
        XCTAssertEqual(StrictDateCore.inferYear(month: 1, day: 3, reference: december), 2027)
        XCTAssertEqual(StrictDateCore.inferYear(month: 12, day: 30, reference: january), 2026)
        XCTAssertEqual(StrictDateCore.inferYear(month: 2, day: 29, reference: january), 2028)
    }

    func testMultilingualOrdinalsClockYearsAndLeapDay() throws {
        let today = try XCTUnwrap(ParserDay(year: 2026, month: 12, day: 20))
        XCTAssertEqual(
            MultilingualDate.extract("Nov 27th, 2025", today: today),
            ParserDay(year: 2025, month: 11, day: 27)
        )
        XCTAssertEqual(MultilingualDate.extract("Dec 23 1430", today: today), ParserDay(year: 2026, month: 12, day: 23))
        let late = try XCTUnwrap(ParserDay(year: 2027, month: 1, day: 10))
        XCTAssertEqual(MultilingualDate.extract("02/29", today: late), ParserDay(year: 2028, month: 2, day: 29))
    }

    // MARK: Sanitizer

    func testNestedQuantifierDetector() {
        XCTAssertTrue(ParseInputSanitizer.hasNestedUnboundedQuantifier("(a+)+"))
        XCTAssertTrue(ParseInputSanitizer.hasNestedUnboundedQuantifier("(a*)*"))
        XCTAssertTrue(ParseInputSanitizer.hasNestedUnboundedQuantifier("(?:\\d+,)*"))
        XCTAssertFalse(ParseInputSanitizer.hasNestedUnboundedQuantifier("(?:(?:a+))"))
        XCTAssertFalse(ParseInputSanitizer.hasNestedUnboundedQuantifier("(\\d{1,2})/(\\d{1,2})"))
        XCTAssertFalse(ParseInputSanitizer.hasNestedUnboundedQuantifier("[(+]+"))
    }

    func testHomoglyphsKeepRussianDates() {
        XCTAssertEqual(OcrHomoglyphs.fold("15ноя"), "15ноя")
        XCTAssertEqual(OcrHomoglyphs.fold("Pilоt"), "Pilot")
        XCTAssertEqual(OcrHomoglyphs.fold("1О0"), "1O0")
        XCTAssertEqual(OcrHomoglyphs.fold("заправка"), "заправка")
    }
}
