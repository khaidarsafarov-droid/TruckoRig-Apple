import Foundation

/// Picker periods for My numbers and Other expenses (vector `period_windows`).
public enum FinancePeriodKind: String, CaseIterable, Sendable {
    case week
    case twelveWeeks = "12wk"
    case month
    case quarter
    case ytd
    case all
}

/// Inclusive `[start, end]` business-date window.
public struct FinanceWindow: Equatable, Hashable, Sendable {
    public var start: FinanceDate
    public var end: FinanceDate

    public init(start: FinanceDate, end: FinanceDate) {
        self.start = start
        self.end = end
    }

    public func contains(_ date: FinanceDate) -> Bool { start <= date && date <= end }
    public var dayCount: Int { end.dayNumber - start.dayNumber + 1 }
}

/// One chart bucket: the week (from the loads week-start) clipped to the period.
public struct FinanceBucket: Equatable, Hashable, Sendable {
    public var weekStart: FinanceDate
    public var weekEnd: FinanceDate
    public var from: FinanceDate
    public var to: FinanceDate

    public var window: FinanceWindow { FinanceWindow(start: from, end: to) }
}

/// Additive totals for one window. All money is cents.
public struct FinanceTotals: Equatable, Sendable {
    public var loadCount = 0
    public var grossCents: Int64 = 0
    public var penaltiesCents: Int64 = 0
    public var miles: Double = 0
    public var fuelCents: Int64 = 0
    /// Out-of-pocket other expenses (`reimbStatus == none`) only.
    public var otherExpensesCents: Int64 = 0
    public var pendingExcludedCents: Int64 = 0
    public var reimbursedExcludedCents: Int64 = 0
    public var maintenanceCents: Int64 = 0
    public var paychecksNetCents: Int64 = 0
    public var paychecksGrossCents: Int64 = 0
    public var paycheckCount = 0
    /// True when the window holds any fuel, expense (any status) or maintenance record.
    public var hasCostRecords = false

    public init() {}

    /// Est. Operating Net = gross - penalties - fuel - out-of-pocket expenses - maintenance.
    public var estOperatingNetCents: Int64 {
        grossCents - penaltiesCents - fuelCents - otherExpensesCents - maintenanceCents
    }

    /// Penalties + fuel + out-of-pocket + maintenance.
    public var operatingCostsCents: Int64 {
        penaltiesCents + fuelCents + otherExpensesCents + maintenanceCents
    }
}

public struct FinanceKpis: Equatable, Sendable {
    public var mpgTenths: Int64?
    public var fuelPerMileCents: Int64?
    public var grossPerMileCents: Int64?
    public var costPerMileCents: Int64?
    public var netPerMileCents: Int64?
    public var avgPerLoadCents: Int64?
    public var bestBucketGrossCents: Int64?
    public var bestBucket: FinanceBucket?
    public var operatingCostsCents: Int64
    /// Some fills in the window have no gallons and MPG is hidden because of it.
    public var someFillsMissingGallons: Bool
}

/// Per-mile color band: < $2.00 coral, $2.00-$2.50 gold, > $2.50 mint.
public enum PerMileBand: Equatable, Sendable {
    case low, mid, high

    public init(cents: Int64) {
        if cents < 200 { self = .low } else if cents <= 250 { self = .mid } else { self = .high }
    }
}

public enum GoalBasis: String, CaseIterable, Sendable {
    case gross
    case afterDiesel
    case afterAllCosts

    /// Unknown saved mode = Gross.
    public init(saved: String?) {
        self = saved.flatMap(GoalBasis.init(rawValue:)) ?? .gross
    }
}

public struct TaxDeductionTotals: Equatable, Sendable {
    public var dieselCents: Int64
    public var miscCents: Int64
    public var maintenanceCents: Int64
}

public struct ExpenseSummary: Equatable, Sendable {
    public var myCostCents: Int64
    public var pendingCents: Int64
    public var reimbursedCents: Int64
    public var totalLoggedCents: Int64
    public var entryCount: Int
    public var byCategoryAllStatusesCents: [ExpenseCategory: Int64]
}

/// The one finance engine for both platforms (Android `domain/finance/FinanceMetrics`).
///
/// Every net surface (My numbers, Period report, Home, widget, Goal, Tax) reads from here so the
/// numbers agree. `finance_test_vectors.json` pins the rules.
public enum FinanceMetrics {

