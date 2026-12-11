import XCTest
@testable import TruckoRigDomain

/// Maintenance screen redesign (Gemini review 1–8): Done form, rollover, calibration,
/// due-soon / overdue, whichever-first, summary and the backup fields shared with Android.
final class MaintenanceRedesignTests: XCTestCase {

    private let week = TruckingWeek(weekStart: .sunday, timeZone: testTimeZone)
    private var calendar: Calendar { week.calendar }
    private let today = makeDate(2026, 12, 11, 12)

    private func millis(_ date: Date) -> Int64 { MaintenanceMileage.millis(date) }

    private func oilTask(
        odometer: Double = 100_000,
        interval: Double = 15_000,
        repeatDays: Int? = nil,
        due: String? = nil
    ) -> MaintenanceTask {
        MaintenanceTask(
            id: "oil",
            title: "Oil change",
            startDate: "2026-09-01",
            reminderType: .miles,
            intervalMiles: interval,
            odometerAtStart: odometer,
            dueDate: due,
            createdAt: millis(makeDate(2026, 9, 1, 12)),
            updatedAt: millis(makeDate(2026, 9, 1, 12)),
            repeatIntervalDays: repeatDays
        )
    }

    private func dateTask(due: String, repeatDays: Int? = 365) -> MaintenanceTask {
        MaintenanceTask(
            id: "dot",
            title: "Annual DOT inspection",
            startDate: "2025-12-20",
            reminderType: .date,
            dueDate: due,
            createdAt: millis(makeDate(2025, 12, 20, 12)),
            updatedAt: millis(makeDate(2025, 12, 20, 12)),
            repeatIntervalDays: repeatDays
        )
    }

    private func load(_ id: String, miles: Double, delivered: Date) -> MaintenanceMileage.LoadInput {
        MaintenanceMileage.LoadInput(
            tripId: "",
            id: id,
            miles: miles,
            date: MaintenanceMileage.isoDay(delivered, calendar: testCalendar()),
            lastDeliveryAt: delivered
        )
    }

    private func testCalendar() -> Calendar {
        TruckingWeek(weekStart: .sunday, timeZone: testTimeZone).calendar
    }

    private func progress(
        _ task: MaintenanceTask,
        loads: [MaintenanceMileage.LoadInput] = [],
        calibration: OdometerCalibration? = nil,
        tasks: [MaintenanceTask]? = nil,
        entries: [MaintenanceArchiveEntry] = []
    ) -> MaintenanceProgress {
        let truck = MaintenanceOdometer.truckEstimate(
            calibration: calibration,
            tasks: tasks ?? [task],
            entries: entries,
            loads: loads,
            now: today,
            calendar: calendar
        )
        return MaintenanceMileage.progress(task: task, loads: loads, today: today, week: week, truck: truck)
    }

    // MARK: - 1. Done form and rollover

    func testDoneRollsTheReminderFromTheEnteredOdometerAndDoneDate() throws {
        let task = oilTask(repeatDays: 90)
        var draft = MaintenanceDoneDraft(task: task, today: "2026-12-10", estimate: 114_500)
        XCTAssertEqual(draft.odometer, "114500")
        XCTAssertTrue(draft.scheduleNext)
        draft.odometer = "114800"
        draft.cost = "350.25"
        draft.shop = "  Speedco  "
        draft.lines = [MaintenanceArchiveLineDraft(description: "Air filter", amount: "40")]
        let now = millis(makeDate(2026, 12, 10, 18))

        let outcome = try XCTUnwrap(draft.apply(to: task, nowMillis: now, calendar: calendar))

        XCTAssertEqual(outcome.entries.map(\.description), ["Oil change", "Air filter"])
        XCTAssertEqual(outcome.entries.map(\.amount.cents), [35_025, 4_000])
        XCTAssertEqual(Set(outcome.entries.map(\.odometer)), [114_800])
        XCTAssertEqual(Set(outcome.entries.map(\.category)), ["oil"])
        XCTAssertEqual(Set(outcome.entries.map(\.serviceName)), ["Speedco"])
        XCTAssertEqual(Set(outcome.entries.map(\.createdAt)), [now])
        XCTAssertEqual(draft.totalCents().cents, 39_025)

        let next = outcome.task
        XCTAssertEqual(next.id, task.id)
        XCTAssertFalse(next.isCompleted)
        XCTAssertEqual(next.startDate, "2026-12-10")
        XCTAssertEqual(next.odometerAtStart, 114_800)
        XCTAssertEqual((next.odometerAtStart ?? 0) + (next.intervalMiles ?? 0), 129_800)
        XCTAssertEqual(next.dueDate, "2027-03-10")
        XCTAssertEqual(next.createdAt, now)
        XCTAssertNil(next.notifiedAt)

        // Loads finished before the save do not count toward the new cycle.
        let fresh = MaintenanceMileage.progress(
            task: next,
            loads: [load("before", miles: 500, delivered: makeDate(2026, 12, 10, 9))],
            today: makeDate(2026, 12, 11, 12),
            week: week
        )
        XCTAssertEqual(fresh.targetOdometer, 129_800)
        XCTAssertEqual(fresh.milesDrivenSinceStart, 0)
    }

