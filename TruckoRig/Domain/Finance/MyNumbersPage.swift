import Foundation

/// One weekday on the My numbers weekday chart, by delivery (business) date.
public struct FinanceWeekdayStat: Equatable, Sendable, Identifiable {
    /// ISO weekday, 1 = Monday ... 7 = Sunday.
    public var isoWeekday: Int
    public var totalCents: Int64
    public var loadCount: Int
    /// Distinct dates with at least one load on this weekday.
    public var activeDays: Int

    public var id: Int { isoWeekday }

    /// Average per active day; 0 with no active day.
    public var avgPerActiveDayCents: Int64 {
        activeDays > 0 ? FinanceMetrics.divHalfAway(totalCents, Int64(activeDays)) : 0
    }
}

/// Everything the My numbers screen shows for one period, from the shared engine.
public struct MyNumbersPage: Equatable, Sendable {
    public var kind: FinancePeriodKind
    public var window: FinanceWindow
    public var prior: FinanceWindow?
    public var totals: FinanceTotals
    public var priorTotals: FinanceTotals?
    public var kpis: FinanceKpis
    public var buckets: [FinanceBucket]
    public var grossByBucket: [Int64]
    public var netByBucket: [Int64]
    public var weekdays: [FinanceWeekdayStat]
    /// Any load, fuel fill or paycheck at all (not just in this window).
    public var hasAnyData: Bool

    /// "vs prior +x.x%" on the net: hidden for All, with no cost records, or a prior net of 0.
    public var deltaTenthsPercent: Int64? {
        guard kind != .all, totals.hasCostRecords, let priorTotals else { return nil }
        return FinanceMetrics.deltaTenthsPercent(
            net: totals.estOperatingNetCents,
            priorNet: priorTotals.estOperatingNetCents
        )
    }

    public static func build(
        _ records: FinanceRecords,
        kind: FinancePeriodKind,
        anchor: FinanceDate,
        step: Int,
        weekStart: FinanceWeekStart
    ) -> MyNumbersPage {
        let window = FinanceMetrics.window(
            kind: kind,
            anchor: anchor,
            step: step,
            weekStart: weekStart,
            earliest: records.earliestDate,
            latest: records.latestDate
        )
        let prior = FinanceMetrics.prior(kind: kind, of: window)
        let buckets = FinanceMetrics.chartBuckets(kind: kind, window: window, weekStart: weekStart)
        return MyNumbersPage(
            kind: kind,
            window: window,
            prior: prior,
            totals: FinanceMetrics.totals(records, window),
            priorTotals: prior.map { FinanceMetrics.totals(records, $0) },
            kpis: FinanceMetrics.kpis(records, window, buckets: buckets),
            buckets: buckets,
            grossByBucket: FinanceMetrics.grossByBucket(records, buckets: buckets),
            netByBucket: FinanceMetrics.netByBucket(records, buckets: buckets),
            weekdays: weekdayStats(records, window),
            hasAnyData: !records.loads.isEmpty || !records.fuel.isEmpty || !records.paychecks.isEmpty
        )
    }

    /// Monday-first weekday totals by business date.
    public static func weekdayStats(_ records: FinanceRecords, _ window: FinanceWindow) -> [FinanceWeekdayStat] {
        var stats = (1...7).map { FinanceWeekdayStat(isoWeekday: $0, totalCents: 0, loadCount: 0, activeDays: 0) }
        var days: [Int: Set<FinanceDate>] = [:]
        for load in FinanceMetrics.loads(in: records, window) {
            let index = load.businessDate.isoWeekday - 1
            stats[index].totalCents += load.rateCents
            stats[index].loadCount += 1
            days[index, default: []].insert(load.businessDate)
        }
        for (index, set) in days { stats[index].activeDays = set.count }
        return stats
    }

    /// Years with any finance record, newest first (the stepper's year picker).
    public static func yearsWithData(_ records: FinanceRecords, today: FinanceDate) -> [Int] {
        guard let first = records.earliestDate else { return [today.year] }
        let last = max(today.year, records.latestDate?.year ?? today.year)
        return Array((first.year...last).reversed())
    }
}

/// Net lines and KPIs for the My numbers txt/CSV export. Labels come in localized.
public enum MyNumbersExportLines {
    public struct Labels: Sendable {
        public var section: String
        public var net: String
        public var gross: String
        public var fuel: String
        public var other: String
        public var maintenance: String
        public var penalties: String
        public var netPerMile: String
        public var costPerMile: String
        public var fuelPerMile: String
        public var mpg: String
        public var paychecks: String
        public var noCosts: String

        public init(
            section: String, net: String, gross: String, fuel: String, other: String, maintenance: String,
            penalties: String, netPerMile: String, costPerMile: String, fuelPerMile: String, mpg: String,
            paychecks: String, noCosts: String
        ) {
            self.section = section
            self.net = net
            self.gross = gross
            self.fuel = fuel
            self.other = other
            self.maintenance = maintenance
            self.penalties = penalties
            self.netPerMile = netPerMile
            self.costPerMile = costPerMile
            self.fuelPerMile = fuelPerMile
            self.mpg = mpg
            self.paychecks = paychecks
            self.noCosts = noCosts
        }
    }

    /// `(label, value)` pairs: money as plain `1234.56`, per-mile in dollars, MPG with one decimal.
    public static func rows(_ page: MyNumbersPage, labels: Labels) -> [(String, String)] {
        let totals = page.totals
        func money(_ cents: Int64) -> String { MoneyCents(cents: cents).formatPlain() }
        func optional(_ cents: Int64?) -> String { cents.map(money) ?? "—" }
        var rows: [(String, String)] = []
        if totals.hasCostRecords {
            rows.append((labels.net, money(totals.estOperatingNetCents)))
        } else {
            rows.append((labels.net, labels.noCosts))
        }
        rows.append((labels.gross, money(totals.grossCents)))
        rows.append((labels.fuel, money(totals.fuelCents)))
        rows.append((labels.other, money(totals.otherExpensesCents)))
        rows.append((labels.maintenance, money(totals.maintenanceCents)))
        rows.append((labels.penalties, money(totals.penaltiesCents)))
        if totals.hasCostRecords {
            rows.append((labels.netPerMile, optional(page.kpis.netPerMileCents)))
        }
        rows.append((labels.costPerMile, optional(page.kpis.costPerMileCents)))
        rows.append((labels.fuelPerMile, optional(page.kpis.fuelPerMileCents)))
        rows.append((labels.mpg, page.kpis.mpgTenths.map { "\($0 / 10).\($0 % 10)" } ?? "—"))
        rows.append((labels.paychecks, money(totals.paychecksNetCents)))
        return rows
    }

    public static func text(_ page: MyNumbersPage, labels: Labels) -> String {
        ([labels.section] + rows(page, labels: labels).map { "\($0.0): \($0.1)" }).joined(separator: "\n")
    }

    public static func csv(_ page: MyNumbersPage, labels: Labels) -> String {
        let lines = rows(page, labels: labels).map {
            ExpenseRecordRules.csvField($0.0) + "," + ExpenseRecordRules.csvField($0.1)
        }
        return ([ExpenseRecordRules.csvField(labels.section)] + lines).joined(separator: "\n")
    }
}
