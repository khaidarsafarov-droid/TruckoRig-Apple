import XCTest
@testable import TruckoRigDomain

final class GoalPercentLabelTests: XCTestCase {
    func testStaysAt99UntilTheGoalIsReached() {
        XCTAssertEqual(GoalPercentLabel.display(current: 808_292, goal: 1_500_000), 54)
        XCTAssertEqual(GoalPercentLabel.display(current: 1_499_900, goal: 1_500_000), 99)
        XCTAssertEqual(GoalPercentLabel.display(rawPercent: 99.6), 99)
        XCTAssertEqual(GoalPercentLabel.display(current: 1_500_000, goal: 1_500_000), 100)
        XCTAssertEqual(GoalPercentLabel.display(current: 1_950_000, goal: 1_500_000), 130)
        XCTAssertEqual(GoalPercentLabel.display(current: 0, goal: 1_500), 0)
        XCTAssertEqual(USMoneyFormat.ringPercent(99.6), "99%")
        XCTAssertEqual(USMoneyFormat.ringPercent(130), "130%")
        XCTAssertEqual(USMoneyFormat.ringPercent(89.28), "89.3%")
    }
}

final class AnalyticsWindowTests: XCTestCase {
    private var calendar: TruckingWeek {
        TruckingWeek(weekStart: .sunday, timeZone: TimeZone(secondsFromGMT: 0) ?? .current)
    }

    private var today: Date {
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 8
        parts.day = 26
        parts.hour = 12
        return calendar.calendar.date(from: parts) ?? Date()
    }

    func testDefaultPresetAndToggles() {
        let filter = AnalyticsSelection.default
        XCTAssertEqual(filter.preset, .last12Weeks)
        XCTAssertFalse(filter.isCalendar)
        XCTAssertEqual(filter.exportKey, "LAST_12_WEEKS")

        let year = AnalyticsSelection.default.selectYear(2026).selectMonth(8).selectWeek(34, 2026).selectYear(2025)
        XCTAssertTrue(year.isCalendar)
        XCTAssertNil(year.preset)
        XCTAssertEqual(year.year, 2025)
        XCTAssertNil(year.month)
        XCTAssertEqual(year.exportKey, "Y2025")

        let august = AnalyticsSelection.default.selectYear(2026).selectMonth(8)
        XCTAssertNil(august.selectMonth(8).month)
        let week = august.selectWeek(34, 2026)
        XCTAssertEqual(week.exportKey, "Y2026_M8_W34_2026")
        XCTAssertNil(week.selectWeek(34, 2026).weekNumber)
        XCTAssertEqual(week.selectPreset(.last6Months).preset, .last6Months)
        XCTAssertEqual(AnalyticsSelection.default.selectMonth(3), AnalyticsSelection.default)
    }

    func testYearsMonthsAndOpenLast12Weeks() {
        XCTAssertEqual(AnalyticsWindow.years(now: today, calendar: calendar), [2026, 2025, 2024, 2023, 2022])
        XCTAssertEqual(AnalyticsWindow.months(year: 2026, now: today, calendar: calendar), Array(1...8))
        XCTAssertEqual(AnalyticsWindow.months(year: 2025, now: today, calendar: calendar), Array(1...12))
        XCTAssertTrue(AnalyticsWindow.months(year: 2027, now: today, calendar: calendar).isEmpty)

        let bounds = AnalyticsWindow.dateBounds(.default, now: today, calendar: calendar)
        let slots = AnalyticsWindow.recentWeeks(12, now: today, calendar: calendar)
        let start = calendar.startDate(of: slots[0]).map { AnalyticsWindow.iso($0, calendar) }
        XCTAssertEqual(bounds.minDate, start)
        XCTAssertEqual(bounds.maxDate, "")
        let all = AnalyticsWindow.dateBounds(AnalyticsSelection(preset: .allTime), now: today, calendar: calendar)
        XCTAssertEqual(all.minDate, "")
        XCTAssertEqual(all.maxDate, "")
        XCTAssertNil(AnalyticsWindow.weekSlots(AnalyticsSelection(preset: .allTime), now: today, calendar: calendar))
    }

    func testSpanningWeekBelongsToTheMonthOfItsLastDay() {
        let week = calendar.week(for: day(2025, 1, 26))
        let february = AnalyticsSelection.default.selectYear(2025).selectMonth(2)
        let slots = AnalyticsWindow.weekSlots(february, now: today, calendar: calendar)
        XCTAssertTrue(slots?.contains(week) == true)
        let january = AnalyticsSelection.default.selectYear(2025).selectMonth(1)
        XCTAssertFalse(AnalyticsWindow.weekSlots(january, now: today, calendar: calendar)?.contains(week) == true)
        let one = february.selectWeek(week.weekNumber, week.year)
        let bounds = AnalyticsWindow.dateBounds(one, now: today, calendar: calendar)
        XCTAssertEqual(bounds.minDate, calendar.startDate(of: week).map { AnalyticsWindow.iso($0, calendar) })
        XCTAssertEqual(bounds.maxDate, calendar.endDate(of: week).map { AnalyticsWindow.iso($0, calendar) })
    }