    func testDoneWithoutScheduleNextClosesTheReminderButKeepsTheVisit() throws {
        var draft = MaintenanceDoneDraft(task: oilTask(), today: "2026-12-10", estimate: 115_000)
        draft.scheduleNext = false
        let outcome = try XCTUnwrap(draft.apply(to: oilTask(), nowMillis: 42, calendar: calendar))
        XCTAssertTrue(outcome.task.isCompleted)
        XCTAssertEqual(outcome.task.completedAt, 42)
        XCTAssertEqual(outcome.entries.count, 1)
    }

    func testDateOnlyRolloverMovesTheDueDateByTheDayInterval() throws {
        let task = dateTask(due: "2026-12-20")
        let draft = MaintenanceDoneDraft(task: task, today: "2026-12-11", estimate: nil)
        let outcome = try XCTUnwrap(draft.apply(to: task, nowMillis: 1, calendar: calendar))
        XCTAssertEqual(outcome.task.dueDate, "2027-12-11")
        XCTAssertEqual(outcome.entries.first?.category, "inspection")
        XCTAssertNil(outcome.entries.first?.odometer)
    }

    func testOneTimeReminderDoesNotScheduleNextByDefault() {
        let task = MaintenanceTask(
            title: "Fix mirror",
            startDate: "2026-12-01",
            reminderType: .date,
            dueDate: "2026-12-30"
        )
        XCTAssertFalse(MaintenanceRollover.repeats(task))
        XCTAssertFalse(MaintenanceDoneDraft(task: task, today: "2026-12-11", estimate: nil).scheduleNext)
    }

    // MARK: - Odometer validation (warn, still allow)

    func testOdometerWarningsAreSoftAndValidationCatchesBadInput() {
        let task = oilTask()
        var draft = MaintenanceDoneDraft(task: task, today: "2026-12-11", estimate: 160_000)
        draft.odometer = "99000"
        XCTAssertEqual(draft.warnings(task: task, estimate: 160_000), [.belowPrevious, .farFromEstimate])
        XCTAssertNil(draft.validationError(task: task), "warnings must not block saving")
        XCTAssertNotNil(draft.apply(to: task, nowMillis: 1, calendar: calendar))

        draft.odometer = "150000"
        XCTAssertEqual(draft.warnings(task: task, estimate: 160_000), [])
        draft.odometer = "210001"
        XCTAssertEqual(draft.warnings(task: task, estimate: 160_000), [.farFromEstimate])

        draft.odometer = "abc"
        XCTAssertEqual(draft.validationError(task: task), .invalidOdometer)
        draft.odometer = ""
        XCTAssertEqual(draft.validationError(task: task), .missingOdometer)
        draft.scheduleNext = false
        XCTAssertNil(draft.validationError(task: task))
        draft.cost = "-5"
        XCTAssertEqual(draft.validationError(task: task), .invalidAmount)
    }

    // MARK: - 6. Calibration

    func testEstimateStartsFromTheNewestReadingPlusLaterLoads() {
        let task = oilTask()
        let calibration = OdometerCalibration(value: 120_000, at: millis(makeDate(2026, 12, 1, 12)))
        let loads = [
            load("old", miles: 500, delivered: makeDate(2026, 11, 20, 12)),
            load("new", miles: 800, delivered: makeDate(2026, 12, 5, 15)),
        ]
        let estimate = MaintenanceOdometer.estimate(
            calibration: calibration,
            tasks: [task],
            entries: [],
            loads: loads,
            now: today,
            calendar: calendar
        )
        XCTAssertEqual(estimate, 120_800)

        // Without a calibration the reminder's own reading is the anchor.
        let fromTask = MaintenanceOdometer.estimate(
            calibration: nil, tasks: [task], entries: [], loads: loads, now: today, calendar: calendar
        )
        XCTAssertEqual(fromTask, 101_300)

        XCTAssertNil(MaintenanceOdometer.estimate(
            calibration: nil, tasks: [], entries: [], loads: loads, now: today, calendar: calendar
        ))
    }

    func testReminderProgressUsesANewerCalibration() {
        let task = oilTask(interval: 25_000)
        let calibration = OdometerCalibration(value: 120_000, at: millis(makeDate(2026, 12, 1, 12)))
        let loads = [load("new", miles: 800, delivered: makeDate(2026, 12, 5, 15))]
        let result = progress(task, loads: loads, calibration: calibration)
        XCTAssertEqual(result.estimatedOdometer, 120_800)
        XCTAssertEqual(result.milesDrivenSinceStart, 20_800)
        XCTAssertEqual(result.signedMilesRemaining, 4_200)
        XCTAssertEqual(MaintenanceStatus.state(result), .normal)

        // A calibration older than the service is ignored.
        let stale = OdometerCalibration(value: 90_000, at: millis(makeDate(2026, 8, 1, 12)))
        XCTAssertEqual(progress(task, loads: loads, calibration: stale).estimatedOdometer, 100_800)
    }

