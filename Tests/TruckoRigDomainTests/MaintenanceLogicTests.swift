import XCTest
@testable import TruckoRigDomain

final class MaintenanceLogicTests: XCTestCase {

    private let week = TruckingWeek(weekStart: .sunday, timeZone: testTimeZone)
    private var today: Date { makeDate(2026, 7, 28, 12, 0) }

    func testMilesNotDueUntilIntervalReached() {
        let task = milesTask(interval: 5_000, odometer: 100_000, start: "2026-01-01")
        let mid = MaintenanceMileage.progress(task: task, milesDrivenSinceStart: 2_000, today: today, week: week)
        XCTAssertFalse(mid.isDue)
        XCTAssertEqual(mid.milesRemaining ?? -1, 3_000, accuracy: 0.01)
        XCTAssertEqual(mid.estimatedOdometer ?? -1, 102_000, accuracy: 0.01)

        let due = MaintenanceMileage.progress(task: task, milesDrivenSinceStart: 5_000, today: today, week: week)
        XCTAssertTrue(due.isDue)
        XCTAssertEqual(due.milesRemaining ?? -1, 0, accuracy: 0.01)
        XCTAssertTrue(MaintenanceMileage.shouldNotify(due))
    }

    func testDateDueOnOrAfterDueDate() {
        let task = MaintenanceTask(
            title: "Inspection",
            startDate: "2026-01-01",
            reminderType: .date,
            dueDate: "2026-07-01"
        )
        let before = MaintenanceMileage.progress(
            task: task,
            milesDrivenSinceStart: 0,
            today: makeDate(2026, 6, 30, 12, 0),
            week: week
        )
        XCTAssertFalse(before.isDue)
        XCTAssertEqual(before.daysRemaining, 1)

        let onDay = MaintenanceMileage.progress(
            task: task,
            milesDrivenSinceStart: 0,
            today: makeDate(2026, 7, 1, 12, 0),
            week: week
        )
        XCTAssertTrue(onDay.isDue)
        XCTAssertEqual(onDay.daysRemaining, 0)
    }

    func testShouldNotifySkipsCompletedOrAlreadyNotified() {
        var task = milesTask(interval: 100, odometer: 0, start: "2026-01-01")
        task.isCompleted = true
        let progress = MaintenanceMileage.progress(task: task, milesDrivenSinceStart: 200, today: today, week: week)
        XCTAssertTrue(progress.isDue)
        XCTAssertFalse(MaintenanceMileage.shouldNotify(progress))

        task.isCompleted = false
        task.notifiedAt = 10
        let notified = MaintenanceMileage.progress(task: task, milesDrivenSinceStart: 200, today: today, week: week)
        XCTAssertFalse(MaintenanceMileage.shouldNotify(notified))
    }

    // MARK: - Miles count only loads completed after the service moment

    private func millis(_ date: Date) -> Int64 { MaintenanceMileage.millis(date) }

    private func oilChange(startDate: String, createdAt: Date) -> MaintenanceTask {
        MaintenanceTask(
            title: "Oil change",
            startDate: startDate,
            reminderType: .miles,
            intervalMiles: 15_000,
            odometerAtStart: 930_293,
            createdAt: millis(createdAt)
        )
    }

    private func delLoad(
        _ tripId: String,
        _ miles: Double,
        _ date: String,
        _ lastDel: Date
    ) -> MaintenanceMileage.LoadInput {
        MaintenanceMileage.LoadInput(tripId: tripId, id: tripId, miles: miles, date: date, lastDeliveryAt: lastDel)
    }

    private func progress(
        _ task: MaintenanceTask,
        _ loads: [MaintenanceMileage.LoadInput],
        now: Date
    ) -> MaintenanceProgress {
        MaintenanceMileage.progress(task: task, loads: loads, today: now, week: week)
    }

