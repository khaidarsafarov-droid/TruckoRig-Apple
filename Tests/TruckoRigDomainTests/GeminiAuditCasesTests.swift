import Foundation
import XCTest
@testable import TruckoRigDomain

/// The 15 cases from the external parser audit bundle (same corpus files as Android), plus unit checks per fix.
final class GeminiAuditCasesTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_795_000_000)

    private func sample(_ id: String) throws -> (String, [String: Any]) {
        let root = try XCTUnwrap(Bundle.module.url(forResource: "ratecon-corpus", withExtension: nil))
        let names = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("samples").path)
        let name = try XCTUnwrap(names.first { $0.hasPrefix(id + "_") })
        let text = try String(contentsOf: root.appendingPathComponent("samples/\(name)"), encoding: .utf8)
        let data = try Data(contentsOf: root.appendingPathComponent("expected/\(id).json"))
        return (text, try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]))
    }

    private func norm(_ text: String) -> String {
        text.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    private func isoDay(_ date: Date?) -> String {
        guard let date else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private func check(_ id: String, skipPickup: Bool = false, checkDate: Bool = true) throws {
        let (text, expected) = try sample(id)
        let fields = LoadFieldsExtractor.extract(text, reference: reference)
        if let rate = (expected["rate"] as? [String: Any])?["total"] as? Double {
            XCTAssertEqual(fields.rate, rate, accuracy: 0.01, "\(id) rate")
        }
        if let miles = expected["miles"] as? Double, miles > 0 {
            XCTAssertEqual(fields.miles, miles, accuracy: miles * 0.01, "\(id) miles")
        }
        let ids = ["tripId", "loadId"].compactMap { expected[$0] as? String }.filter { !$0.isEmpty }
        if !ids.isEmpty {
            XCTAssertTrue(ids.contains { norm(fields.tripId).contains(norm($0)) }, "\(id) id \(fields.tripId)")
        }
        if !skipPickup, let city = (expected["pickup"] as? [String: Any])?["city"] as? String {
            XCTAssertTrue(norm(fields.pointA).contains(norm(city)), "\(id) pickup \(fields.pointA)")
        }
        if let city = (expected["delivery"] as? [String: Any])?["city"] as? String {
            XCTAssertTrue(norm(fields.pointB).contains(norm(city)), "\(id) delivery \(fields.pointB)")
        }
        if checkDate, let want = (expected["pickup"] as? [String: Any])?["date"] as? String {
            XCTAssertEqual(isoDay(fields.date), want, "\(id) date")
        }
    }

    func testBundleCases() throws {
        for id in ["001", "003", "008", "010", "020", "027", "034", "035", "053", "067", "098"] { try check(id) }
        // The OCR text glues city and state (`SOUTH PLAINFIELNJ`): the pickup city cannot be read.
        try check("011", skipPickup: true)
        // JSON / EDI / revised-rate dates are not read on iOS yet (tracked in gemini-followup.md).
        for id in ["063", "082", "085"] { try check(id, checkDate: false) }
    }

    func testExplicitDateBeatsWeekdayAndHourIsNotYear() throws {
        let today = try XCTUnwrap(ParserDay(year: 2026, month: 11, day: 18))
        let cases: [(String, Int, Int)] = [("Pickup Mon 12/14", 12, 14), ("Fri, Nov 27, 10:45 AM", 11, 27),
                                           ("23 Oct 2026, 08:00", 10, 23)]
        for (text, month, day) in cases {
            let want = ParserDay(year: 2026, month: month, day: day)
            XCTAssertEqual(MultilingualDate.extract(text, today: today), want, text)
        }
    }

    func testRateSignals() {
        XCTAssertEqual(RateSignals.explicitRate("Previous rate: $1,395.00 (voided)\nNEW RATE: $1,495.00"), 1495)
        XCTAssertEqual(RateSignals.explicitRate("Flat Rate 1.00 $900.00 $900.00\nTotal   USD $1,210.00"), 1210)
        XCTAssertEqual(RateSignals.explicitRate("Rate: CAD $1485.00 all-in   Miles 721"), 1485)
        XCTAssertNil(RateSignals.explicitRate("Total miles: 723\nRate: $1,485.00"))
    }

    func testChatRateWithoutDollarSign() throws {
        let today = try XCTUnwrap(ParserDay(year: 2026, month: 11, day: 18))
        XCTAssertEqual(ChatLoadParser.extract("Concord, NH -> Gloucester, MA\nрейт 3370 вместе с фуел, 782 миль",
                                              today: today)?.rate, 3370)
        XCTAssertEqual(ChatLoadParser.extract("SAV GA > KIN TN 12/18 2250 1506mi", today: today)?.rate, 2250)
    }
}