    func testCalibrationTextParsing() {
        XCTAssertEqual(
            MaintenanceOdometer.calibration(text: "123,456", nowMillis: 7),
            OdometerCalibration(value: 123_456, at: 7)
        )
        XCTAssertNil(MaintenanceOdometer.calibration(text: "", nowMillis: 7))
        XCTAssertNil(MaintenanceOdometer.calibration(text: "-1", nowMillis: 7))
    }

    // MARK: - 7. States

    func testMilesDueSoonAndOverdue() {
        let calibrated = { (value: Int64) in
            OdometerCalibration(value: value, at: self.millis(makeDate(2026, 12, 1, 12)))
        }
        let task = oilTask()
        XCTAssertEqual(MaintenanceStatus.state(progress(task, calibration: calibrated(113_999))), .normal)
        let soon = progress(task, calibration: calibrated(114_100))
        XCTAssertEqual(MaintenanceStatus.state(soon), .dueSoon)
        XCTAssertNil(MaintenanceStatus.overdueMiles(soon))
        let over = progress(task, calibration: calibrated(115_300))
        XCTAssertEqual(MaintenanceStatus.state(over), .overdue)
        XCTAssertEqual(MaintenanceStatus.overdueMiles(over), 300)
    }

    func testDateDueSoonAndOverdue() {
        XCTAssertEqual(MaintenanceStatus.state(progress(dateTask(due: "2027-01-15"))), .normal)
        let soon = progress(dateTask(due: "2026-12-21"))
        XCTAssertEqual(soon.daysRemaining, 10)
        XCTAssertEqual(MaintenanceStatus.state(soon), .dueSoon)
        let over = progress(dateTask(due: "2026-12-08"))
        XCTAssertTrue(over.isDue)
        XCTAssertEqual(MaintenanceStatus.state(over), .overdue)
        XCTAssertEqual(MaintenanceStatus.overdueDays(over), 3)
    }

    func testWhicheverComesFirst() {
        // Plenty of miles left, but the day interval has run out.
        let byDate = progress(oilTask(repeatDays: 90, due: "2026-12-01"))
        XCTAssertEqual(byDate.signedMilesRemaining, 15_000)
        XCTAssertTrue(byDate.isDue)
        XCTAssertEqual(MaintenanceStatus.state(byDate), .overdue)

        // Day far away, but the miles are reached.
        let calibration = OdometerCalibration(value: 116_000, at: millis(makeDate(2026, 12, 1, 12)))
        let byMiles = progress(oilTask(repeatDays: 365, due: "2027-09-01"), calibration: calibration)
        XCTAssertTrue(byMiles.isDue)
        XCTAssertEqual(MaintenanceStatus.overdueMiles(byMiles), 1_000)
        XCTAssertNil(MaintenanceStatus.overdueDays(byMiles))

        // The most urgent card picks the reminder that is closest to (or past) either limit.
        let fine = progress(dateTask(due: "2027-06-01"))
        XCTAssertEqual(MaintenanceStatus.mostUrgent([fine, byDate])?.task.id, byDate.task.id)
    }

    // MARK: - Filters, categories, summary

    private func visit(
        _ date: String,
        cents: [Int64],
        odometer: Int? = nil,
        category: MaintenanceCategory = .other,
        createdAt: Int64
    ) -> MaintenanceVisit {
        MaintenanceVisit(
            shopName: "Shop",
            serviceDate: date,
            createdAt: createdAt,
            lines: cents.enumerated().map { index, value in
                MaintenanceArchiveEntry(
                    id: "\(createdAt)-\(index)",
                    serviceDate: date,
                    description: "Line \(index)",
                    amount: MoneyCents(cents: value),
                    createdAt: createdAt,
                    odometer: odometer,
                    category: category.rawValue
                )
            }
        )
    }

    func testSpendThisYearSumsOnlyThatYear() {
        let visits = [
            visit("2026-01-15", cents: [10_000, 2_550], createdAt: 1),
            visit("2026-11-30", cents: [40_000], createdAt: 2),
            visit("2025-12-31", cents: [99_900], createdAt: 3),
        ]
        let spend = MaintenanceSummary.spend(in: 2026, visits: visits)
        XCTAssertEqual(spend.total.cents, 52_550)
        XCTAssertEqual(spend.visits, 2)
        XCTAssertEqual(MaintenanceSummary.spend(in: 2024, visits: visits).visits, 0)
    }