    // MARK: - Rounding

    /// Integer `a / b`, nearest, ties away from zero.
    public static func divHalfAway(_ numerator: Int64, _ denominator: Int64) -> Int64 {
        precondition(denominator != 0)
        let negative = (numerator < 0) != (denominator < 0)
        let lhs = numerator.magnitude
        let rhs = denominator.magnitude
        let value = Int64((2 * lhs + rhs) / (2 * rhs))
        return negative ? -value : value
    }

    /// Cents per mile, half away from zero. `nil` when miles <= 0.
    public static func perMileCents(_ cents: Int64, miles: Double) -> Int64? {
        guard miles > 0, miles.isFinite else { return nil }
        let milliMiles = Int64((miles * 1000).rounded(.toNearestOrAwayFromZero))
        guard milliMiles > 0 else { return nil }
        return divHalfAway(cents * 1000, milliMiles)
    }

    /// Legacy Double dollars -> cents, half away from zero.
    public static func cents(fromDollars dollars: Double) -> Int64 {
        MoneyCents.fromDollars(dollars).cents
    }

    // MARK: - Windows

    public static func window(
        kind: FinancePeriodKind,
        anchor: FinanceDate,
        step: Int,
        weekStart: FinanceWeekStart,
        earliest: FinanceDate? = nil,
        latest: FinanceDate? = nil
    ) -> FinanceWindow {
        let currentWeek = weekStart.weekStart(of: anchor)
        switch kind {
        case .week:
            let start = currentWeek.adding(days: 7 * step)
            return FinanceWindow(start: start, end: start.adding(days: 6))
        case .twelveWeeks:
            let end = currentWeek.adding(days: 7 * step + 6)
            return FinanceWindow(start: end.adding(days: -83), end: end)
        case .month:
            let start = anchor.firstOfMonth(adding: step)
            return FinanceWindow(start: start, end: start.lastOfMonth)
        case .quarter:
            let quarterMonth = (anchor.month - 1) / 3 * 3 + 1
            let quarterStart = FinanceDate(year: anchor.year, month: quarterMonth, day: 1) ?? anchor
            let start = quarterStart.firstOfMonth(adding: 3 * step)
            return FinanceWindow(start: start, end: start.firstOfMonth(adding: 2).lastOfMonth)
        case .ytd:
            let year = anchor.year + step
            let start = FinanceDate(year: year, month: 1, day: 1) ?? anchor
            if step == 0 { return FinanceWindow(start: start, end: anchor) }
            return FinanceWindow(start: start, end: FinanceDate(year: year, month: 12, day: 31) ?? anchor)
        case .all:
            return FinanceWindow(start: earliest ?? anchor, end: max(anchor, latest ?? anchor))
        }
    }

    /// The window before `window` of the same kind; `nil` for All.
    public static func prior(kind: FinancePeriodKind, of window: FinanceWindow) -> FinanceWindow? {
        switch kind {
        case .all:
            return nil
        case .week, .twelveWeeks:
            let length = window.dayCount
            return FinanceWindow(start: window.start.adding(days: -length), end: window.start.adding(days: -1))
        case .month:
            let start = window.start.firstOfMonth(adding: -1)
            return FinanceWindow(start: start, end: start.lastOfMonth)
        case .quarter:
            let start = window.start.firstOfMonth(adding: -3)
            return FinanceWindow(start: start, end: start.firstOfMonth(adding: 2).lastOfMonth)
        case .ytd:
            let year = window.start.year - 1
            let end = FinanceDate(year: year, month: window.end.month, day: window.end.day)
                ?? FinanceDate(year: year, month: window.end.month, day: 28)
            guard let start = FinanceDate(year: year, month: 1, day: 1), let end else { return nil }
            return FinanceWindow(start: start, end: end)
        }
    }

    /// Weeks clipped to `[start, end]`. Every day is in exactly one bucket.
    public static func weekBuckets(_ window: FinanceWindow, weekStart: FinanceWeekStart) -> [FinanceBucket] {
        var buckets: [FinanceBucket] = []
        var cursor = weekStart.weekStart(of: window.start)
        while cursor <= window.end {
            let weekEnd = cursor.adding(days: 6)
            buckets.append(FinanceBucket(
                weekStart: cursor,
                weekEnd: weekEnd,
                from: max(cursor, window.start),
                to: min(weekEnd, window.end)
            ))
            cursor = cursor.adding(days: 7)
        }
        return buckets
    }

