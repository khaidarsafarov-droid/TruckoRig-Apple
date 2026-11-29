import XCTest
@testable import TruckoRigDomain

final class GoalPlanToolsTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC") ?? .current
        return cal
    }

    private func day(_ value: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: value)) ?? Date()
    }

    func testOffDayMovesScheduleAndNeed() {
        let progress = WeeklyGoalProgress(
            targetAmount: 15_000,
            currentGross: 8_200,
            remainingAmount: 6_800,
            daysRemainingInWeek: 4,
            dailyTargetNeeded: 1_700,
            expectedGrossByNow: 8_571.43
        )
        // Week Sun 22 … Sat 28, today Wed 25, Saturday off.
        let out = GoalWorkDays.adjust(progress, start: day(22), today: day(25), off: [day(28)], calendar: calendar)
        XCTAssertEqual(out.daysRemainingInWeek, 3)
        XCTAssertEqual(out.dailyTargetNeeded, 2_266.67, accuracy: 0.01)
        XCTAssertEqual(out.expectedGrossByNow, 10_000, accuracy: 0.01)
        let same = GoalWorkDays.adjust(progress, start: day(22), today: day(25), off: [], calendar: calendar)
        XCTAssertEqual(same, progress)
    }

    func testLoadNeedRoundsMilesUp() {
        let need = GoalPlanTools.loadNeed(remaining: 6_800, workDaysLeft: 3, ratePerMile: 2.6)
        XCTAssertEqual(need?.milesOneLoad, 2_620)
        XCTAssertEqual(need?.perLoadIfTwo, 3_400)
        XCTAssertNil(GoalPlanTools.loadNeed(remaining: 0, workDaysLeft: 3, ratePerMile: 2.6))
    }

    func testOfferStreakAndChange() {
        XCTAssertEqual(GoalPlanTools.leftAfterOffer(remaining: 6_800, offer: 7_000), 0)
        XCTAssertEqual(GoalPlanTools.leftAfterOffer(remaining: 6_800, offer: 3_000), 3_800)
        XCTAssertEqual(GoalPlanTools.streak(metNewestFirst: [true, true, false, true]), 2)
        XCTAssertEqual(GoalPlanTools.changePercent(current: 8_200, previous: 15_400), -47)
        XCTAssertNil(GoalPlanTools.changePercent(current: 8_200, previous: 0))
    }
}