    func testMilesSincePreviousVisit() {
        let first = visit("2026-03-01", cents: [100], odometer: 100_000, createdAt: 1)
        let noOdometer = visit("2026-05-01", cents: [100], createdAt: 2)
        let second = visit("2026-09-01", cents: [100], odometer: 115_200, createdAt: 3)
        let all = [second, noOdometer, first]
        XCTAssertEqual(MaintenanceSummary.milesSincePrevious(second, in: all), 15_200)
        XCTAssertNil(MaintenanceSummary.milesSincePrevious(first, in: all))
        XCTAssertNil(MaintenanceSummary.milesSincePrevious(noOdometer, in: all))
    }

    func testCategoriesAndFilters() {
        XCTAssertEqual(MaintenanceCategory.infer(fromTitle: "Oil change"), .oil)
        XCTAssertEqual(MaintenanceCategory.infer(fromTitle: "Замена масла"), .oil)
        XCTAssertEqual(MaintenanceCategory.infer(fromTitle: "Steer tires"), .tires)
        XCTAssertEqual(MaintenanceCategory.infer(fromTitle: "Annual DOT inspection"), .inspection)
        XCTAssertEqual(MaintenanceCategory.infer(fromTitle: "Brake job"), .repair)
        XCTAssertEqual(MaintenanceCategory.infer(fromTitle: "Wash"), .other)
        XCTAssertEqual(MaintenanceCategory(raw: nil), .other)
        XCTAssertEqual(MaintenanceCategory(raw: " TIRES "), .tires)
        XCTAssertEqual(MaintenanceCategory(raw: "something-new"), .other)

        let tires = visit("2026-04-01", cents: [100], category: .tires, createdAt: 1)
        XCTAssertTrue(MaintenanceHistoryFilter.all.matches(tires))
        XCTAssertTrue(MaintenanceHistoryFilter.tires.matches(tires))
        XCTAssertFalse(MaintenanceHistoryFilter.oil.matches(tires))
        XCTAssertEqual(
            MaintenanceHistoryFilter.allCases.map(\.rawValue),
            ["all", "oil", "tires", "inspection", "repair"]
        )
    }

    func testPresetsMatchTheEmptyStateChips() {
        XCTAssertEqual(MaintenancePreset.all.map(\.id), ["oil", "dot", "tires"])
        XCTAssertEqual(MaintenancePreset.all[0].intervalMiles, 15_000)
        XCTAssertEqual(MaintenancePreset.all[1].repeatDays, 365)
    }

    func testSnoozeMovesADateTargetSevenDaysPastTheLaterOfDueAndToday() {
        let nowMillis = millis(today)
        let overdue = MaintenanceSnooze.apply(
            to: dateTask(due: "2026-12-01"),
            currentOdometer: nil,
            today: today,
            nowMillis: nowMillis,
            calendar: calendar
        )
        XCTAssertEqual(overdue.dueDate, "2026-12-18", "past due: today + 7")
        var future = dateTask(due: "2026-12-20")
        future.notifiedAt = 5
        let ahead = MaintenanceSnooze.apply(
            to: future, currentOdometer: nil, today: today, nowMillis: nowMillis, calendar: calendar
        )
        XCTAssertEqual(ahead.dueDate, "2026-12-27", "not yet due: due + 7")
        XCTAssertNil(ahead.notifiedAt)
        XCTAssertEqual(ahead.snoozeMiles, 0)
    }

    func testSnoozeMovesAMileageTargetFiveHundredPastTheLaterOfTargetAndEstimate() {
        let nowMillis = millis(today)
        // Target 115,000. Estimate 116,200 is past it: new target 116,700 -> snoozeMiles 1,700.
        let first = MaintenanceSnooze.apply(
            to: oilTask(), currentOdometer: 116_200, today: today, nowMillis: nowMillis, calendar: calendar
        )
        XCTAssertEqual(first.snoozeMiles, 1_700)
        XCTAssertEqual(first.odometerAtStart, 100_000, "base odometer is not changed")
        XCTAssertEqual(first.intervalMiles, 15_000)
        // Estimate below the target: target + 500.
        let early = MaintenanceSnooze.apply(
            to: oilTask(), currentOdometer: 112_000, today: today, nowMillis: nowMillis, calendar: calendar
        )
        XCTAssertEqual(early.snoozeMiles, 500)
        // Snoozing again stacks on the current (already snoozed) target.
        let again = MaintenanceSnooze.apply(
            to: first, currentOdometer: 116_300, today: today, nowMillis: nowMillis, calendar: calendar
        )
        XCTAssertEqual(again.snoozeMiles, 2_200)
        // The card's target includes the snoozed miles.
        let calibration = OdometerCalibration(value: 116_200, at: millis(makeDate(2026, 12, 1, 12)))
        let shown = progress(first, calibration: calibration)
        XCTAssertEqual(shown.targetOdometer, 116_700)
        XCTAssertEqual(shown.signedMilesRemaining, 500)
        XCTAssertEqual(MaintenanceStatus.state(shown), .dueSoon)
    }

