import XCTest
@testable import TruckoRigDomain

final class AnalyticsCalculatorTests: XCTestCase {

    private let calendar = TruckingWeek(weekStart: .sunday, timeZone: testTimeZone)
    private let now = makeDate(2025, 8, 6, 10, 0)

    private func load(rate: Double, miles: Double, on date: Date, from: String = "NC", to: String = "OH") -> LoadSummary {
        LoadSummary(
            totalRate: rate,
            totalMiles: miles,
            firstPickupAt: date,
            lastDeliveryAt: date.addingTimeInterval(86_400),
            originState: from,
            destinationState: to
        )
    }

    func testWeeklySeriesKeepsEmptyWeeksAsGaps() {
        let loads = [
            load(rate: 2000, miles: 800, on: makeDate(2025, 8, 4)),
            load(rate: 1500, miles: 600, on: makeDate(2025, 7, 22)),
        ]

        let series = AnalyticsCalculator.weeklySeries(
            loads: loads,
            weeks: 4,
            calendar: calendar,
            locale: Locale(identifier: "en_US"),
            now: now
        )

        XCTAssertEqual(series.count, 4)
        XCTAssertEqual(series.map(\.gross), [0, 1500, 0, 2000])
        XCTAssertEqual(series.last?.week, calendar.currentWeek(now: now))
    }

    func testWeeklySeriesReportsRatePerMile() {
        let series = AnalyticsCalculator.weeklySeries(
            loads: [load(rate: 2000, miles: 800, on: makeDate(2025, 8, 4))],
            weeks: 1,
            calendar: calendar,
            now: now
        )

        XCTAssertEqual(series.first?.ratePerMile ?? 0, 2.5, accuracy: 0.001)
        XCTAssertEqual(series.first?.loadCount, 1)
    }

    func testStateRevenueCreditsTheDeliveryState() {
        let loads = [
            load(rate: 2000, miles: 800, on: makeDate(2025, 8, 4), from: "NC", to: "OH"),
            load(rate: 1000, miles: 500, on: makeDate(2025, 8, 5), from: "OH", to: "TX"),
            load(rate: 1500, miles: 400, on: makeDate(2025, 8, 5), from: "TX", to: "OH"),
        ]

        let revenue = AnalyticsCalculator.stateRevenue(loads: loads)

        XCTAssertEqual(revenue.first?.state, "OH")
        XCTAssertEqual(revenue.first?.gross ?? 0, 3500, accuracy: 0.001)
        XCTAssertEqual(revenue.first?.loadCount, 2)
        XCTAssertEqual(revenue.last?.state, "TX")
    }

    func testStateRevenueFallsBackToOriginWhenDeliveryIsUnknown() {
        let revenue = AnalyticsCalculator.stateRevenue(
            loads: [load(rate: 900, miles: 300, on: makeDate(2025, 8, 4), from: "GA", to: "")]
        )

        XCTAssertEqual(revenue.map(\.state), ["GA"])
    }

    func testTopRoutesRankByGross() {
        let loads = [
            load(rate: 2000, miles: 800, on: makeDate(2025, 8, 4), from: "NC", to: "OH"),
            load(rate: 2200, miles: 900, on: makeDate(2025, 8, 5), from: "NC", to: "OH"),
            load(rate: 1000, miles: 400, on: makeDate(2025, 8, 5), from: "TX", to: "GA"),
        ]

        let routes = AnalyticsCalculator.topRoutes(loads: loads)

        XCTAssertEqual(routes.first?.id, "NC→OH")
        XCTAssertEqual(routes.first?.loadCount, 2)
        XCTAssertEqual(routes.first?.gross ?? 0, 4200, accuracy: 0.001)
        XCTAssertEqual(routes.first?.averageGross ?? 0, 2100, accuracy: 0.001)
        XCTAssertEqual(routes.count, 2)
    }

    func testMilesPerGallonUsesOdometerSpanAndLaterFills() {
        // 500 miles covered on the 80 gallons bought after the first reading.
        let mpg = AnalyticsCalculator.milesPerGallon(odometers: [
            (100_000, 70),
            (100_250, 40),
            (100_500, 40),
        ])

        XCTAssertEqual(mpg, 6.3, accuracy: 0.05)
    }