    /// Dec 10, 2026: oil change at 2:30 PM, a 618-mile load finished that morning, a 388-mile load tomorrow.
    func testOilChangeTodayShowsZeroNotTheLoadFinishedBeforeIt() {
        let task = oilChange(startDate: "2026-12-10", createdAt: makeDate(2026, 12, 10, 14, 30))
        let loads = [
            delLoad("T-FINISHED-AM", 618, "2026-12-08", makeDate(2026, 12, 10, 9, 15)),
            delLoad("T-TOMORROW", 388, "2026-12-11", makeDate(2026, 12, 11, 18, 0)),
        ]
        let p = progress(task, loads, now: makeDate(2026, 12, 10, 21, 0))
        XCTAssertEqual(p.milesDrivenSinceStart, 0)
        XCTAssertEqual(p.loadsCounted, 0)
        XCTAssertEqual(p.estimatedOdometer, 930_293)
        XCTAssertEqual(p.targetOdometer, 945_293)
        XCTAssertEqual(p.milesRemaining, 15_000)
        XCTAssertFalse(p.isDue)
    }

    func testTomorrowsLoadCountsOnceItIsFinished() {
        let task = oilChange(startDate: "2026-12-10", createdAt: makeDate(2026, 12, 10, 14, 30))
        let loads = [
            delLoad("T-FINISHED-AM", 618, "2026-12-08", makeDate(2026, 12, 10, 9, 15)),
            delLoad("T-TOMORROW", 388, "2026-12-11", makeDate(2026, 12, 11, 18, 0)),
        ]
        XCTAssertEqual(progress(task, loads, now: makeDate(2026, 12, 11, 17, 59)).milesDrivenSinceStart, 0)
        let after = progress(task, loads, now: makeDate(2026, 12, 11, 18, 1))
        XCTAssertEqual(after.milesDrivenSinceStart, 388)
        XCTAssertEqual(after.loadsCounted, 1)
        XCTAssertEqual(after.estimatedOdometer, 930_681)
        XCTAssertEqual(after.milesRemaining, 14_612)
    }

    func testSameDayLoadFinishedAfterServiceCountsAndBeforeServiceDoesNot() {
        let task = oilChange(startDate: "2026-12-10", createdAt: makeDate(2026, 12, 10, 14, 30))
        let loads = [
            delLoad("T-BEFORE", 100, "2026-12-10", makeDate(2026, 12, 10, 14, 29)),
            delLoad("T-AFTER", 200, "2026-12-10", makeDate(2026, 12, 10, 14, 31)),
        ]
        let p = progress(task, loads, now: makeDate(2026, 12, 10, 20, 0))
        XCTAssertEqual(p.milesDrivenSinceStart, 200)
        XCTAssertEqual(p.loadsCounted, 1)
    }

    func testLoadStillInProgressCountsOnlyAfterItsDeliveryPasses() {
        let task = oilChange(startDate: "2026-12-10", createdAt: makeDate(2026, 12, 10, 8, 0))
        let loads = [delLoad("T-ROAD", 713, "2026-12-09", makeDate(2026, 12, 10, 23, 0))]
        XCTAssertEqual(progress(task, loads, now: makeDate(2026, 12, 10, 21, 0)).milesDrivenSinceStart, 0)
        XCTAssertEqual(progress(task, loads, now: makeDate(2026, 12, 10, 23, 30)).milesDrivenSinceStart, 713)
    }

    func testLoadFinishedBeforeTheServiceDayNeverCounts() {
        let task = oilChange(startDate: "2026-12-10", createdAt: makeDate(2026, 12, 10, 14, 30))
        let loads = [
            delLoad("T-OLD", 900, "2026-12-07", makeDate(2026, 12, 9, 22, 0)),
            load("T-OLD2", 800, "2026-12-07", "2026-12-09"),
        ]
        XCTAssertEqual(progress(task, loads, now: makeDate(2026, 12, 12, 9, 0)).loadsCounted, 0)
    }