    func testSummaryMath() {
        let loads = [
            LoadSummary(totalRate: 1000, totalMiles: 400),
            LoadSummary(totalRate: 500, totalMiles: 100),
        ]
        let weeks = [
            WeeklyPoint(week: WeekRef(weekNumber: 1, year: 2026), label: "a", gross: 1000, miles: 400, loadCount: 1),
            WeeklyPoint(week: WeekRef(weekNumber: 2, year: 2026), label: "b", gross: 500, miles: 100, loadCount: 1),
        ]
        let summary = AnalyticsWindow.summary(loads: loads, weeks: weeks)
        XCTAssertEqual(summary.totalLoads, 2)
        XCTAssertEqual(summary.totalGross, 1500, accuracy: 0.001)
        XCTAssertEqual(summary.avgRpm, 3, accuracy: 0.001)
        XCTAssertEqual(summary.avgPerLoad, 750, accuracy: 0.001)
        XCTAssertEqual(summary.bestWeek?.label, "a")
    }

    func testReportStartsWithBomAndSkipsBlankDriver() {
        let labels = sampleLabels(owner: "")
        let summary = AnalyticsSummary(
            totalLoads: 1, totalGross: 100, totalMiles: 40, avgRpm: 2.5, avgPerLoad: 100, bestWeek: nil
        )
        let csv = AnalyticsReportBuilder.csv(
            summary: summary,
            finance: PeriodFinance(),
            weeks: [],
            routes: [],
            days: [],
            labels: labels
        )
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}"))
        XCTAssertFalse(csv.contains("Driver:"))
        XCTAssertFalse(csv.contains("Net profit"))
        let named = AnalyticsReportBuilder.readableText(
            summary: summary,
            finance: PeriodFinance(),
            weeks: [],
            routes: [],
            days: [],
            labels: sampleLabels(owner: "Ada Lovelace"),
            distance: { "\($0) mi" }
        )
        XCTAssertTrue(named.contains("Driver: Ada Lovelace"))
    }

    private func sampleLabels(owner: String) -> AnalyticsExportLabels {
        AnalyticsExportLabels(
            appName: "TruckoRig", title: "My numbers", periodLine: "Period: All time",
            ownerLabel: "Driver", ownerName: owner, summarySection: "Summary",
            totalLoads: "Loads", totalGross: "Gross", totalMiles: "Miles", avgRpm: "RPM",
            avgPerLoad: "Per load", bestWeek: "Best week", financeSection: "Money",
            paycheck: "Paycheck", diesel: "Diesel", gallons: "Gallons", avgPrice: "Price",
            savings: "Savings", weeklySection: "Weeks", routesSection: "Routes",
            dailySection: "Days", weekColumn: "Week", yearColumn: "Year", amountColumn: "Amount",
            milesColumn: "Miles", loadsColumn: "Loads", routeColumn: "Route", rpmColumn: "RPM",
            dayColumn: "Day", empty: "Empty"
        )
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var parts = DateComponents()
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = 12
        return calendar.calendar.date(from: parts) ?? Date()
    }
}

final class GoalWeekHistoryTests: XCTestCase {
    func testSixClosedWeeksNewestFirstAndHiddenWhenEmpty() {
        let calendar = TruckingWeek(weekStart: .sunday, timeZone: TimeZone(secondsFromGMT: 0) ?? .current)
        let current = WeekRef(weekNumber: 10, year: 2026)
        var gross: [WeekRef: Double] = [:]
        gross[calendar.shift(current, by: -1)] = 6_200
        gross[calendar.shift(current, by: -2)] = 4_000
        let rows = GoalWeekHistory.records(
            grossByWeek: gross,
            current: current,
            target: 6_000,
            calendar: calendar,
            label: { "W\($0.weekNumber)" }
        )
        XCTAssertEqual(rows.count, 6)
        XCTAssertEqual(rows[0].week, calendar.shift(current, by: -1))
        XCTAssertTrue(rows[0].met)
        XCTAssertFalse(rows[1].met)
        XCTAssertTrue(GoalWeekHistory.showsCard(rows))
        XCTAssertFalse(GoalWeekHistory.showsCard(rows.map { row in
            var copy = row
            copy.gross = 0
            copy.met = false
            return copy
        }))
        XCTAssertEqual(GoalPlanTools.changePercent(current: 6_200, previous: 6_200), 0)
    }
}

final class LifetimeTotalsTests: XCTestCase {
    func testRpmIsIncomeOverMiles() {
        let totals = LifetimeTotals.make(loads: [
            LoadSummary(totalRate: 2500, totalMiles: 1000),
            LoadSummary(totalRate: 0, totalMiles: 0),
        ])
        XCTAssertEqual(totals.loads, 2)
        XCTAssertEqual(totals.income, 2500, accuracy: 0.001)
        XCTAssertEqual(totals.rpm, 2.5, accuracy: 0.001)
    }
}