    func testSnoozeOnAReminderWithBothTargetsMovesBoth() {
        let both = MaintenanceSnooze.apply(
            to: oilTask(repeatDays: 90, due: "2026-12-05"),
            currentOdometer: 110_000,
            today: today,
            nowMillis: 1,
            calendar: calendar
        )
        XCTAssertEqual(both.dueDate, "2026-12-18")
        XCTAssertEqual(both.snoozeMiles, 500)
    }

    func testDoneResetsSnoozeMilesAndEditingTheIntervalDropsThem() throws {
        var snoozed = oilTask(repeatDays: 90)
        snoozed.snoozeMiles = 1_700
        let draft = MaintenanceDoneDraft(task: snoozed, today: "2026-12-10", estimate: 115_000)
        let outcome = try XCTUnwrap(draft.apply(to: snoozed, nowMillis: 9, calendar: calendar))
        XCTAssertEqual(outcome.task.snoozeMiles, 0)

        var edit = MaintenanceTaskDraft(task: snoozed)
        edit.title = "Oil + filter"
        XCTAssertEqual(try edit.validated(nowMillis: 1, editing: snoozed, calendar: calendar).get().snoozeMiles, 1_700)
        edit.intervalMiles = "20000"
        XCTAssertEqual(try edit.validated(nowMillis: 1, editing: snoozed, calendar: calendar).get().snoozeMiles, 0)
    }

    // MARK: - One odometer per truck

    func testReminderUsesTheTruckEstimateWhenItsNewestPointIsNotOlderThanItsService() {
        let task = oilTask(interval: 25_000)
        let visitEntry = MaintenanceArchiveEntry(
            serviceDate: "2026-11-20",
            description: "Tires",
            amount: MoneyCents(cents: 100),
            createdAt: millis(makeDate(2026, 11, 20, 12)),
            odometer: 118_000
        )
        let result = progress(task, entries: [visitEntry])
        XCTAssertEqual(result.estimatedOdometer, 118_000, "a newer visit odometer is the truck's reading")
        XCTAssertEqual(result.signedMilesRemaining, 7_000)

        // A visit older than this reminder's own service does not override it.
        let older = MaintenanceArchiveEntry(
            serviceDate: "2026-06-01",
            description: "Old",
            amount: MoneyCents(cents: 100),
            createdAt: millis(makeDate(2026, 6, 1, 12)),
            odometer: 90_000
        )
        XCTAssertEqual(progress(task, entries: [older]).estimatedOdometer, 100_000)
    }

    func testOdometerTieGoesToCalibrationThenVisitsThenReminders() {
        let moment = millis(makeDate(2026, 12, 1, 12))
        let task = MaintenanceTask(
            id: "t", title: "Oil", startDate: "2026-12-01", reminderType: .miles, intervalMiles: 1_000,
            odometerAtStart: 300, createdAt: moment
        )
        let visitEntry = MaintenanceArchiveEntry(
            serviceDate: "2026-12-01", description: "x", amount: .zero, createdAt: moment, odometer: 200
        )
        let both = MaintenanceOdometer.truckEstimate(
            calibration: OdometerCalibration(value: 100, at: moment),
            tasks: [task], entries: [visitEntry], loads: [], now: today, calendar: calendar
        )
        XCTAssertEqual(both?.value, 100)
        let noCalibration = MaintenanceOdometer.truckEstimate(
            calibration: nil, tasks: [task], entries: [visitEntry], loads: [], now: today, calendar: calendar
        )
        XCTAssertEqual(noCalibration?.value, 200)
    }

    func testMostUrgentIsOverdueThenDueSoonThenFurthestAlong() {
        let overdue = progress(dateTask(due: "2026-12-01"))
        let soon = progress(dateTask(due: "2026-12-20"))
        let fine = progress(dateTask(due: "2027-09-01"))
        XCTAssertEqual(MaintenanceStatus.mostUrgent([fine, soon, overdue])?.task.dueDate, "2026-12-01")
        XCTAssertEqual(MaintenanceStatus.mostUrgent([fine, soon])?.task.dueDate, "2026-12-20")
    }

    // MARK: - Category keywords (same lists as Android)

    func testCategoryKeywordsMatchAndroid() {
        let cases: [(String, MaintenanceCategory)] = [
            ("Oil change", .oil), ("PM service", .oil), ("Fuel filter", .oil), ("Замена масла", .oil),
            ("Cambio de aceite", .oil), ("Vidange", .oil), ("ТО-1", .oil),
            ("Steer tires", .tires), ("Шины", .tires), ("Llantas", .tires), ("Pneus avant", .tires),
            ("Annual DOT inspection", .inspection), ("Техосмотр", .inspection), ("Inspección", .inspection),
            ("Contrôle technique", .inspection),
            ("Brake job", .repair), ("Ремонт", .repair), ("Frenos", .repair), ("Réparation", .repair),
            ("Wash", .other), ("", .other),
        ]
        for (title, expected) in cases {
            XCTAssertEqual(MaintenanceCategory.infer(fromTitle: title), expected, title)
        }
    }