    func testTypedFinishDayCountsFromTheDayAfterAndNeverInTheFuture() {
        let task = oilChange(startDate: "2026-12-10", createdAt: makeDate(2026, 12, 10, 14, 30))
        let loads = [
            load("T-DAY11", 300, "2026-12-10", "2026-12-11"),
            load("T-DAY14", 500, "2026-12-12", "2026-12-14"),
        ]
        let p = progress(task, loads, now: makeDate(2026, 12, 12, 9, 0))
        XCTAssertEqual(p.milesDrivenSinceStart, 300)
        XCTAssertEqual(p.loadsCounted, 1)
    }

    func testTypedFinishDayOnTheServiceDayUsesDeliveryTimeToOrderIt() {
        let task = oilChange(startDate: "2026-12-10", createdAt: makeDate(2026, 12, 10, 14, 30))
        func typed(_ id: String, _ miles: Double, _ del: Date?) -> MaintenanceMileage.LoadInput {
            MaintenanceMileage.LoadInput(
                tripId: id, id: id, miles: miles, date: "2026-12-09",
                actualFinishDate: "2026-12-10", lastDeliveryAt: del
            )
        }
        let loads = [
            typed("T-EARLY", 100, makeDate(2026, 12, 10, 9, 0)),
            typed("T-LATE", 200, makeDate(2026, 12, 10, 17, 0)),
            typed("T-NOTIME", 400, nil),
        ]
        let p = progress(task, loads, now: makeDate(2026, 12, 10, 20, 0))
        XCTAssertEqual(p.milesDrivenSinceStart, 200)
        XCTAssertEqual(p.loadsCounted, 1)
    }

    func testDateOnlyLoadCountsFromTheDayAfterTheService() {
        let task = oilChange(startDate: "2026-12-10", createdAt: makeDate(2026, 12, 10, 14, 30))
        let loads = [
            MaintenanceMileage.LoadInput(tripId: "T-D10", id: "T-D10", miles: 100, date: "2026-12-10"),
            MaintenanceMileage.LoadInput(tripId: "T-D11", id: "T-D11", miles: 250, date: "2026-12-11"),
            MaintenanceMileage.LoadInput(tripId: "T-D13", id: "T-D13", miles: 999, date: "2026-12-13"),
        ]
        XCTAssertEqual(progress(task, loads, now: makeDate(2026, 12, 12, 9, 0)).milesDrivenSinceStart, 250)
    }

    func testServiceMomentIsTheExactTimeWhenAddedOnTheServiceDay() {
        let created = makeDate(2026, 12, 10, 14, 30)
        let m = MaintenanceMileage.serviceMoment(
            startDate: "2026-12-10", createdAtMillis: millis(created), calendar: week.calendar
        )
        XCTAssertEqual(m.atMillis, millis(created))
        XCTAssertEqual(m.dayIso, "2026-12-10")
        XCTAssertEqual(m.dayEndMillis, millis(makeDate(2026, 12, 11, 0, 0)))
    }

    func testBackDatedOrDateOnlyRecordFallsBackToTheEndOfThatDay() {
        let created = makeDate(2026, 12, 10, 14, 30)
        let m = MaintenanceMileage.serviceMoment(
            startDate: "2026-12-08", createdAtMillis: millis(created), calendar: week.calendar
        )
        XCTAssertEqual(m.atMillis, millis(makeDate(2026, 12, 9, 0, 0)) - 1)
        let task = oilChange(startDate: "2026-12-08", createdAt: created)
        let loads = [
            delLoad("T-LATE-D8", 111, "2026-12-08", makeDate(2026, 12, 8, 22, 0)),
            delLoad("T-D9", 222, "2026-12-09", makeDate(2026, 12, 9, 10, 0)),
        ]
        XCTAssertEqual(progress(task, loads, now: created).milesDrivenSinceStart, 222)
        let unparseable = MaintenanceMileage.serviceMoment(
            startDate: "", createdAtMillis: millis(created), calendar: week.calendar
        )
        XCTAssertEqual(unparseable.atMillis, millis(created))
    }