    /// One bucket per day.
    public static func dayBuckets(_ window: FinanceWindow) -> [FinanceBucket] {
        (0..<max(0, window.dayCount)).map { offset in
            let day = window.start.adding(days: offset)
            return FinanceBucket(weekStart: day, weekEnd: day, from: day, to: day)
        }
    }

    /// One bucket per calendar month, clipped to the window.
    public static func monthBuckets(_ window: FinanceWindow) -> [FinanceBucket] {
        var buckets: [FinanceBucket] = []
        var cursor = window.start.firstOfMonth()
        while cursor <= window.end {
            let last = cursor.lastOfMonth
            buckets.append(FinanceBucket(
                weekStart: cursor, weekEnd: last, from: max(cursor, window.start), to: min(last, window.end)
            ))
            cursor = cursor.firstOfMonth(adding: 1)
        }
        return buckets
    }

    /// Chart buckets for a picker period: Week = days, All = months, else weeks.
    public static func chartBuckets(
        kind: FinancePeriodKind,
        window: FinanceWindow,
        weekStart: FinanceWeekStart
    ) -> [FinanceBucket] {
        switch kind {
        case .week: return dayBuckets(window)
        case .all: return monthBuckets(window)
        default: return weekBuckets(window, weekStart: weekStart)
        }
    }

    // MARK: - Totals

    public static func totals(_ records: FinanceRecords, _ window: FinanceWindow) -> FinanceTotals {
        var result = FinanceTotals()
        for load in records.loads where window.contains(load.businessDate) {
            result.loadCount += 1
            result.grossCents += load.rateCents
            result.penaltiesCents += load.penaltiesCents
            result.miles += load.miles
        }
        for fill in records.fuel where window.contains(fill.fillDate) {
            result.fuelCents += fill.totalCents
            result.hasCostRecords = true
        }
        for expense in records.expenses where window.contains(expense.date) {
            result.hasCostRecords = true
            switch expense.reimbStatus {
            case .none: result.otherExpensesCents += expense.amountCents
            case .pending: result.pendingExcludedCents += expense.amountCents
            case .reimbursed: result.reimbursedExcludedCents += expense.amountCents
            }
        }
        for entry in records.maintenance where window.contains(entry.serviceDate) {
            result.maintenanceCents += entry.amountCents
            result.hasCostRecords = true
        }
        for paycheck in records.paychecks where window.contains(paycheck.weekEndDate) {
            result.paycheckCount += 1
            result.paychecksNetCents += paycheck.netCents
            result.paychecksGrossCents += paycheck.grossCents ?? 0
        }
        return result
    }

    public static func loads(in records: FinanceRecords, _ window: FinanceWindow) -> [FinanceLoad] {
        records.loads.filter { window.contains($0.businessDate) }
    }

    /// Gross per bucket, from the SAME bucket list that labels the chart.
    public static func grossByBucket(_ records: FinanceRecords, buckets: [FinanceBucket]) -> [Int64] {
        buckets.map { bucket in loads(in: records, bucket.window).reduce(0) { $0 + $1.rateCents } }
    }

    public static func netByBucket(_ records: FinanceRecords, buckets: [FinanceBucket]) -> [Int64] {
        buckets.map { totals(records, $0.window).estOperatingNetCents }
    }

    // MARK: - KPIs

