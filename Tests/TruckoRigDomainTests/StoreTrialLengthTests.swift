import XCTest
@testable import TruckoRigDomain

final class StoreTrialLengthTests: XCTestCase {
    func testFallbacksMatchTheOwnersDecision() {
        XCTAssertEqual(StoreTrialLength.fallback(for: .monthly).days, 14)
        XCTAssertEqual(StoreTrialLength.fallback(for: .annual).days, 14)
        XCTAssertEqual(
            StoreTrialLength.fallback(for: .monthly),
            StoreTrialLength.fallback(for: .annual)
        )
        XCTAssertNil(StoreTrialLength.fallback(for: .monthly).months)
    }

    func testStoreValueWinsOverTheFallback() {
        let week = StoreTrialLength(periodValue: 1, unit: .week, periodCount: 1)
        XCTAssertEqual(StoreTrialLength.resolved(week, plan: .annual).days, 7)
        XCTAssertEqual(StoreTrialLength.resolved(nil, plan: .annual).days, 14)
    }

    func testPeriodCountAndUnits() {
        XCTAssertEqual(StoreTrialLength(periodValue: 1, unit: .week, periodCount: 2).days, 14)
        XCTAssertEqual(StoreTrialLength(periodValue: 1, unit: .month, periodCount: 1).months, 1)
        XCTAssertEqual(StoreTrialLength(periodValue: 1, unit: .year, periodCount: 1).months, 12)
        XCTAssertEqual(StoreTrialLength(periodValue: 0, unit: .day, periodCount: 0).days, 1)
    }
}
