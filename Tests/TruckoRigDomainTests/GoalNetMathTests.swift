import XCTest
@testable import TruckoRigDomain

final class GoalNetMathTests: XCTestCase {
    private let midweek = WeeklyGoalProgress(
        targetAmount: 15_000,
        currentGross: 8_200,
        progressPercent: 54.7,
        remainingAmount: 6_800,
        daysRemainingInWeek: 3,
        dailyTargetNeeded: 2_266.67,
        paceStatus: .behind
    )

    func testAfterDieselSubtractsTheWeeksDiesel() {
        let net = GoalNetMath.afterDiesel(midweek, weekDiesel: 1_400)
        XCTAssertEqual(net.currentGross, 6_800)
        XCTAssertEqual(net.remainingAmount, 8_200)
        XCTAssertEqual(net.progressPercent, 45.33, accuracy: 0.01)
        XCTAssertEqual(net.dailyTargetNeeded, 2_733.33, accuracy: 0.01)
        XCTAssertEqual(net.targetAmount, 15_000)
    }

    func testGrossMetButNetShortIsNotMet() {
        var met = midweek
        met.currentGross = 15_500
        met.paceStatus = .goalMet
        met.dailyTargetNeeded = 0
        let net = GoalNetMath.afterDiesel(met, weekDiesel: 1_000)
        XCTAssertEqual(net.paceStatus, .behind)
        XCTAssertEqual(net.remainingAmount, 500)
        XCTAssertGreaterThan(net.dailyTargetNeeded, 0)
    }

    func testBreakevenPerMode() {
        XCTAssertNil(GoalNetMath.breakeven(earned: 5_000, fixedCosts: 0, weekDiesel: 900, mode: .gross))
        let gross = GoalNetMath.breakeven(earned: 5_000, fixedCosts: 3_000, weekDiesel: 900, mode: .gross)
        XCTAssertEqual(gross, GoalBreakeven(threshold: 3_900, reached: true, left: 0))
        let net = GoalNetMath.breakeven(earned: 2_500, fixedCosts: 3_000, weekDiesel: 900, mode: .afterDiesel)
        XCTAssertEqual(net, GoalBreakeven(threshold: 3_000, reached: false, left: 500))
    }
}