final class BrokerRateTemplateEngineTests: XCTestCase {
    private let reference = Date(timeIntervalSince1970: 1_753_401_600)

    func testCatalogHasTheTenBrokers() {
        XCTAssertEqual(BrokerRateTemplateEngine.builtinCount, 10)
    }

    func testSchneiderPartsMustMatchInCents() {
        XCTAssertEqual(BrokerRateTemplateEngine.partsAgree(Self.schneider), true)
        let short = Self.schneider.replacingOccurrences(of: "Total $1,775.25", with: "Total $1,700.00")
        XCTAssertEqual(BrokerRateTemplateEngine.partsAgree(short), false)
        let check = BrokerRateTemplateEngine.ratePartCheck(short)
        XCTAssertEqual(check?.labeledCents, 170_000)
        XCTAssertEqual(check?.partsCents, 177_525)
        XCTAssertNotNil(BrokerRateTemplateEngine.parseOne(short, reference: reference))
    }

    func testWeightAndAShortDecimalOnTheTotalLineStayTheDollarAmount() {
        let text = """
        TQL
        Load Information
        PO# 8844221
        Total Weight: 42000 lbs, $1,850.5
        Pick Ups
        Address: 100 Main St Dallas, TX 75001
        Deliveries
        Address: 200 Oak Ave Denver, CO 80202
        """
        let load = BrokerRateTemplateEngine.parseOne(text, reference: reference)
        XCTAssertEqual(load?.totalRate ?? 0, 1850.5, accuracy: 0.001)
        let weightOnly = text.replacingOccurrences(of: ", $1,850.5", with: "")
        XCTAssertNil(BrokerRateTemplateEngine.parseOne(weightOnly, reference: reference))
    }

    func testTaughtLabelsLoseToAmazonRelay() {
        let taught = TaughtBrokerTemplate(tripLabel: "PO#", rateLabel: "Total")
        let mixed = """
        TQL
        Load Information
        PO# 8844221
        Total: $1,850.00
        Pick Ups
        Address: 100 Main St Dallas, TX 75001
        Deliveries
        Address: 200 Oak Ave Denver, CO 80202

        Trip ID: T-116KYL6KW
        Total Rate: 2500.00
        Total Loaded Miles: 850 mi
        Pu-address: SWF2, Garner, NC
        Del-address: TOL3, Perrysburg, OH
        """
        let loads = InboundLoadParser.parseAll(mixed, reference: reference)
        XCTAssertEqual(loads.first?.tripId, "T-116KYL6KW")
        XCTAssertEqual(loads.first?.totalRate ?? 0, 2500, accuracy: 0.001)
        let onlyTaught = """
        PO# ABCD99
        Total: $900.00
        Pick Ups
        Address: 100 Main St Dallas, TX 75001
        Deliveries
        Address: 200 Oak Ave Denver, CO 80202
        """
        let parsed = BrokerRateTemplateEngine.parseOne(onlyTaught, reference: reference, userTemplates: [taught])
        XCTAssertEqual(parsed?.tripId, "ABCD99")
        XCTAssertEqual(parsed?.totalRate ?? 0, 900, accuracy: 0.001)
        XCTAssertTrue(parsed?.pointA.contains("Dallas") == true)
    }

    func testRatePartConfirmationReplacesAnAutosave() {
        let short = Self.schneider.replacingOccurrences(of: "Total $1,775.25", with: "Total $1,700.00")
        let decision = TelegramIngest.decide(short, reference: reference)
        guard case .confirmRateParts(let labeled, let parts) = decision else {
            return XCTFail("expected a rate-part question, got \(decision)")
        }
        XCTAssertEqual(labeled, 1700, accuracy: 0.001)
        XCTAssertEqual(parts, 1775.25, accuracy: 0.001)
    }

    func testUserTemplatesCapAtTwenty() {
        var stored: [TaughtBrokerTemplate] = []
        for index in 0..<25 {
            stored = UserBrokerTemplates.adding(
                TaughtBrokerTemplate(tripLabel: "Trip \(index)", rateLabel: "Rate \(index)"),
                to: stored
            )
        }
        XCTAssertEqual(stored.count, 20)
        XCTAssertEqual(stored.first?.tripLabel, "Trip 24")
    }

    private static let schneider = """
    Schneider
    Shipment ID: SHP100200
    Linehaul $1,500.00
    Fuel Surcharge $200.00
    Accessorials $75.25
    AGREED TO RATE
    Total $1,775.25
    Pick Ups
    Address: 100 Main St Dallas, TX 75001
    Deliveries
    Address: 200 Oak Ave Denver, CO 80202
    Miles: 900
    """
}