    func testMilesStayWholeNumbersCapOutliersAndDuplicateTripIdsCountOnce() {
        XCTAssertEqual(MaintenanceMileage.milesAsLong(1_778.4), 1_778)
        XCTAssertEqual(MaintenanceMileage.milesAsLong(20_000), 15_000)
        let service = MaintenanceMileage.serviceMoment(
            startDate: "2026-07-24", createdAtMillis: millis(makeDate(2026, 7, 24, 8, 0)), calendar: week.calendar
        )
        let snap = MaintenanceMileage.calculate(
            baseOdometer: 10,
            targetInterval: 100,
            service: service,
            loads: [
                delLoad("A", 1_500, "2026-07-25", makeDate(2026, 7, 25, 10, 0)),
                delLoad("A", 1_778, "2026-07-26", makeDate(2026, 7, 26, 10, 0)),
                delLoad("HUGE", 99_999, "2026-07-27", makeDate(2026, 7, 27, 10, 0)),
            ],
            now: today,
            calendar: week.calendar
        )
        XCTAssertEqual(snap.milesSinceService, 1_500 + 15_000)
        XCTAssertEqual(snap.loadCount, 2)
        XCTAssertTrue(snap.isUrgent)
    }

    func testVisitsGroupByDatePhotoAndCreatedAt() {
        let created: Int64 = 1_700_000_000_000
        let entries = [
            line("1", "VALVE ADJUSTMENT", 500, created),
            line("2", "OIL FILTER", 43.12, created),
        ]
        let visits = MaintenanceVisits.group(entries)
        XCTAssertEqual(visits.count, 1)
        XCTAssertEqual(visits[0].total, 543.12, accuracy: 0.01)
        XCTAssertEqual(visits[0].ids, ["1", "2"])
        XCTAssertEqual(visits[0].shopName, "Shop")

        let separate = MaintenanceVisits.group([
            line("1", "Oil", 80, 10),
            line("2", "Tires", 400, 20, date: "2026-08-24"),
        ])
        XCTAssertEqual(separate.count, 2)
        XCTAssertEqual(separate[0].lines[0].description, "Oil")
        XCTAssertEqual(separate[1].lines[0].description, "Tires")
    }

    func testArchiveDraftValidationAndTaskDraft() {
        var draft = MaintenanceArchiveDraft(serviceDate: "2026-08-25", lines: [
            MaintenanceArchiveLineDraft(description: "", amount: ""),
        ])
        XCTAssertEqual(draft.validationError(), .emptyLines)
        draft.lines = [MaintenanceArchiveLineDraft(description: "Oil", amount: "-1")]
        XCTAssertEqual(draft.validationError(), .invalidAmount)
        draft.lines = [MaintenanceArchiveLineDraft(description: "Oil", amount: "43.12")]
        let entries = draft.toEntries(createdAt: 5)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].amount.cents, 4_312)

        let bad = MaintenanceTaskDraft(
            startDate: "2026-07-24",
            intervalMiles: "0",
            odometerAtStart: "10",
            dueDate: "2026-08-24"
        )
        XCTAssertEqual(bad.validated(nowMillis: 1), .failure(.emptyTitle))
        var miles = bad
        miles.title = "Oil"
        XCTAssertEqual(miles.validated(nowMillis: 1), .failure(.invalidInterval))
    }

    func testLegacyStubBecomesAMilesTaskAndAnArchiveLine() {
        let imported = MaintenanceLegacyImport.convert(
            MaintenanceLegacyImport.Stub(
                id: "task-1",
                title: "Oil",
                dueOdometer: 5_000,
                cost: 80,
                notes: "filters",
                updatedAtMillis: 50
            ),
            fallbackStartDate: "2026-07-01"
        )
        XCTAssertEqual(imported.task.reminderType, .miles)
        XCTAssertEqual(imported.task.intervalMiles ?? 0, 5_000, accuracy: 0.01)
        XCTAssertEqual(imported.task.odometerAtStart ?? -1, 0, accuracy: 0.01)
        XCTAssertEqual(imported.archive?.description, "filters")
        XCTAssertEqual(imported.archive?.amount.dollars ?? 0, 80, accuracy: 0.01)
    }

    private func milesTask(interval: Double, odometer: Double, start: String) -> MaintenanceTask {
        MaintenanceTask(
            title: "Oil",
            startDate: start,
            reminderType: .miles,
            intervalMiles: interval,
            odometerAtStart: odometer,
            createdAt: 1
        )
    }

    private func load(_ tripId: String, _ miles: Double, _ date: String, _ finish: String) -> MaintenanceMileage.LoadInput {
        MaintenanceMileage.LoadInput(tripId: tripId, id: tripId, miles: miles, date: date, actualFinishDate: finish)
    }

    private func line(
        _ id: String,
        _ description: String,
        _ amount: Double,
        _ createdAt: Int64,
        date: String = "2026-08-25"
    ) -> MaintenanceArchiveEntry {
        MaintenanceArchiveEntry(
            id: id,
            serviceName: "Shop",
            serviceDate: date,
            description: description,
            amount: MoneyCents.fromDollars(amount),
            createdAt: createdAt
        )
    }
}

