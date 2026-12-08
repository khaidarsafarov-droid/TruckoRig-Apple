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

    func testSameDayFinishCountsAndEarlierFinishDoesNot() {
        let loads = [
            load("T-OLD", 5_000, "2026-07-20", "2026-07-22"),
            load("T-SAME-DAY", 1_778, "2026-07-24", "2026-07-24"),
            load("T-B", 1_502, "2026-07-28", "2026-07-28"),
        ]
        let snap = MaintenanceMileage.calculate(
            baseOdometer: 878_030,
            targetInterval: 20_000,
            serviceDate: "2026-07-24",
            loads: loads,
            today: today,
            week: week
        )
        XCTAssertEqual(snap.totalDrivenMiles, 3_280)
        XCTAssertEqual(snap.currentOdometer, 881_310)
        XCTAssertEqual(snap.targetOdometer, 898_030)
        XCTAssertEqual(snap.remainingMiles, 16_720)
        XCTAssertEqual(snap.loadCount, 2)
        XCTAssertFalse(snap.isUrgent)
    }

    func testFinishDateNotStartWhenTripSpansService() {
        let snap = MaintenanceMileage.calculate(
            baseOdometer: 878_030,
            targetInterval: 20_000,
            serviceDate: "2026-07-24",
            loads: [load("T-SPAN", 1_502, "2026-07-22", "2026-07-28")],
            today: today,
            week: week
        )
        XCTAssertEqual(snap.milesSinceService, 1_502)
        XCTAssertEqual(snap.remainingMiles, 18_498)
    }

    func testFarFutureMisdatedEndIsDroppedAndSameWeekAheadOfTheClockCounts() {
        let future = MaintenanceMileage.calculate(
            baseOdometer: 100_000,
            targetInterval: 5_000,
            serviceDate: "2026-07-24",
            loads: [
                load("T-FUT", 200_000, "2026-12-01", "2026-12-01"),
                load("T-OK", 800, "2026-07-26", "2026-07-26"),
            ],
            today: today,
            week: week
        )
        XCTAssertEqual(future.milesSinceService, 800)

        let midWeek = makeDate(2026, 7, 22, 12, 0)
        let sameWeek = MaintenanceMileage.calculate(
            baseOdometer: 100_000,
            targetInterval: 20_000,
            serviceDate: "2026-07-20",
            loads: [load("T-WEEK", 1_502, "2026-07-25", "2026-07-25")],
            today: midWeek,
            week: week
        )
        XCTAssertEqual(sameWeek.milesSinceService, 1_502)
        XCTAssertEqual(sameWeek.loadCount, 1)
    }

    func testMilesStayWholeNumbersAndDuplicateTripIdsCountOnce() {
        XCTAssertEqual(MaintenanceMileage.milesAsLong(1_778.4), 1_778)
        XCTAssertEqual(MaintenanceMileage.milesAsLong(20_000), 15_000)
        let snap = MaintenanceMileage.calculate(
            baseOdometer: 10,
            targetInterval: 100,
            serviceDate: "2026-07-24",
            loads: [
                load("A", 1_500, "2026-07-25", "2026-07-25"),
                load("A", 1_778, "2026-07-26", "2026-07-26"),
            ],
            today: today,
            week: week
        )
        XCTAssertEqual(snap.milesSinceService, 1_500)
        XCTAssertEqual(snap.loadCount, 1)
    }

    func testProgressMapsTheOilChangeScreenshot() {
        let task = MaintenanceTask(
            title: "Замена масло",
            startDate: "2026-07-24",
            reminderType: .miles,
            intervalMiles: 20_000,
            odometerAtStart: 878_030
        )
        let progress = MaintenanceMileage.progress(
            task: task,
            loads: [load("T-113Q6BJDT", 1_502, "2026-07-28", "2026-07-28")],
            today: today,
            week: week
        )
        XCTAssertEqual(progress.milesDrivenSinceStart, 1_502, accuracy: 0.01)
        XCTAssertEqual(progress.estimatedOdometer ?? 0, 879_532, accuracy: 0.01)
        XCTAssertEqual(progress.targetOdometer ?? 0, 898_030, accuracy: 0.01)
        XCTAssertEqual(progress.milesRemaining ?? 0, 18_498, accuracy: 0.01)
        XCTAssertEqual(progress.loadsCounted, 1)
        XCTAssertFalse(progress.isDue)
        XCTAssertEqual(progress.progressFraction, 1_502 / 20_000, accuracy: 0.0001)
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

        var dated = MaintenanceTaskDraft(
            title: "Inspection",
            startDate: "2026-07-24",
            reminderType: .date,
            odometerAtStart: "",
            dueDate: "2026-08-24",
            repeatDays: ""
        )
        guard case .success(let oneShot) = dated.validated(nowMillis: 1) else {
            return XCTFail("blank repeat and blank odometer should save")
        }
        XCTAssertNil(oneShot.repeatIntervalDays)
        XCTAssertNil(oneShot.odometerAtStart)
        dated.repeatDays = "0"
        XCTAssertEqual(dated.validated(nowMillis: 1), .failure(.invalidRepeat))
        dated.repeatDays = "3651"
        XCTAssertEqual(dated.validated(nowMillis: 1), .failure(.invalidRepeat))
        dated.repeatDays = "180"
        dated.odometerAtStart = "-1"
        XCTAssertEqual(dated.validated(nowMillis: 1), .failure(.invalidOdometer))
    }

    func testDoneRollsTheSameRowTheNotificationUses() {
        let oil = MaintenanceTask(
            id: "oil",
            title: "Oil",
            startDate: "2026-01-01",
            reminderType: .miles,
            intervalMiles: 5_000,
            odometerAtStart: 100_000,
            notifiedAt: 9,
            createdAt: 1
        )
        let screen = MaintenanceCompletion.afterDone(
            task: oil,
            estimatedOdometer: 104_200,
            todayISO: "2026-10-28",
            nowMillis: 50,
            calendar: week.calendar
        )
        let notification = MaintenanceCompletion.afterDone(
            task: oil,
            estimatedOdometer: 104_200,
            todayISO: "2026-10-28",
            nowMillis: 50,
            calendar: week.calendar
        )
        XCTAssertEqual(screen, notification)
        XCTAssertTrue(screen.rolledForward)
        XCTAssertEqual(screen.task.id, "oil")
        XCTAssertFalse(screen.task.isCompleted)
        XCTAssertNil(screen.task.notifiedAt)
        XCTAssertEqual(screen.task.odometerAtStart ?? 0, 104_200, accuracy: 0.01)
        XCTAssertEqual(screen.task.startDate, "2026-10-28")

        let closed = MaintenanceCompletion.afterDone(
            task: MaintenanceTask(
                id: "dot",
                title: "DOT",
                startDate: "2026-01-01",
                reminderType: .date,
                dueDate: "2026-08-01"
            ),
            estimatedOdometer: nil,
            todayISO: "2026-10-28",
            nowMillis: 50,
            calendar: week.calendar
        )
        XCTAssertFalse(closed.rolledForward)
        XCTAssertTrue(closed.task.isCompleted)
        XCTAssertEqual(closed.task.completedAt, 50)
    }

    func testFingerprintIncludesOdometerAndEditClearsTheNotifiedStamp() {
        var task = milesTask(interval: 5_000, odometer: 100_000, start: "2026-01-01")
        task.id = "oil"
        task.notifiedAt = 12
        var edited = task
        edited.odometerAtStart = 101_000
        XCTAssertNotEqual(MaintenanceCompletion.fingerprint(task), MaintenanceCompletion.fingerprint(edited))
        let applied = MaintenanceCompletion.applyingEdit(existing: task, validated: edited)
        XCTAssertEqual(applied.id, "oil")
        XCTAssertNil(applied.notifiedAt)
        XCTAssertEqual(applied.createdAt, task.createdAt)

        let same = MaintenanceCompletion.applyingEdit(existing: task, validated: task)
        XCTAssertEqual(same.notifiedAt, 12)
    }

    func testRepeatSkipsCyclesThatAreAlreadyPast() {
        let next = MaintenanceCompletion.nextDueISO(
            currentDue: "2026-01-01",
            intervalDays: 30,
            todayISO: "2026-03-15",
            calendar: week.calendar
        )
        XCTAssertGreaterThan(next, "2026-03-15")
        let inferred = MaintenanceCompletion.inferredRepeatDays(
            start: "2026-01-01",
            due: "2026-04-01",
            calendar: week.calendar
        )
        XCTAssertEqual(inferred, 90)
        XCTAssertNil(
            MaintenanceCompletion.inferredRepeatDays(
                start: "2026-01-01",
                due: "2026-01-01",
                calendar: week.calendar
            )
        )
    }

    func testSoonBandAndSpendAndTaxGap() {
        let soon = MaintenanceProgress(
            task: milesTask(interval: 10_000, odometer: 100_000, start: "2026-01-01"),
            milesDrivenSinceStart: 9_200,
            estimatedOdometer: 109_200,
            targetOdometer: 110_000,
            milesRemaining: 800,
            daysRemaining: nil,
            isDue: false
        )
        XCTAssertEqual(MaintenanceStatus.urgency(for: soon), .soon)
        var due = soon
        due.isDue = true
        due.milesRemaining = 0
        XCTAssertEqual(MaintenanceStatus.urgency(for: due), .due)

        let dated = MaintenanceProgress(
            task: MaintenanceTask(title: "DOT", startDate: "2026-01-01", reminderType: .date, dueDate: "2026-08-01"),
            milesDrivenSinceStart: 0,
            estimatedOdometer: nil,
            targetOdometer: nil,
            milesRemaining: nil,
            daysRemaining: 5,
            isDue: false
        )
        XCTAssertEqual(MaintenanceStatus.urgency(for: dated), .soon)

        let summary = MaintenanceSpend.summary(
            entries: [
                line("1", "Oil", 100, 1, date: "2026-07-02"),
                line("2", "Tires", 40, 2, date: "2026-03-02"),
            ],
            loads: [load("T", 1_000, "2026-07-02", "2026-07-02")],
            today: makeDate(2026, 7, 28, 12, 0),
            calendar: week.calendar
        )
        XCTAssertEqual(summary.yearTotal, 140, accuracy: 0.01)
        XCTAssertEqual(summary.monthTotal, 100, accuracy: 0.01)
        XCTAssertEqual(summary.monthMiles, 1_000, accuracy: 0.01)
        XCTAssertEqual(summary.monthPerMile ?? 0, 0.1, accuracy: 0.001)
        XCTAssertNil(MaintenanceSpend.summary(
            entries: [],
            loads: [],
            today: today,
            calendar: week.calendar
        ).yearPerMile)

        let fees = MaintenanceSpend.uncountedFees(
            items: [ServiceReceiptLine(description: "Oil", amount: 90)],
            total: 100
        )
        XCTAssertEqual(fees ?? 0, 10, accuracy: 0.001)
        XCTAssertNil(MaintenanceSpend.uncountedFees(items: [], total: 100))
    }

    func testCalibrationOffsetSkipsAReminderRolledToday() {
        let state = TruckOdometerCalibration.calibrate(
            dashMiles: 105_000,
            appEstimates: [102_000, 100_000],
            nowMillis: 50
        )
        XCTAssertEqual(state.offsetMiles, 3_000, accuracy: 0.01)
        XCTAssertEqual(state.reading, 105_000, accuracy: 0.01)
        let calendar = week.calendar
        let calibratedAt = Int64(today.timeIntervalSince1970 * 1000)
        let olderState = TruckOdometerState(reading: 105_000, offsetMiles: 3_000, calibratedAt: calibratedAt)
        let older = TruckOdometerCalibration.untrackedMiles(
            taskStart: "2026-01-01",
            state: olderState,
            calendar: calendar
        )
        XCTAssertEqual(older, 3_000, accuracy: 0.01)
        let rolled = TruckOdometerCalibration.untrackedMiles(
            taskStart: MaintenanceMileage.isoDay(today, calendar: calendar),
            state: olderState,
            calendar: calendar
        )
        XCTAssertEqual(rolled, 0, accuracy: 0.01)
    }

    func testMilesOrDateIsDueWhenEitherSideArrives() {
        let task = MaintenanceTask(
            title: "PM",
            startDate: "2026-01-01",
            reminderType: .milesOrDate,
            intervalMiles: 35_000,
            odometerAtStart: 100_000,
            dueDate: "2026-07-01",
            repeatIntervalDays: 180
        )
        let progress = MaintenanceMileage.progress(task: task, loads: [], today: today, week: week)
        XCTAssertTrue(progress.isDue)
        XCTAssertEqual(progress.milesRemaining ?? 0, 35_000, accuracy: 0.01)
        let outcome = MaintenanceCompletion.afterDone(
            task: task,
            estimatedOdometer: 100_000,
            todayISO: "2026-07-28",
            nowMillis: 5,
            calendar: week.calendar
        )
        XCTAssertTrue(outcome.rolledForward)
        XCTAssertEqual(outcome.task.odometerAtStart ?? 0, 100_000, accuracy: 0.01)
        XCTAssertGreaterThan(outcome.task.dueDate ?? "", "2026-07-28")
    }

    func testHistorySearchYearAndPDF() {
        let visits = MaintenanceVisits.group([
            line("1", "Oil filter", 40, 1, date: "2026-02-01"),
            line("2", "Steer tires", 800, 2, date: "2025-05-01"),
        ])
        let oil = MaintenanceHistory.matching(
            visits,
            query: MaintenanceHistoryQuery(text: "oil", year: 2026, categoryID: "oil")
        )
        XCTAssertEqual(oil.count, 1)
        XCTAssertEqual(MaintenanceHistory.years(in: visits), [2026, 2025])
        XCTAssertEqual(MaintenancePresets.all.count, 6)
        XCTAssertEqual(MaintenancePresets.all.first { $0.id == "pm" }?.reminderType, .milesOrDate)
        let pdf = MaintenanceHistoryPDF.data(visits: visits, title: "Maintenance")
        let text = String(decoding: pdf, as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("%PDF"))
        XCTAssertTrue(text.contains("Oil filter"))
        XCTAssertTrue(text.contains("%%EOF"))
    }

    func testEditedVisitKeepsLineIds() {
        let draft = MaintenanceArchiveDraft.fromVisit(MaintenanceVisit(
            shopName: "Shop",
            serviceDate: "2026-08-01",
            photoPath: "receipts/a.jpg",
            createdAt: 5,
            lines: [
                MaintenanceArchiveEntry(
                    id: "line-1",
                    serviceName: "Shop",
                    serviceDate: "2026-08-01",
                    description: "Oil",
                    amount: MoneyCents.fromDollars(40),
                    createdAt: 5
                ),
            ]
        ))
        let entries = draft.toEntries(createdAt: 5)
        XCTAssertEqual(entries.map(\.id), ["line-1"])
        XCTAssertEqual(entries[0].amount.cents, 4_000)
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
