import XCTest
@testable import TruckoRigDomain

final class TelegramRetryPolicyTests: XCTestCase {
    func testRetryAfterIsReadFrom429Body() {
        let body = #"{"ok":false,"error_code":429,"description":"Too Many Requests", "#
            + #""parameters":{"retry_after":7}}"#
        XCTAssertEqual(TelegramRetryPolicy.retryAfter(status: 429, body: body), 7)
        XCTAssertEqual(TelegramRetryPolicy.retryAfter(status: 429, body: ""), 1)
        XCTAssertNil(TelegramRetryPolicy.retryAfter(status: 500, body: "{}"))
    }

    func testSendRetriesBackOffThenGiveUp() {
        XCTAssertEqual(TelegramRetryPolicy.sendRetryDelay(attempt: 0, status: 500, retryAfter: nil), 1)
        XCTAssertEqual(TelegramRetryPolicy.sendRetryDelay(attempt: 1, status: nil, retryAfter: nil), 3)
        XCTAssertEqual(TelegramRetryPolicy.sendRetryDelay(attempt: 2, status: 502, retryAfter: nil), 9)
        XCTAssertNil(TelegramRetryPolicy.sendRetryDelay(attempt: 3, status: 500, retryAfter: nil))
    }

    func testSendRetryHonorsRetryAfterAndStopsOn401() {
        XCTAssertEqual(TelegramRetryPolicy.sendRetryDelay(attempt: 0, status: 429, retryAfter: 12), 12)
        XCTAssertEqual(TelegramRetryPolicy.sendRetryDelay(attempt: 0, status: 429, retryAfter: 600), 60)
        XCTAssertNil(TelegramRetryPolicy.sendRetryDelay(attempt: 0, status: 401, retryAfter: nil))
        XCTAssertNil(TelegramRetryPolicy.sendRetryDelay(attempt: 0, status: 403, retryAfter: nil))
    }

    func testPoisonRetriesAreSpacedFiveThenFifteenSeconds() {
        XCTAssertEqual(TelegramRetryPolicy.poisonRetryDelaySeconds(failures: 1), 5)
        XCTAssertEqual(TelegramRetryPolicy.poisonRetryDelaySeconds(failures: 2), 15)
        XCTAssertFalse(TelegramSyncRules.shouldDeadLetter(previousFailures: 1))
        XCTAssertTrue(TelegramSyncRules.shouldDeadLetter(previousFailures: 2))
    }

}