    // MARK: - 8. Intervals in the editor and the one-time migration

    func testEditorAcceptsMilesDaysOrBoth() throws {
        let now: Int64 = 5
        var draft = MaintenanceTaskDraft(title: "Oil", startDate: "2026-12-01", dueDate: "")
        XCTAssertEqual(draft.validated(nowMillis: now, calendar: calendar), .failure(.invalidInterval))

        draft.intervalMiles = "15000"
        XCTAssertEqual(draft.validated(nowMillis: now, calendar: calendar), .failure(.invalidOdometer))

        draft.odometerAtStart = "100000"
        let milesOnly = try draft.validated(nowMillis: now, calendar: calendar).get()
        XCTAssertEqual(milesOnly.reminderType, .miles)
        XCTAssertNil(milesOnly.dueDate)
        XCTAssertNil(milesOnly.repeatIntervalDays)

        draft.repeatDays = "90"
        let both = try draft.validated(nowMillis: now, calendar: calendar).get()
        XCTAssertEqual(both.repeatIntervalDays, 90)
        XCTAssertEqual(both.dueDate, "2027-03-01")

        let daysOnly = try MaintenanceTaskDraft(title: "DOT", startDate: "2026-12-01", dueDate: "", repeatDays: "365")
            .validated(nowMillis: now, calendar: calendar).get()
        XCTAssertEqual(daysOnly.reminderType, .date)
        XCTAssertEqual(daysOnly.dueDate, "2027-12-01")

        draft.repeatDays = "1.5"
        XCTAssertEqual(draft.validated(nowMillis: now, calendar: calendar), .failure(.invalidRepeatDays))
    }

    func testEditingKeepsIdentity() throws {
        var saved = oilTask(repeatDays: 90, due: "2026-12-01")
        saved.notifiedAt = 99
        var draft = MaintenanceTaskDraft(task: saved)
        XCTAssertEqual(draft.repeatDays, "90")
        XCTAssertEqual(draft.intervalMiles, "15000")
        draft.title = "Oil + filters"
        let edited = try draft.validated(nowMillis: 777, editing: saved, calendar: calendar).get()
        XCTAssertEqual(edited.id, saved.id)
        XCTAssertEqual(edited.createdAt, saved.createdAt)
        XCTAssertEqual(edited.updatedAt, 777)
        XCTAssertEqual(edited.title, "Oil + filters")
        XCTAssertNil(edited.notifiedAt)
    }

    func testIntervalMigrationDerivesDaysOnceFromStartToDue() {
        let old = MaintenanceTask(
            title: "DOT",
            startDate: "2026-01-01",
            reminderType: .date,
            dueDate: "2026-07-01"
        )
        XCTAssertEqual(MaintenanceIntervalMigration.derivedRepeatDays(old, calendar: calendar), 181)

        var migrated = old
        migrated.repeatIntervalDays = 30
        XCTAssertNil(MaintenanceIntervalMigration.derivedRepeatDays(migrated, calendar: calendar))
        XCTAssertNil(MaintenanceIntervalMigration.derivedRepeatDays(oilTask(due: "2027-01-01"), calendar: calendar))
    }

    // MARK: - Backup round-trip

    func testNewFieldsSurviveTheBackupRoundTrip() throws {
        let backup = BackupData(
            maintenanceTasks: [
                BackupMaintenanceTask(
                    id: 1,
                    title: "Oil change",
                    startDate: "2026-12-10",
                    reminderType: "MILES",
                    intervalMiles: 15_000,
                    odometerAtStart: 114_800,
                    dueDate: "2027-03-10",
                    createdAt: 10,
                    updatedAt: 10,
                    repeatIntervalDays: 90
                ),
            ],
            maintenanceArchive: [
                BackupMaintenanceArchive(
                    id: 2,
                    serviceName: "Speedco",
                    serviceDate: "2026-12-10",
                    description: "Oil change",
                    amount: 350.25,
                    createdAt: 10,
                    odometer: 114_800,
                    category: "oil"
                ),
            ],
            odometerCalibration: BackupOdometerCalibration(value: 120_000, at: 1_765_000_000_000)
        )
        let json = BackupDataCodec.encode(backup)
        XCTAssertTrue(json.contains("\"repeatIntervalDays\""))
        XCTAssertTrue(json.contains("\"odometerCalibration\""))
        XCTAssertTrue(json.contains("\"category\""))

        let decoded = try BackupDataCodec.decode(json)
        XCTAssertEqual(decoded.maintenanceTasks.first?.repeatIntervalDays, 90)
        XCTAssertEqual(decoded.maintenanceTasks.first?.intervalMiles, 15_000)
        XCTAssertEqual(decoded.maintenanceArchive.first?.odometer, 114_800)
        XCTAssertEqual(decoded.maintenanceArchive.first?.category, "oil")
        XCTAssertEqual(decoded.odometerCalibration, BackupOdometerCalibration(value: 120_000, at: 1_765_000_000_000))
    }