final class SmartNotificationTests: XCTestCase {

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = testTimeZone
        return calendar
    }

    func testQuietHoursWrapsPastMidnight() {
        XCTAssertFalse(QuietHours.isActive(nowHour: 12, startHour: 22, endHour: 7, enabled: false))
        XCTAssertTrue(QuietHours.isActive(nowHour: 23, startHour: 22, endHour: 7, enabled: true))
        XCTAssertTrue(QuietHours.isActive(nowHour: 6, startHour: 22, endHour: 7, enabled: true))
        XCTAssertFalse(QuietHours.isActive(nowHour: 7, startHour: 22, endHour: 7, enabled: true))
        XCTAssertTrue(QuietHours.isActive(nowHour: 15, startHour: 9, endHour: 17, enabled: true))
        XCTAssertFalse(QuietHours.isActive(nowHour: 17, startHour: 9, endHour: 17, enabled: true))
        XCTAssertTrue(QuietHours.isActive(nowHour: 3, startHour: 10, endHour: 10, enabled: true))
    }

    func testPlannerMatchesAndroidCases() {
        let empty = SmartNotificationPlan.plan(hasPaycheckForLastWeek: false, dieselEntriesLastWeek: 0)
        XCTAssertTrue(empty.notifyMissingPaycheck)
        XCTAssertTrue(empty.notifyMissingDiesel)
        XCTAssertTrue(empty.hasAny)

        let present = SmartNotificationPlan.plan(hasPaycheckForLastWeek: true, dieselEntriesLastWeek: 2)
        XCTAssertFalse(present.hasAny)

        let already = SmartNotificationPlan.plan(
            hasPaycheckForLastWeek: false,
            dieselEntriesLastWeek: 0,
            alreadyNotifiedMissingWeek: true
        )
        XCTAssertFalse(already.notifyMissingPaycheck)
        XCTAssertFalse(already.notifyMissingDiesel)

        let maintenance = SmartNotificationPlan.plan(
            hasPaycheckForLastWeek: true,
            dieselEntriesLastWeek: 1,
            maintenanceDueTitles: ["Oil change", "Tires"]
        )
        XCTAssertEqual(maintenance.maintenanceDueTitles, ["Oil change", "Tires"])
        XCTAssertEqual(maintenance.maintenanceSummaryBody(), "Oil change, Tires")
    }

    func testFirstRunSchedulesOnePeriodLaterAndQuietHoursSuppress() {
        let now = makeDate(2026, 7, 28, 15, 0)
        let first = SmartNotificationEngine.evaluate(request(now: now, lastRunAt: nil))
        XCTAssertFalse(first.evaluatedNow)
        XCTAssertEqual(first.notifications.map(\.identifier), ["1", "2", "100"])
        XCTAssertEqual(first.notifications[0].fireAt, now.addingTimeInterval(24 * 60 * 60))
        XCTAssertEqual(first.notifications[0].title, "Add paycheck")
        XCTAssertEqual(first.notifications[0].body, "No data for week 30")
        XCTAssertEqual(first.notifications[2].title, "Maintenance reminder")
        XCTAssertEqual(first.notifications[2].body, "Oil — time to service the truck")
        XCTAssertEqual(first.notifications[2].channel, "truckerload_alerts")
        XCTAssertEqual(first.markNotifiedIDs, ["oil"])
        XCTAssertTrue(first.recordMissingWeek)
        XCTAssertEqual(first.lastRunAt, now)

        var quiet = request(now: now, lastRunAt: nil)
        quiet.quietEnabled = true
        quiet.quietStartHour = 14
        quiet.quietEndHour = 18
        let shifted = SmartNotificationEngine.evaluate(quiet)
        XCTAssertEqual(shifted.notifications.map(\.fireAt), Array(repeating: makeDate(2026, 7, 29, 18, 0), count: 3))
        XCTAssertFalse(shifted.suppressedByQuietHours)
        XCTAssertTrue(shifted.recordMissingWeek)
        XCTAssertEqual(shifted.markNotifiedIDs, ["oil"])
    }

    func testQuietFireInsideSameDayWindowMovesToEndHour() {
        let fire = makeDate(2026, 7, 28, 14, 40)
        let adjusted = QuietHours.adjustedFireDate(fire, startHour: 13, endHour: 17, enabled: true, calendar: calendar)
        XCTAssertEqual(adjusted, makeDate(2026, 7, 28, 17, 0))
    }

    func testQuietFireCrossingMidnightMovesToNextMorning() {
        let evening = makeDate(2026, 7, 28, 23, 30)
        XCTAssertEqual(
            QuietHours.adjustedFireDate(evening, startHour: 22, endHour: 7, enabled: true, calendar: calendar),
            makeDate(2026, 7, 29, 7, 0)
        )
        let afterMidnight = makeDate(2026, 7, 29, 2, 15)
        XCTAssertEqual(
            QuietHours.adjustedFireDate(afterMidnight, startHour: 22, endHour: 7, enabled: true, calendar: calendar),
            makeDate(2026, 7, 29, 7, 0)
        )
        let atStart = makeDate(2026, 7, 28, 22, 0)
        XCTAssertEqual(
            QuietHours.adjustedFireDate(atStart, startHour: 22, endHour: 7, enabled: true, calendar: calendar),
            makeDate(2026, 7, 29, 7, 0)
        )
    }

    func testQuietFireOutsideWindowStaysPut() {
        let midday = makeDate(2026, 7, 28, 12, 0)
        XCTAssertEqual(
            QuietHours.adjustedFireDate(midday, startHour: 22, endHour: 7, enabled: true, calendar: calendar),
            midday
        )
        let beforeStart = makeDate(2026, 7, 28, 21, 0)
        XCTAssertEqual(
            QuietHours.adjustedFireDate(beforeStart, startHour: 22, endHour: 7, enabled: true, calendar: calendar),
            beforeStart
        )
        let atEnd = makeDate(2026, 7, 29, 7, 0)
        XCTAssertEqual(
            QuietHours.adjustedFireDate(atEnd, startHour: 22, endHour: 7, enabled: true, calendar: calendar),
            atEnd
        )
        let sameDayEnd = makeDate(2026, 7, 28, 17, 0)
        XCTAssertEqual(
            QuietHours.adjustedFireDate(sameDayEnd, startHour: 13, endHour: 17, enabled: true, calendar: calendar),
            sameDayEnd
        )
        let disabled = makeDate(2026, 7, 28, 23, 0)
        XCTAssertEqual(
            QuietHours.adjustedFireDate(disabled, startHour: 22, endHour: 7, enabled: false, calendar: calendar),
            disabled
        )
        XCTAssertNil(
            QuietHours.adjustedFireDate(disabled, startHour: 8, endHour: 8, enabled: true, calendar: calendar)
        )
    }

    func testDueRunPostsNowAndASecondRunDoesNotRepeatARecordedWeek() {
        let now = makeDate(2026, 7, 29, 15, 0)
        let last = now.addingTimeInterval(-24 * 60 * 60)
        let decision = SmartNotificationEngine.evaluate(request(now: now, lastRunAt: last, russian: true))
        XCTAssertTrue(decision.evaluatedNow)
        XCTAssertEqual(decision.notifications[2].body, "Oil — пора обслуживать трак")
        XCTAssertEqual(decision.notifications[0].title, "Добавьте зарплату")
        XCTAssertEqual(decision.lastRunAt, now)

        var repeatRun = request(now: now, lastRunAt: last, russian: true)
        repeatRun.alreadyNotifiedMissingWeek = true
        repeatRun.maintenanceDue = [
            ("oil", "Oil"),
            ("tires", "Tires"),
        ]
        let bundled = SmartNotificationEngine.evaluate(repeatRun)
        XCTAssertEqual(bundled.notifications.map(\.identifier), ["100"])
        XCTAssertEqual(bundled.notifications[0].body, "2 задач: Oil, Tires")
        XCTAssertFalse(bundled.recordMissingWeek)
    }

    func testDisabledTogglesDropThoseReminders() {
        var request = request(now: makeDate(2026, 7, 29, 15, 0), lastRunAt: makeDate(2026, 7, 28, 15, 0))
        request.allowMissingWeek = false
        request.allowMaintenance = false
        let decision = SmartNotificationEngine.evaluate(request)
        XCTAssertTrue(decision.notifications.isEmpty)
        XCTAssertTrue(decision.evaluatedNow)
    }

    func testFrenchCopyLeavesEnglishAndRussianTextUnchanged() {
        let now = makeDate(2026, 7, 29, 15, 0)
        let last = now.addingTimeInterval(-24 * 60 * 60)
        let decision = SmartNotificationEngine.evaluate(request(now: now, lastRunAt: last, french: true))
        XCTAssertEqual(decision.notifications[0].title, "Ajoutez la paie")
        XCTAssertEqual(decision.notifications[0].body, "Aucune donnée pour la semaine 30")
        XCTAssertEqual(decision.notifications[1].title, "Ajoutez le diesel")
        XCTAssertEqual(decision.notifications[1].body, "Aucune donnée pour la semaine 30")
        XCTAssertEqual(decision.notifications[2].title, "Rappel d'entretien")
        XCTAssertEqual(decision.notifications[2].body, "Oil — il est temps d'entretenir le camion")

        var bundled = request(now: now, lastRunAt: last, french: true)
        bundled.alreadyNotifiedMissingWeek = true
        bundled.maintenanceDue = [("oil", "Oil"), ("tires", "Tires")]
        let many = SmartNotificationEngine.evaluate(bundled)
        XCTAssertEqual(many.notifications.map(\.identifier), ["100"])
        XCTAssertEqual(many.notifications[0].body, "2 tâches : Oil, Tires")
        XCTAssertEqual(
            SmartNotificationCopy.maintenanceBody(count: 1, summary: "Oil", russian: false, french: true),
            "1 tâche : Oil"
        )
        XCTAssertEqual(
            SmartNotificationCopy.maintenanceBody(count: 0, summary: "Oil", russian: false, french: true),
            "0 tâche : Oil"
        )
        XCTAssertEqual(
            SmartNotificationCopy.maintenanceBody(count: 2, summary: "Oil, Tires", russian: true),
            "2 задач: Oil, Tires"
        )
        XCTAssertEqual(SmartNotificationCopy.paycheckTitle(russian: false), "Add paycheck")
        XCTAssertEqual(SmartNotificationCopy.dieselTitle(russian: true), "Добавьте дизель")
    }

    private func request(now: Date, lastRunAt: Date?, russian: Bool = false, french: Bool = false) -> SmartNotificationRequest {
        SmartNotificationRequest(
            now: now,
            calendar: calendar,
            lastRunAt: lastRunAt,
            quietEnabled: false,
            quietStartHour: 22,
            quietEndHour: 7,
            allowMissingWeek: true,
            allowMaintenance: true,
            hasPaycheckForLastWeek: false,
            dieselEntriesLastWeek: 0,
            alreadyNotifiedMissingWeek: false,
            missingWeekNumber: 30,
            maintenanceDue: [("oil", "Oil")],
            russian: russian,
            french: french
        )
    }
}

