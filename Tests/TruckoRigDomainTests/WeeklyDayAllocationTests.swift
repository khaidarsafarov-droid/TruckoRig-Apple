import XCTest
@testable import TruckoRigDomain

/// Android #553: a load's gross is spread over pickup…finish, and the plan uses goal ÷ 7.
final class WeeklyDayAllocationTests: XCTestCase {

    private let week = TruckingWeek(weekStart: .sunday, timeZone: testTimeZone)

    func testFourDayLoadSplitsEvenlyToTheCent() {
        // Screenshot case: $8,082.92 over Sun 29 Nov … Wed 2 Dec.
        let load = DayAllocationLoad(
            pickup: makeDate(2026, 11, 29, 8, 0),
            finish: makeDate(2026, 12, 2, 18, 0),
            rate: 8_082.92
        )
        let byDay = WeeklyDayAllocation.centsByDay([load], calendar: week.calendar)
        XCTAssertEqual(byDay.count, 4)
        XCTAssertEqual(byDay.values.reduce(0, +), 808_292)
        XCTAssertEqual(byDay[week.calendar.startOfDay(for: makeDate(2026, 11, 29, 8, 0))], 202_073)
        XCTAssertEqual(Set(byDay.values), [202_073])
    }

    func testRemainderCentsGoToTheFirstDays() {
        let load = DayAllocationLoad(
            pickup: makeDate(2026, 11, 29, 8, 0),
            finish: makeDate(2026, 12, 1, 8, 0),
            rate: 100
        )
        let byDay = WeeklyDayAllocation.centsByDay([load], calendar: week.calendar)
        let days = byDay.keys.sorted()
        XCTAssertEqual(days.map { byDay[$0] ?? 0 }, [3_334, 3_333, 3_333])
    }

    func testTonuAndBackwardsFinishUseOnlyThePickupDay() {
        let tonu = DayAllocationLoad(
            pickup: makeDate(2026, 11, 29, 8, 0),
            finish: makeDate(2026, 12, 3, 8, 0),
            rate: 250,
            isCancelled: true
        )
        let backwards = DayAllocationLoad(
            pickup: makeDate(2026, 11, 30, 8, 0),
            finish: makeDate(2026, 11, 28, 8, 0),
            rate: 10
        )
        XCTAssertEqual(WeeklyDayAllocation.activeDays(tonu, calendar: week.calendar).count, 1)
        XCTAssertEqual(WeeklyDayAllocation.activeDays(backwards, calendar: week.calendar).count, 1)
    }

    func testOverlappingLoadsAddUp() {
        let first = DayAllocationLoad(
            pickup: makeDate(2026, 11, 29, 8, 0),
            finish: makeDate(2026, 11, 30, 8, 0),
            rate: 200
        )
        let second = DayAllocationLoad(pickup: makeDate(2026, 11, 30, 12, 0), finish: nil, rate: 50)
        let byDay = WeeklyDayAllocation.centsByDay([first, second], calendar: week.calendar)
        XCTAssertEqual(byDay[week.calendar.startOfDay(for: makeDate(2026, 11, 30, 8, 0))], 15_000)
    }

    func testRowsUseGoalOverSevenAndFillEmptyFutureDays() {
        let calendar = week.calendar
        let start = makeDate(2026, 11, 29, 0, 0)
        let load = DayAllocationLoad(pickup: start, finish: makeDate(2026, 12, 2, 18, 0), rate: 8_082.92)
        let target = MoneyCents.fromDollars(15_000)
        let norm = WeeklyDayPlan.dailyNorm(target: target)
        XCTAssertEqual(norm.cents, 214_286)
        let rows = WeeklyDayPlan.rows(
            weekStart: start,
            today: makeDate(2026, 11, 29, 12, 0),
            grossCentsByDay: WeeklyDayAllocation.centsByDay([load], calendar: calendar),
            dailyNorm: norm,
            target: target,
            calendar: calendar
        )
        XCTAssertEqual(rows.count, 7)
        XCTAssertEqual(rows[0].status, .today)
        XCTAssertEqual(rows[0].planPercent, 94)
        XCTAssertEqual(rows[1].status, .futureBooked)
        XCTAssertEqual(rows[4].status, .future)
        let fill = rows.reduce(Int64(0)) { $0 + $1.needed.cents }
        let gross = rows.reduce(Int64(0)) { $0 + $1.gross.cents }
        XCTAssertEqual(fill + gross, target.cents)
        XCTAssertEqual(rows[1].needed.cents, 0)
    }

    func testPastDayMetUsesTheNormNotTheRemainder() {
        let calendar = week.calendar
        let start = makeDate(2026, 11, 29, 0, 0)
        let target = MoneyCents.fromDollars(7_000)
        let rows = WeeklyDayPlan.rows(
            weekStart: start,
            today: makeDate(2026, 12, 2, 12, 0),
            grossCentsByDay: [calendar.startOfDay(for: start): 100_000],
            dailyNorm: WeeklyDayPlan.dailyNorm(target: target),
            target: target,
            calendar: calendar
        )
        XCTAssertEqual(rows[0].status, .pastMet)
        XCTAssertEqual(rows[1].status, .pastMissed)
    }

    func testDaysOffRaiseTheNormAndGetNoFill() {
        let calendar = week.calendar
        let start = makeDate(2026, 11, 29, 0, 0)
        let target = MoneyCents.fromDollars(10_000)
        let restPast = calendar.startOfDay(for: makeDate(2026, 11, 30, 0, 0))
        let restFuture = calendar.startOfDay(for: makeDate(2026, 12, 4, 0, 0))
        let norm = WeeklyDayPlan.dailyNorm(target: target, workDays: 5)
        XCTAssertEqual(norm.cents, 200_000)
        XCTAssertEqual(WeeklyDayPlan.dailyNorm(target: target, workDays: 7), WeeklyDayPlan.dailyNorm(target: target))
        let rows = WeeklyDayPlan.rows(
            weekStart: start,
            today: makeDate(2026, 12, 1, 12, 0),
            grossCentsByDay: [calendar.startOfDay(for: start): 200_000],
            dailyNorm: norm,
            target: target,
            calendar: calendar,
            off: [restPast, restFuture]
        )
        XCTAssertEqual(rows[0].status, .pastMet)
        XCTAssertEqual(rows[1].status, .pastMet, "a rested day is not a miss")
        XCTAssertEqual(rows[5].needed.cents, 0, "no fill-in on a day off")
        let fill = rows.reduce(Int64(0)) { $0 + $1.needed.cents }
        XCTAssertEqual(fill, 800_000)
        XCTAssertEqual(rows[3].needed.cents, 266_667)
    }
}