    func testOldBackupWithoutTheNewFieldsStillReads() throws {
        let task = #"{"id":1,"title":"DOT","startDate":"2026-01-01","reminderType":"DATE","#
            + #""dueDate":"2026-07-01","isCompleted":false,"createdAt":1,"updatedAt":1}"#
        let archive = #"{"id":8,"serviceName":"Shop","serviceDate":"2025-12-01","description":"Tires","#
            + #""amount":89.0,"createdAt":3}"#
        let json = #"{"schemaVersion":2,"version":2,"exportedAt":1,"loads":[],"paychecks":[],"diesel":[],"#
            + #""maintenanceTasks":["# + task + #"],"maintenanceArchive":["# + archive + "]}"
        let decoded = try BackupDataCodec.decode(json)
        XCTAssertNil(decoded.maintenanceTasks[0].repeatIntervalDays)
        XCTAssertNil(decoded.maintenanceArchive[0].odometer)
        XCTAssertNil(decoded.maintenanceArchive[0].category)
        XCTAssertNil(decoded.odometerCalibration)
        XCTAssertEqual(MaintenanceCategory(raw: decoded.maintenanceArchive[0].category), .other)
    }

    func testAndroidStyleFieldsDecode() throws {
        let task = #"{"id":1,"title":"Oil","startDate":"2026-12-01","reminderType":"MILES","intervalMiles":15000.0,"#
            + #""odometerAtStart":100000.0,"repeatIntervalDays":90,"isCompleted":false,"createdAt":1,"updatedAt":1}"#
        let archive = #"{"id":8,"serviceDate":"2026-12-01","description":"Oil","amount":10.0,"createdAt":3,"#
            + #""odometer":100000,"category":"oil"}"#
        let json = #"{"schemaVersion":2,"version":2,"exportedAt":1,"loads":[],"paychecks":[],"diesel":[],"#
            + #""maintenanceTasks":["# + task + #"],"maintenanceArchive":["# + archive + #"],"#
            + #""odometerCalibration":{"value":101000,"at":1765000000000}}"#
        let decoded = try BackupDataCodec.decode(json)
        XCTAssertEqual(decoded.maintenanceTasks[0].repeatIntervalDays, 90)
        XCTAssertEqual(decoded.maintenanceArchive[0].odometer, 100_000)
        XCTAssertEqual(decoded.maintenanceArchive[0].category, "oil")
        XCTAssertEqual(decoded.odometerCalibration?.value, 101_000)
    }

    // MARK: - Android-format backup (MyFinance PR #663)

    func testAndroidBackupWithIntervalDaysAndSnoozeMilesReads() throws {
        let task = #"{"id":7,"title":"Oil","startDate":"2026-12-01","reminderType":"MILES","intervalMiles":15000.0,"#
            + #""odometerAtStart":100000.0,"dueDate":"2027-03-01","repeatIntervalDays":60,"intervalDays":90,"#
            + #""snoozeMiles":1700,"isCompleted":false,"createdAt":1,"updatedAt":2}"#
        let archive = #"{"id":8,"serviceName":"Speedco","serviceDate":"2026-12-01","description":"Oil","amount":10.0,"#
            + #""createdAt":3,"odometer":100000,"category":"oil"}"#
        let json = #"{"schemaVersion":2,"version":2,"exportedAt":1,"loads":[],"paychecks":[],"diesel":[],"#
            + #""maintenanceTasks":["# + task + #"],"maintenanceArchive":["# + archive + #"],"#
            + #""odometerCalibration":{"value":101000,"at":1765000000000}}"#
        let decoded = try BackupDataCodec.decode(json)
        XCTAssertEqual(decoded.maintenanceTasks[0].repeatIntervalDays, 90, "intervalDays is read first")
        XCTAssertEqual(decoded.maintenanceTasks[0].snoozeMiles, 1_700)
        XCTAssertEqual(decoded.maintenanceArchive[0].odometer, 100_000)
        XCTAssertEqual(decoded.maintenanceArchive[0].category, "oil")
        XCTAssertEqual(decoded.odometerCalibration, BackupOdometerCalibration(value: 101_000, at: 1_765_000_000_000))
    }