    public static func kpis(
        _ records: FinanceRecords,
        _ window: FinanceWindow,
        buckets: [FinanceBucket]
    ) -> FinanceKpis {
        let total = totals(records, window)
        let fills = records.fuel.filter { window.contains($0.fillDate) }
        let gallonFills = fills.filter { ($0.gallons ?? 0) > 0 }
        let gallons = gallonFills.reduce(0.0) { $0 + ($1.gallons ?? 0) }
        let covered = gallonFills.reduce(Int64(0)) { $0 + $1.totalCents }
        var mpg: Int64?
        if total.miles > 0, gallons > 0, total.fuelCents > 0, covered * 10 >= total.fuelCents * 9 {
            let milliMiles = Int64((total.miles * 1000).rounded(.toNearestOrAwayFromZero))
            let milliGallons = Int64((gallons * 1000).rounded(.toNearestOrAwayFromZero))
            if milliGallons > 0 { mpg = divHalfAway(milliMiles * 10, milliGallons) }
        }
        let missingGallons = !fills.isEmpty && fills.contains { ($0.gallons ?? 0) <= 0 } && mpg == nil
        let cost = total.operatingCostsCents
        let windowLoads = loads(in: records, window)
        var best: Int64?
        var bestBucket: FinanceBucket?
        if !windowLoads.isEmpty {
            for bucket in buckets {
                let gross = windowLoads.filter { bucket.window.contains($0.businessDate) }
                    .reduce(0) { $0 + $1.rateCents }
                if best == nil || gross > (best ?? 0) {
                    best = gross
                    bestBucket = bucket
                }
            }
        }
        return FinanceKpis(
            mpgTenths: mpg,
            fuelPerMileCents: perMileCents(total.fuelCents, miles: total.miles),
            grossPerMileCents: perMileCents(total.grossCents, miles: total.miles),
            costPerMileCents: perMileCents(cost, miles: total.miles),
            netPerMileCents: perMileCents(total.estOperatingNetCents, miles: total.miles),
            avgPerLoadCents: total.loadCount > 0 ? divHalfAway(total.grossCents, Int64(total.loadCount)) : nil,
            bestBucketGrossCents: best,
            bestBucket: bestBucket,
            operatingCostsCents: cost,
            someFillsMissingGallons: missingGallons
        )
    }

    /// Tenths of a percent (189 = +18.9%). `nil` when the prior net is 0.
    public static func deltaTenthsPercent(net: Int64, priorNet: Int64) -> Int64? {
        guard priorNet != 0 else { return nil }
        return divHalfAway((net - priorNet) * 1000, Int64(priorNet.magnitude))
    }

    // MARK: - Goal

    /// Earned side of the weekly goal for one week.
    public static func goalEarned(
        basis: GoalBasis,
        grossCents: Int64,
        dieselCents: Int64,
        otherExpensesCents: Int64,
        maintenanceCents: Int64,
        penaltiesCents: Int64
    ) -> Int64 {
        switch basis {
        case .gross: return grossCents
        case .afterDiesel: return grossCents - dieselCents
        case .afterAllCosts:
            return grossCents - penaltiesCents - dieselCents - otherExpensesCents - maintenanceCents
        }
    }

    /// Break-even threshold: gross mode = fixed + diesel; the two net modes = fixed.
    public static func breakevenThreshold(basis: GoalBasis, fixedCostsCents: Int64, dieselCents: Int64) -> Int64 {
        basis == .gross ? fixedCostsCents + dieselCents : fixedCostsCents
    }

    // MARK: - Tax

    /// Deductions for a calendar year, by each record's own date. Misc: status `none` only.
    public static func taxDeductions(_ records: FinanceRecords, year: Int) -> TaxDeductionTotals {
        TaxDeductionTotals(
            dieselCents: records.fuel.filter { $0.fillDate.year == year }.reduce(0) { $0 + $1.totalCents },
            miscCents: records.expenses.filter { $0.date.year == year && $0.reimbStatus.isOutOfPocket }
                .reduce(0) { $0 + $1.amountCents },
            maintenanceCents: records.maintenance.filter { $0.serviceDate.year == year }
                .reduce(0) { $0 + $1.amountCents }
        )
    }

    // MARK: - Other expenses

    public static func expenseSummary(_ expenses: [FinanceExpense], _ window: FinanceWindow?) -> ExpenseSummary {
        let rows = expenses.filter { window?.contains($0.date) ?? true }
        var byCategory: [ExpenseCategory: Int64] = [:]
        var mine: Int64 = 0
        var pending: Int64 = 0
        var reimbursed: Int64 = 0
        for row in rows {
            byCategory[row.category, default: 0] += row.amountCents
            switch row.reimbStatus {
            case .none: mine += row.amountCents
            case .pending: pending += row.amountCents
            case .reimbursed: reimbursed += row.amountCents
            }
        }
        return ExpenseSummary(
            myCostCents: mine,
            pendingCents: pending,
            reimbursedCents: reimbursed,
            totalLoggedCents: mine + pending + reimbursed,
            entryCount: rows.count,
            byCategoryAllStatusesCents: byCategory
        )
    }
}
