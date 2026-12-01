import XCTest
@testable import TruckoRigDomain

final class GoalHeadlineTests: XCTestCase {
    private func progress(
        gross: Double,
        target: Double = 15_000,
        expected: Double = 8_000,
        days: Int = 4
    ) -> WeeklyGoalProgress {
        WeeklyGoalProgress(
            targetAmount: target,
            currentGross: gross,
            daysActiveCalendar: days,
            expectedGrossByNow: expected
        )
    }

    func testVerdictAheadBehindOnPace() {
        XCTAssertEqual(GoalHeadline.verdict(progress(gross: 9_000)), GoalVerdict(kind: .ahead, amount: 1_000))
        XCTAssertEqual(GoalHeadline.verdict(progress(gross: 6_200)), GoalVerdict(kind: .behind, amount: 1_800))
        XCTAssertEqual(GoalHeadline.verdict(progress(gross: 8_030)).kind, .onPace)
    }

    func testGoalMetHasNoNegativeNumbers() {
        let met = progress(gross: 16_250, days: 5)
        XCTAssertEqual(GoalHeadline.verdict(met), GoalVerdict(kind: .met, amount: 1_250))
        XCTAssertTrue(GoalHeadline.isGoalMet(met))
        XCTAssertEqual(GoalHeadline.overGoal(progress(gross: 1_000)), 0)
        XCTAssertEqual(GoalHeadline.averagePerDay(met), 3_250)
    }

    func testNoGoalIsNeutral() {
        XCTAssertEqual(GoalHeadline.verdict(progress(gross: 5_000, target: 0)).kind, .none)
        XCTAssertFalse(GoalHeadline.isGoalMet(progress(gross: 5_000, target: 0)))
    }

    func testRateAndCompactGoal() {
        XCTAssertEqual(GoalHeadline.ratePerMile(gross: 8_200, miles: 3_150) ?? 0, 2.603, accuracy: 0.001)
        XCTAssertNil(GoalHeadline.ratePerMile(gross: 8_200, miles: 0))
        XCTAssertEqual(GoalHeadline.compactGoal(12_000), "$12K")
        XCTAssertEqual(GoalHeadline.compactGoal(12_500), "$12.5K")
        XCTAssertEqual(GoalHeadline.compactGoal(13_250), "$13,250")
    }
}