    func testDailyDistributionUsesEnglishLabelsFromWeekStart() {
        let loads = [
            load(rate: 100, miles: 10, on: makeDate(2025, 8, 3)),
            load(rate: 2500, miles: 800, on: makeDate(2025, 8, 4)),
        ]

        let days = AnalyticsCalculator.dailyDistribution(loads: loads, calendar: calendar)

        XCTAssertEqual(days.map(\.label), ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"])
        let russian = Locale(identifier: "ru_RU")
        var russianCalendar = Calendar(identifier: .gregorian)
        russianCalendar.locale = russian
        russianCalendar.firstWeekday = 1
        XCTAssertEqual(AnalyticsCalculator.weekdayLabels(locale: russian), russianCalendar.shortWeekdaySymbols)
        XCTAssertEqual(days[0].gross, 100, accuracy: 0.001)
        XCTAssertEqual(days[1].gross, 2500, accuracy: 0.001)
        XCTAssertEqual(days[2].gross, 0, accuracy: 0.001)
    }

    func testTopRoutesPreferCityLabels() {
        var lane = load(rate: 2500, miles: 850, on: makeDate(2025, 8, 4))
        lane.originLabel = "Garner, NC"
        lane.destinationLabel = "Dallas, TX"

        let routes = AnalyticsCalculator.topRoutes(loads: [lane])

        XCTAssertEqual(routes.first?.label, "Garner, NC → Dallas, TX")
        XCTAssertEqual(routes.first?.ratePerMile ?? 0, 2.94, accuracy: 0.001)
    }

    func testWeeklySeriesFilesAStraddleLoadOnTheDeliveryWeek() {
        let week = TruckingWeek(weekStart: .sunday, timeZone: testTimeZone)
        let pickup = makeDate(2026, 3, 7)
        let delivery = makeDate(2026, 3, 9)
        let pickupWeek = week.week(for: pickup)
        let deliveryWeek = week.week(for: delivery)
        XCTAssertNotEqual(pickupWeek, deliveryWeek)
        let load = LoadSummary(
            totalRate: 1000,
            totalMiles: 400,
            firstPickupAt: pickup,
            lastDeliveryAt: delivery,
            reportingWeek: deliveryWeek
        )
        let series = AnalyticsCalculator.weeklySeries(
            loads: [load],
            weeks: 3,
            calendar: week,
            now: makeDate(2026, 3, 11)
        )
        XCTAssertEqual(series.first { $0.week == deliveryWeek }?.gross ?? 0, 1000, accuracy: 0.001)
        XCTAssertEqual(series.first { $0.week == pickupWeek }?.gross ?? -1, 0, accuracy: 0.001)
    }

    func testMetricExportWritesKilometersAndLiters() {
        let summary = AnalyticsSummary(
            totalLoads: 1,
            totalGross: 200,
            totalMiles: 100,
            avgRpm: 2,
            avgPerLoad: 200,
            bestWeek: nil
        )
        let shown = AnalyticsExportUnits.summary(summary, system: .kilometers)
        XCTAssertEqual(shown.totalMiles, MeasurementUnits.kilometers(fromMiles: 100), accuracy: 0.001)
        XCTAssertEqual(shown.avgRpm, MeasurementUnits.perKilometer(fromPerMile: 2), accuracy: 0.001)

        let finance = AnalyticsExportUnits.finance(
            PeriodFinance(paycheckTotal: 0, dieselTotal: 378.5411784, dieselGallons: 100, dieselSavings: 0),
            system: .kilometers
        )
        XCTAssertEqual(finance.dieselGallons, MeasurementUnits.liters(fromGallons: 100), accuracy: 0.001)
        let price = finance.avgPricePerGallon ?? 0
        XCTAssertEqual(price, MeasurementUnits.pricePerLiter(fromPricePerGallon: 3.785411784), accuracy: 0.001)
    }

    func testMilesPerGallonNeedsTwoReadings() {
        XCTAssertEqual(AnalyticsCalculator.milesPerGallon(odometers: [(100_000, 70)]), 0, accuracy: 0.001)
        XCTAssertEqual(AnalyticsCalculator.milesPerGallon(odometers: []), 0, accuracy: 0.001)
    }
}
