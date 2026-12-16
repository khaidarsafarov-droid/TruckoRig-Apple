import XCTest
@testable import TruckoRigDomain

final class GoalNudgePlanTests: XCTestCase {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Chicago") ?? .current
        return cal
    }

    private func date(_ day: Int, _ hour: Int = 9) -> Date {
        // November 2026: Sunday the 22nd starts the week.
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour)) ?? .distantPast
    }

    private func plan(
        gross: Double,
        now: Int,
        weekStart: Int = 22,
        target: Double = 10_000,
        includePace: Bool = true,
        quiet: (enabled: Bool, start: Int, end: Int) = (false, 22 * 60, 7 * 60)
    ) -> [GoalNudge] {
        GoalNudgePlan.plan(
            target: target,
            gross: gross,
            now: date(now),
            weekStart: date(weekStart, 0),
            calendar: calendar,
            includePace: includePace,
            quiet: quiet
        )
    }

    func testShortWeekGetsThursdayAndSaturday() {
        let nudges = plan(gross: 4_000, now: 23)
        XCTAssertEqual(nudges.map(\.kind), [.pace, .weekShort])
        XCTAssertEqual(nudges[0].fireAt, date(26, 15))
        XCTAssertEqual(nudges[0].amount, 6_000)
        XCTAssertEqual(nudges[1].fireAt, date(28, 18))
    }

    func testMetWeekSkipsPaceAndCelebratesSaturday() {
        let nudges = plan(gross: 11_200, now: 23)
        XCTAssertEqual(nudges.map(\.kind), [.weekMet])
        XCTAssertEqual(nudges[0].amount, 1_200)
    }

    func testPastThursdayOnlySaturdayLeft() {
        let nudges = plan(gross: 4_000, now: 27)
        XCTAssertEqual(nudges.map(\.kind), [.weekShort])
    }

    func testFreePlanSkipsPaceAndNoGoalSkipsAll() {
        let free = plan(gross: 4_000, now: 23, includePace: false)
        XCTAssertEqual(free.map(\.kind), [.weekShort])
        XCTAssertTrue(plan(gross: 0, now: 23, target: 0).isEmpty)
    }

    func testWeekEndingFridaySkipsSaturdayOfNextWeek() {
        // Week Saturday 21st – Friday 27th: Saturday 28th belongs to the next week.
        let nudges = plan(gross: 4_000, now: 23, weekStart: 21)
        XCTAssertEqual(nudges.map(\.kind), [.pace])
    }

    func testQuietHoursMoveSaturdayLater() {
        let nudges = plan(gross: 4_000, now: 23, quiet: (true, 17 * 60, 19 * 60))
        XCTAssertEqual(nudges.last?.fireAt, date(28, 19))
    }
}