final class ServiceReceiptParserTests: XCTestCase {

    func testPrefersGrandTotalOverLineItemsAndSubtotal() {
        let text = """
        Love's Truck Tire Care
        Oil change + filters
        Date: 07/15/2026
        Labor $999.00
        Filter $45.00
        Subtotal $180.00
        Tax $20.00
        Grand Total: $200.00
        Thank you
        """
        let result = ServiceReceiptParser.parse(text, defaultDate: "2026-01-01")
        XCTAssertEqual(result.amount ?? 0, 200, accuracy: 0.01)
        XCTAssertEqual(result.date, "2026-07-15")
        XCTAssertTrue(result.serviceName?.localizedCaseInsensitiveContains("Love") == true)
        XCTAssertEqual(result.descriptionHint, "Oil change + filters")
    }

    func testRussianItogoAndInvoiceLines() {
        let russian = """
        Автосервис Север
        Замена масла
        Дата: 15.07.2026
        Итого: 450.50
        """
        let parsed = ServiceReceiptParser.parse(russian, defaultDate: "2026-01-01")
        XCTAssertEqual(parsed.amount ?? 0, 450.50, accuracy: 0.01)
        XCTAssertEqual(parsed.date, "2026-07-15")
        XCTAssertEqual(parsed.serviceName, "Автосервис Север")
        XCTAssertEqual(parsed.descriptionHint, "Замена масла")

        let invoice = """
        Invoice Date: 08/25/2026
        Due Date: 08/25/2026
        Item Description Unit Price Quantity Tax Amount
        VALVE ADJUSTMENT 500.00 1.00 500.00
        OIL FILTER 43.12 1.00 43.12
        FUEL FILTER 92.31 1.00 92.31
        OIL 15.40 198.21 1.00 198.21
        PM IOL CHANGE 180.00 1.00 180.00
        FILTER AIR MOUNT 24.11 2.00 48.22
        SHOP SUPLIES 23.00 1.00 23.00
        Subtotal 1084.86
        Total 1084.86
        Amount Paid 0.00
        Balance Due 1084.86
        """
        let rows = ServiceReceiptParser.parse(invoice, defaultDate: "2026-01-01")
        XCTAssertEqual(rows.amount ?? 0, 1084.86, accuracy: 0.01)
        XCTAssertEqual(rows.date, "2026-08-25")
        XCTAssertEqual(rows.lineItems.count, 7)
        XCTAssertEqual(rows.lineItems[0].description, "VALVE ADJUSTMENT")
        XCTAssertEqual(rows.lineItems[0].amount, 500, accuracy: 0.01)
        XCTAssertEqual(rows.lineItems[3].description, "OIL 15.40")
        XCTAssertEqual(rows.lineItems[3].amount, 198.21, accuracy: 0.01)
        XCTAssertEqual(rows.lineItems[5].description, "FILTER AIR MOUNT")
        XCTAssertEqual(rows.lineItems[5].amount, 48.22, accuracy: 0.01)
    }

    func testBlankReceiptKeepsTheDefaultDate() {
        let result = ServiceReceiptParser.parse("   ", defaultDate: "2026-07-26")
        XCTAssertNil(result.amount)
        XCTAssertEqual(result.date, "2026-07-26")
        XCTAssertTrue(result.lineItems.isEmpty)
    }
}
