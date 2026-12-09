import Foundation
import Observation

/// «Мои цифры». Presets and the year → month → week drill-down match Android `AnalyticsFilter`.
@Observable
final class AnalyticsViewModel {
    var selection = AnalyticsSelection.default

    func selectPreset(_ preset: AnalyticsPreset) {
        selection = selection.selectPreset(preset)
    }

    func selectYear(_ year: Int) {
        selection = selection.selectYear(year)
    }

    func selectMonth(_ month: Int) {
        selection = selection.selectMonth(month)
    }

    func selectWeek(_ week: WeekRef) {
        selection = selection.selectWeek(week.weekNumber, week.year)
    }

    func page(
        loads: [Load],
        paychecks: [Paycheck],
        diesel: [Diesel],
        calendar: TruckingWeek,
        locale: Locale = AppLocale.locale,
        now: Date = Date()
    ) -> AnalyticsPage {
        let summaries = loads.map(\.summary)
        let bounds = AnalyticsWindow.dateBounds(selection, now: now, calendar: calendar)
        let slots = AnalyticsWindow.weekSlots(selection, now: now, calendar: calendar)
        let weeks: [WeeklyPoint]
        if let slots {
            weeks = points(slots, loads: summaries, calendar: calendar, locale: locale, now: now)
        } else {
            let count = allTimeWeekCount(summaries: summaries, calendar: calendar, now: now)
            weeks = AnalyticsCalculator.weeklySeries(
                loads: summaries,
                weeks: count,
                calendar: calendar,
                locale: locale,
                now: now
            )
        }
        let ranged = loadsInWindow(summaries, slots: slots, bounds: bounds, calendar: calendar)
        let start = AnalyticsWindow.date(from: bounds.minDate, calendar: calendar)
        let endDay = AnalyticsWindow.date(from: bounds.maxDate, calendar: calendar)
        let end = endDay.flatMap { calendar.calendar.date(byAdding: .day, value: 1, to: $0) }
        let range: Range<Date>? = {
            if start == nil && end == nil { return nil }
            return (start ?? .distantPast)..<(end ?? .distantFuture)
        }()
        return AnalyticsPage(
            summary: AnalyticsWindow.summary(loads: ranged, weeks: weeks),
            finance: PeriodFinanceCalculator.calculate(
                paychecks: paychecks.map {
                    PaycheckSlice(
                        amount: $0.amount,
                        weekNumber: $0.weekNumber,
                        year: $0.year,
                        date: $0.date,
                        updatedAt: $0.updatedAt
                    )
                },
                diesel: diesel.map {
                    DieselSlice(
                        gallons: $0.gallons,
                        totalCost: $0.totalCost,
                        pricePerGallon: $0.pricePerGallon,
                        discountPricePerGallon: $0.discountPricePerGallon,
                        date: $0.date
                    )
                },
                range: range
            ),
            routes: AnalyticsCalculator.topRoutes(loads: ranged, limit: 5),
            daily: AnalyticsCalculator.dailyDistribution(
                loads: ranged,
                calendar: calendar,
                locale: AppLocale.locale
            ),
            weeks: weeks,
            bounds: bounds
        )
    }

    func years(calendar: TruckingWeek, now: Date = Date()) -> [Int] {
        AnalyticsWindow.years(now: now, calendar: calendar)
    }

    func months(calendar: TruckingWeek, now: Date = Date()) -> [Int] {
        guard let year = selection.year else { return [] }
        return AnalyticsWindow.months(year: year, now: now, calendar: calendar)
    }

    func weeks(calendar: TruckingWeek, now: Date = Date()) -> [WeekRef] {
        guard let year = selection.year, let month = selection.month else { return [] }
        return AnalyticsWindow.weeks(year: year, month: month, now: now, calendar: calendar)
    }

    private func points(
        _ slots: [WeekRef],
        loads: [LoadSummary],
        calendar: TruckingWeek,
        locale: Locale,
        now: Date
    ) -> [WeeklyPoint] {
        let formatter = WeekLabelFormatter(week: calendar, locale: locale)
        let grouped = Dictionary(grouping: loads) { load -> WeekRef in
            AnalyticsCalculator.week(of: load, calendar: calendar, now: now)
        }
        return slots.map { ref in
            let totals = LoadTotals.of(grouped[ref] ?? [])
            return WeeklyPoint(
                week: ref,
                label: formatter.label(for: ref),
                gross: GoalMoneyMath.roundMoney(totals.totalRate),
                miles: totals.totalMiles,
                loadCount: totals.loadCount
            )
        }
    }

    /// A selected set of weeks counts the reporting week, so a Saturday pickup that delivers
    /// Monday sits in the same week as the journal. Date bounds remain the fallback.
    private func loadsInWindow(
        _ loads: [LoadSummary],
        slots: [WeekRef]?,
        bounds: AnalyticsDateBounds,
        calendar: TruckingWeek
    ) -> [LoadSummary] {
        guard let slots else {
            return loads.filter { contains($0.chartDate, bounds: bounds, calendar: calendar) }
        }
        let allowed = Set(slots)
        return loads.filter { load in
            if let week = load.reportingWeek {
                return allowed.contains(week)
            }
            return contains(load.chartDate, bounds: bounds, calendar: calendar)
        }
    }

    private func contains(_ date: Date?, bounds: AnalyticsDateBounds, calendar: TruckingWeek) -> Bool {
        if bounds.minDate.isEmpty && bounds.maxDate.isEmpty { return true }
        guard let date else { return false }
        if let start = AnalyticsWindow.date(from: bounds.minDate, calendar: calendar), date < start {
            return false
        }
        if let endDay = AnalyticsWindow.date(from: bounds.maxDate, calendar: calendar),
           let end = calendar.calendar.date(byAdding: .day, value: 1, to: endDay),
           date >= end {
            return false
        }
        return true
    }

    private func allTimeWeekCount(summaries: [LoadSummary], calendar: TruckingWeek, now: Date) -> Int {
        let current = calendar.currentWeek(now: now)
        guard let earliest = summaries.compactMap(\.chartDate).min() else { return 12 }
        var cursor = current
        var count = 1
        let start = calendar.week(for: earliest)
        while cursor > start, count < 260 {
            cursor = calendar.shift(cursor, by: -1)
            count += 1
        }
        return count
    }
}

struct AnalyticsPage: Equatable {
    var summary: AnalyticsSummary
    var finance: PeriodFinance
    var routes: [RouteStat]
    var daily: [WeekdayGross]
    var weeks: [WeeklyPoint]
    var bounds: AnalyticsDateBounds
}
