import XCTest
@testable import TruckoRigDomain

final class MonthWeekPickerTests: XCTestCase {

    private let zone = TimeZone(identifier: "America/New_York") ?? .current

    func testYearBounds() {
        XCTAssertEqual(MonthWeekPicker.yearBounds(availableYears: [], todayYear: 2026, initialYear: 2026), 2016...2026)
        let bounds = MonthWeekPicker.yearBounds(availableYears: [2024, 2025], todayYear: 2026, initialYear: 2025)
        XCTAssertEqual(bounds, 2024...2026)
    }

    func testFutureMonthsHidden() {
        XCTAssertEqual(MonthWeekPicker.months(year: 2026, todayYear: 2026, todayMonth: 11), Array(1...11))
        XCTAssertEqual(MonthWeekPicker.months(year: 2025, todayYear: 2026, todayMonth: 11), Array(1...12))
    }

    func testWeeksEndingInNovember2026SundayStart() throws {
        let week = TruckingWeek(weekStart: .sunday, timeZone: zone)
        let refs = MonthWeekPicker.weeks(year: 2026, month: 11, week: week)
        // Saturdays in Nov 2026: 7, 14, 21, 28. The week Nov 29 – Dec 5 belongs to December.
        XCTAssertEqual(refs.count, 4)
        let firstStart = try XCTUnwrap(week.startDate(of: refs[0]))
        XCTAssertEqual(week.calendar.component(.day, from: firstStart), 1)
        let spills = MonthWeekPicker.spillMonths(refs, year: 2026, month: 11, week: week)
        XCTAssertTrue(spills.isEmpty)
    }

    func testWeekSpillingFromPreviousMonth() {
        let week = TruckingWeek(weekStart: .sunday, timeZone: zone)
        // Dec 2026: first Saturday is Dec 5, its week starts Nov 29.
        let refs = MonthWeekPicker.weeks(year: 2026, month: 12, week: week)
        XCTAssertFalse(refs.isEmpty)
        let spills = MonthWeekPicker.spillMonths(refs, year: 2026, month: 12, week: week)
        XCTAssertEqual(spills.count, 1)
        XCTAssertEqual(week.calendar.component(.month, from: spills[0]), 11)
    }
}
