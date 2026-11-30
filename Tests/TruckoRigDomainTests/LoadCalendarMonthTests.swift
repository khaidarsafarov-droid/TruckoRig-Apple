import XCTest
@testable import TruckoRigDomain

final class LoadCalendarMonthTests: XCTestCase {

    private func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    func testNovember2026StartsOnSundayWithSundayWeeks() throws {
        let cal = calendar(firstWeekday: 1)
        let grid = try XCTUnwrap(LoadCalendarMonth(year: 2026, month: 11, calendar: cal))
        XCTAssertEqual(grid.weeks.count, 5)
        XCTAssertTrue(grid.weeks.allSatisfy { $0.count == 7 })
        XCTAssertEqual(grid.weeks[0][0].day, 1)
        XCTAssertTrue(grid.weeks[0][0].inMonth)
        XCTAssertEqual(grid.weeks[4][1].day, 30)
        XCTAssertFalse(grid.weeks[4][2].inMonth)
        XCTAssertEqual(grid.weeks[4][2].day, 1)
    }

    func testMondayStartAddsLeadingDaysFromPreviousMonth() throws {
        let cal = calendar(firstWeekday: 2)
        let grid = try XCTUnwrap(LoadCalendarMonth(year: 2026, month: 11, calendar: cal))
        XCTAssertEqual(grid.weeks.count, 6)
        XCTAssertFalse(grid.weeks[0][0].inMonth)
        XCTAssertEqual(grid.weeks[0][0].day, 26)
        XCTAssertEqual(grid.weeks[0][6].day, 1)
        XCTAssertTrue(grid.weeks[0][6].inMonth)
    }

    func testSpillMonths() throws {
        let sunday = calendar(firstWeekday: 1)
        let november = try XCTUnwrap(LoadCalendarMonth(year: 2026, month: 11, calendar: sunday))
        let december = try XCTUnwrap(sunday.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        XCTAssertEqual(november.spillMonths(calendar: sunday), [december])

        let monday = calendar(firstWeekday: 2)
        let mondayGrid = try XCTUnwrap(LoadCalendarMonth(year: 2026, month: 11, calendar: monday))
        let october = try XCTUnwrap(monday.date(from: DateComponents(year: 2026, month: 10, day: 1)))
        XCTAssertEqual(mondayGrid.spillMonths(calendar: monday), [october, december])
    }

    func testShiftAcrossYear() {
        XCTAssertTrue(LoadCalendarMonth.shifted(year: 2026, month: 12, by: 1) == (2027, 1))
        XCTAssertTrue(LoadCalendarMonth.shifted(year: 2026, month: 1, by: -1) == (2025, 12))
        XCTAssertTrue(LoadCalendarMonth.shifted(year: 2026, month: 6, by: 0) == (2026, 6))
    }

    func testDaysWithLoadsCoverPickupThroughFinish() throws {
        let cal = calendar(firstWeekday: 1)
        let pickup = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 9)))
        let finish = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 11, day: 5, hour: 18)))
        let single = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 7)))
        let days = LoadCalendarMonth.daysWithLoads([(pickup, finish), (single, nil)], calendar: cal)
        let expected = [3, 4, 5, 20].compactMap { cal.date(from: DateComponents(year: 2026, month: 11, day: $0)) }
        XCTAssertEqual(days, Set(expected))
    }
}