    func testRepeatIntervalDaysIsTheFallbackAndSnoozeMilesDefaultsToZero() throws {
        let task = #"{"id":7,"title":"DOT","startDate":"2026-12-01","reminderType":"DATE","dueDate":"2027-12-01","#
            + #""repeatIntervalDays":365,"isCompleted":false,"createdAt":1,"updatedAt":2}"#
        let json = #"{"schemaVersion":2,"version":2,"exportedAt":1,"loads":[],"paychecks":[],"diesel":[],"#
            + #""maintenanceTasks":["# + task + #"],"maintenanceArchive":[],"odometerCalibration":null}"#
        let decoded = try BackupDataCodec.decode(json)
        XCTAssertEqual(decoded.maintenanceTasks[0].repeatIntervalDays, 365)
        XCTAssertNil(decoded.maintenanceTasks[0].snoozeMiles)
        XCTAssertNil(decoded.odometerCalibration, "null keeps the local reading on restore")
    }

    func testReminderWritesBothDayNamesAndSnoozeMilesOnlyWhenPositive() throws {
        func encoded(_ snooze: Int64?) -> String {
            BackupDataCodec.encode(BackupData(maintenanceTasks: [
                BackupMaintenanceTask(
                    id: 1, title: "Oil", startDate: "2026-12-01", reminderType: "MILES", intervalMiles: 15_000,
                    odometerAtStart: 100_000, repeatIntervalDays: 90, snoozeMiles: snooze
                ),
            ]))
        }
        let withSnooze = encoded(1_700)
        XCTAssertTrue(withSnooze.contains("\"intervalDays\":90"))
        XCTAssertTrue(withSnooze.contains("\"repeatIntervalDays\":90"))
        XCTAssertTrue(withSnooze.contains("\"snoozeMiles\":1700"))
        XCTAssertFalse(encoded(0).contains("snoozeMiles"))
        XCTAssertFalse(encoded(nil).contains("snoozeMiles"))
        XCTAssertEqual(try BackupDataCodec.decode(withSnooze).maintenanceTasks[0].snoozeMiles, 1_700)
    }

    func testCalibrationNeedsAPositiveValueAndTime() throws {
        func decode(_ calibration: String) throws -> BackupOdometerCalibration? {
            try BackupDataCodec.decode(
                #"{"schemaVersion":2,"version":2,"exportedAt":1,"loads":[],"paychecks":[],"diesel":[],"#
                    + #""maintenanceTasks":[],"maintenanceArchive":[],"odometerCalibration":"# + calibration + "}"
            ).odometerCalibration
        }
        XCTAssertNotNil(try decode(#"{"value":120000,"at":5}"#))
        XCTAssertNil(try decode(#"{"value":120000,"at":0}"#))
        XCTAssertNil(try decode(#"{"value":0,"at":5}"#))
        XCTAssertNil(try decode(#"{"value":120000}"#))
    }

    // MARK: - ТО whole-word rule (Android fix 979d39c9)

    func testRussianTOCountsAsOilOnlyAsAWholeWord() {
        for title in ["ТО", "ТО-1", "ТО-2", "то-2 плановое", "(то)", "то 1", "ТО2"] {
            XCTAssertEqual(MaintenanceCategory.infer(fromTitle: title), .oil, title)
        }
        XCTAssertEqual(MaintenanceCategory.infer(fromTitle: "авто-шины"), .tires)
        XCTAssertEqual(MaintenanceCategory.infer(fromTitle: "автоэлектрика"), .other)
        XCTAssertEqual(MaintenanceCategory.infer(fromTitle: "Тормоза"), .repair)
        XCTAssertEqual(MaintenanceCategory.infer(fromTitle: "Тормозные колодки"), .repair)
        XCTAssertEqual(MaintenanceCategory.infer(fromTitle: "Авто-ТО"), .oil)
    }

    // MARK: - Done rows: "title — cost" only when a cost was typed (same as Android)

    func testDoneSkipsTheZeroCostRowOnlyWhenItemsExistAndNoCostIsTyped() throws {
        let task = oilTask()
        var draft = MaintenanceDoneDraft(task: task, today: "2026-12-10", estimate: 115_000)
        draft.lines = [MaintenanceArchiveLineDraft(description: "Air filter", amount: "40")]
        var outcome = try XCTUnwrap(draft.apply(to: task, nowMillis: 1, calendar: calendar))
        XCTAssertEqual(outcome.entries.map(\.description), ["Air filter"])

        draft.cost = "350"
        outcome = try XCTUnwrap(draft.apply(to: task, nowMillis: 1, calendar: calendar))
        XCTAssertEqual(outcome.entries.map(\.description), ["Oil change", "Air filter"])
        XCTAssertEqual(outcome.entries.map(\.amount.cents), [35_000, 4_000])

        draft.cost = ""
        draft.lines = []
        outcome = try XCTUnwrap(draft.apply(to: task, nowMillis: 1, calendar: calendar))
        XCTAssertEqual(outcome.entries.map(\.description), ["Oil change"], "no items: the title row is always kept")
    }
}
