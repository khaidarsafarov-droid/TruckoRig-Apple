import XCTest
@testable import TruckoRigDomain

/// Cases from the Gemini review of the backup restore guard (#144).
final class BackupGeminiReviewTests: XCTestCase {
    private func assertError(_ json: String, _ expected: BackupDecodeError, line: UInt = #line) {
        XCTAssertThrowsError(try BackupDataCodec.decode(json), line: line) { error in
            XCTAssertEqual(error as? BackupDecodeError, expected, line: line)
        }
    }

    func testBooleanAndFractionalMoneyIsCorrupted() {
        assertError(#"{"schemaVersion":2,"loads":[{"id":"L1","totalRate":true}]}"#, .corrupted)
        assertError(#"{"schemaVersion":2,"loads":[{"id":"L1","totalRate":1250.50}]}"#, .corrupted)
        assertError(#"{"schemaVersion":2,"diesel":[{"id":"D1","pricePerGallon":3.899}]}"#, .corrupted)
        assertError(#"{"schemaVersion":2,"paychecks":[{"id":1,"grossAmount":{"cents":false}}]}"#, .corrupted)
        assertError(#"{"schemaVersion":2,"loads":[{"id":"L1","totalRate":18446744073709551615}]}"#, .corrupted)
    }

    func testWholeMoneyStillDecodes() throws {
        let decoded = try BackupDataCodec.decode(
            #"{"schemaVersion":2,"loads":[{"id":"L1","totalRate":250000}],"#
                + #""diesel":[{"id":"D1","pricePerGallon":{"thousandths":4502},"totalAmount":0}]}"#
        )
        XCTAssertEqual(decoded.loads.first?.totalRateCents, 250_000)
        XCTAssertEqual(decoded.diesel.first?.pricePerGallonThousandths, 4502)
    }

    func testCombiningMarkAfterAQuoteIsStillValidJson() throws {
        // U+0301 right after the opening quote merges with it into one Swift Character.
        let json = "{\"schemaVersion\":2,\"loads\":[{\"id\":\"L1\","
            + "\"pointA\":\"\u{0301}Москва\",\"rawMessage\":\"a\\\\\u{0306}\"}]}"
        let decoded = try BackupDataCodec.decode(json)
        XCTAssertEqual(decoded.loads.count, 1)
    }

    func testNullOrSettingsOnlyIsNotAJournal() {
        assertError(#"{"schemaVersion":2,"appSettings":null}"#, .invalidFormat)
        assertError(#"{"schemaVersion":2,"appSettings":{}}"#, .invalidFormat)
        assertError(#"{"schemaVersion":2,"loads":null,"paychecks":null}"#, .invalidFormat)
        assertError(#"{"schemaVersion":2,"loads":[],"appSettings":"nope"}"#, .invalidFormat)
        assertError(#"{"version":1,"photos":[]}"#, .invalidFormat)
    }

    func testDepthLimitIsExactlyThirtyTwo() throws {
        // The root object is one level and `[]` another, so 30 wrappers reach 32 and 31 reach 33.
        func nested(_ wrappers: Int) -> String {
            var value = "[]"
            for _ in 0..<wrappers { value = "[\(value)]" }
            return "{\"loads\":[],\"deep\":\(value)}"
        }
        XCTAssertNoThrow(try BackupDataCodec.decode(nested(30)))
        assertError(nested(31), .corrupted)
        let braces = String(repeating: "{", count: 40)
        XCTAssertNoThrow(try BackupDataCodec.decode("{\"loads\":[{\"id\":\"L1\",\"rawMessage\":\"\(braces)\"}]}"))
    }
}
