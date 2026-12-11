import Foundation

/// One paycheck as the ledger math sees it. The app maps its `Paycheck` rows onto this.
public struct PaycheckFigures: Equatable, Sendable {
    public var id: String
    /// Pay week. Kept as stored, not recomputed from `depositDate`.
    public var week: WeekRef
    /// The day the money arrived.
    public var depositDate: Date
    public var net: Double
    public var gross: Double?
    public var deductions: Double?
    public var miles: Double?
    public var settlementDate: Date?
    public var company: String?
    public var driverName: String?
    public var notes: String?
    public var sourceFileName: String?

    public init(
        id: String,
        week: WeekRef,
        depositDate: Date,
        net: Double,
        gross: Double? = nil,
        deductions: Double? = nil,
        miles: Double? = nil,
        settlementDate: Date? = nil,
        company: String? = nil,
        driverName: String? = nil,
        notes: String? = nil,
        sourceFileName: String? = nil
    ) {
        self.id = id
        self.week = week
        self.depositDate = depositDate
        self.net = net
        self.gross = gross
        self.deductions = deductions
        self.miles = miles
        self.settlementDate = settlementDate
        self.company = company
        self.driverName = driverName
        self.notes = notes
        self.sourceFileName = sourceFileName
    }
}

/// Period tabs on the paycheck screen. The same five on Android.
public enum PaycheckPeriod: String, CaseIterable, Sendable {
    case ytd
    case month
    case quarter
    case week
    case all
}

/// Totals for the hero card.
public struct PaycheckSummary: Equatable, Sendable {
    public var count: Int
    public var net: Double
    public var gross: Double
    public var deductions: Double
    /// Miles on paychecks that print them.
    public var miles: Double
    /// Net of paychecks with miles, divided by those miles. `nil` when no paycheck has miles.
    public var netPerMile: Double?
    /// Paychecks without a gross. The tax estimate falls back to net for them.
    public var missingGross: Int

    public init(
        count: Int = 0,
        net: Double = 0,
        gross: Double = 0,
        deductions: Double = 0,
        miles: Double = 0,
        netPerMile: Double? = nil,
        missingGross: Int = 0
    ) {
        self.count = count
        self.net = net
        self.gross = gross
        self.deductions = deductions
        self.miles = miles
        self.netPerMile = netPerMile
        self.missingGross = missingGross
    }
}

/// Settlement gross against the loads logged for the same pay week.
public enum PaycheckLoadsCheck: Equatable, Sendable {
    /// No loads in that week.
    case noLoads
    /// Loads exist but the paycheck has no gross to compare.
    case noGross(loads: Int, total: Double)
    /// Within `max($25, 2 %)` of the loads total.
    case matches(loads: Int, total: Double)
    /// `difference` = paycheck gross − loads total. Negative means paid less than logged.
    case differs(loads: Int, total: Double, difference: Double)
}

/// "Off duty" weeks are stored as the week's first day, `yyyy-MM-dd`.
public enum PaycheckOffDuty {
    public static func key(for week: WeekRef, trucking: TruckingWeek) -> String? {
        guard let start = trucking.startDate(of: week) else { return nil }
        let parts = trucking.calendar.dateComponents([.year, .month, .day], from: start)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func isWeekKey(_ raw: String) -> Bool {
        let pieces = raw.split(separator: "-", omittingEmptySubsequences: false)
        guard raw.count == 10, pieces.count == 3,
              pieces[0].count == 4, pieces[1].count == 2, pieces[2].count == 2,
              let month = Int(pieces[1]), let day = Int(pieces[2]), Int(pieces[0]) != nil
        else { return false }
        return (1...12).contains(month) && (1...31).contains(day)
    }

    /// The week a stored key belongs to, whatever week-start day the file was written with.
    public static func week(forKey key: String, trucking: TruckingWeek) -> WeekRef? {
        guard isWeekKey(key) else { return nil }
        let pieces = key.split(separator: "-").compactMap { Int($0) }
        var components = DateComponents()
        components.year = pieces[0]
        components.month = pieces[1]
        components.day = pieces[2]
        components.hour = 12
        guard let date = trucking.calendar.date(from: components) else { return nil }
        return trucking.week(for: date)
    }
}

/// Pure math behind the paycheck screen, CSV export and the duplicate warning.
public enum PaycheckLedger {

    /// Tolerance for "Matches loads": the larger of $25 and 2 % of the loads total.
    public static let matchFloor: Double = 25
    public static let matchShare: Double = 0.02
    /// A missing-week scan never walks back further than this.
    public static let missingWeekLimit = 260

    // MARK: - Periods

    /// Half-open range of the selected period. `nil` for `.all`.
    ///
    /// `offset` steps back (negative) or forward from the current year, quarter, month or week.
    public static func interval(
        for period: PaycheckPeriod,
        offset: Int = 0,
        now: Date = Date(),
        trucking: TruckingWeek
    ) -> Range<Date>? {
        let calendar = trucking.calendar
        switch period {
        case .all:
            return nil
        case .week:
            let week = trucking.shift(trucking.currentWeek(now: now), by: offset)
            return trucking.dateRange(of: week)
        case .ytd:
            let year = calendar.component(.year, from: now) + offset
            guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
                  let end = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1))
            else { return nil }
            return start..<end
        case .month, .quarter:
            let months = period == .month ? 1 : 3
            let parts = calendar.dateComponents([.year, .month], from: now)
            let month = parts.month ?? 1
            let firstMonth = period == .month ? month : ((month - 1) / 3) * 3 + 1
            guard let current = calendar.date(from: DateComponents(year: parts.year, month: firstMonth, day: 1)),
                  let start = calendar.date(byAdding: .month, value: offset * months, to: current),
                  let end = calendar.date(byAdding: .month, value: months, to: start)
            else { return nil }
            return start..<end
        }
    }

    /// The pay-period end day a paycheck is bucketed by (same rule on Android).
    public static func periodDay(of week: WeekRef, trucking: TruckingWeek) -> Date? {
        trucking.endDate(of: week)
    }

    public static func filter(
        _ items: [PaycheckFigures],
        period: PaycheckPeriod,
        offset: Int = 0,
        now: Date = Date(),
        trucking: TruckingWeek
    ) -> [PaycheckFigures] {
        if period == .week {
            let week = trucking.shift(trucking.currentWeek(now: now), by: offset)
            return items.filter { $0.week == week }
        }
        guard let range = interval(for: period, offset: offset, now: now, trucking: trucking) else { return items }
        return items.filter { item in
            guard let day = periodDay(of: item.week, trucking: trucking) else { return false }
            return range.contains(day)
        }
    }

    // MARK: - Totals

    /// Stored deductions, or gross − net when only those two are known.
    public static func effectiveDeductions(_ item: PaycheckFigures) -> Double? {
        if let deductions = item.deductions { return deductions }
        guard let gross = item.gross, gross > item.net else { return nil }
        return round2(gross - item.net)
    }

    /// Net $ per paid mile. `nil` when miles are missing or zero.
    public static func netPerMile(net: Double, miles: Double?) -> Double? {
        guard let miles, miles > 0, net.isFinite else { return nil }
        return net / miles
    }

    public static func summary(_ items: [PaycheckFigures]) -> PaycheckSummary {
        var result = PaycheckSummary(count: items.count)
        var netWithMiles = 0.0
        for item in items {
            result.net += item.net
            if let gross = item.gross {
                result.gross += gross
            } else {
                result.missingGross += 1
            }
            result.deductions += effectiveDeductions(item) ?? 0
            if let miles = item.miles, miles > 0 {
                result.miles += miles
                netWithMiles += item.net
            }
        }
        result.net = round2(result.net)
        result.gross = round2(result.gross)
        result.deductions = round2(result.deductions)
        result.netPerMile = netPerMile(net: netWithMiles, miles: result.miles)
        return result
    }

    // MARK: - Missing weeks and duplicates

    /// Past pay weeks with no paycheck, newest first.
    ///
    /// Starts at the week of the first paycheck and stops before the current week. Weeks the
    /// driver marked "Off duty" are skipped. No paychecks yet means nothing is missing.
    public static func missingWeeks(
        paid: [WeekRef],
        offDuty: Set<String>,
        now: Date = Date(),
        trucking: TruckingWeek
    ) -> [WeekRef] {
        guard let first = paid.min() else { return [] }
        let current = trucking.currentWeek(now: now)
        let have = Set(paid)
        var result: [WeekRef] = []
        var week = trucking.shift(current, by: -1)
        var steps = 0
        while week >= first, steps < missingWeekLimit {
            if !have.contains(week) {
                let key = PaycheckOffDuty.key(for: week, trucking: trucking) ?? ""
                if !offDuty.contains(key) { result.append(week) }
            }
            let previous = trucking.shift(week, by: -1)
            if previous == week { break }
            week = previous
            steps += 1
        }
        return result
    }

    /// Other paychecks already saved for `week`. Non-empty means "add anyway / replace / cancel".
    public static func duplicates(
        of week: WeekRef,
        excluding id: String?,
        in items: [PaycheckFigures]
    ) -> [PaycheckFigures] {
        items.filter { $0.week == week && $0.id != id }
    }

    // MARK: - Loads check

    public static func reconcile(gross: Double?, loadsTotal: Double, loadsCount: Int) -> PaycheckLoadsCheck {
        guard loadsCount > 0 else { return .noLoads }
        let total = round2(loadsTotal)
        guard let gross, gross > 0 else { return .noGross(loads: loadsCount, total: total) }
        let difference = round2(gross - total)
        let tolerance = max(matchFloor, abs(total) * matchShare)
        if abs(difference) <= tolerance { return .matches(loads: loadsCount, total: total) }
        return .differs(loads: loadsCount, total: total, difference: difference)
    }

    // MARK: - Export

    public static let csvHeader = [
        "Pay period start", "Pay period end", "Week", "Deposit date", "Company", "Driver",
        "Gross", "Deductions", "Net", "Miles", "Net per mile", "Settlement date", "File", "Notes",
    ]

    /// Accountant CSV, oldest week first, with a totals row. Comma separated, RFC 4180 quoting.
    public static func csv(_ items: [PaycheckFigures], trucking: TruckingWeek) -> String {
        let rows = items.sorted { lhs, rhs in
            lhs.week == rhs.week ? lhs.depositDate < rhs.depositDate : lhs.week < rhs.week
        }
        var lines = [csvHeader.map(csvField).joined(separator: ",")]
        for item in rows {
            let start = trucking.startDate(of: item.week)
            let end = trucking.endDate(of: item.week)
            let fields: [String] = [
                start.map { day($0, trucking) } ?? "",
                end.map { day($0, trucking) } ?? "",
                "\(item.year)-W\(String(format: "%02d", item.week.weekNumber))",
                day(item.depositDate, trucking),
                item.company ?? "",
                item.driverName ?? "",
                item.gross.map(money) ?? "",
                effectiveDeductions(item).map(money) ?? "",
                money(item.net),
                item.miles.map(milesText) ?? "",
                netPerMile(net: item.net, miles: item.miles).map(money) ?? "",
                item.settlementDate.map { day($0, trucking) } ?? "",
                item.sourceFileName.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "",
                item.notes ?? "",
            ]
            lines.append(fields.map(csvField).joined(separator: ","))
        }
        let total = summary(rows)
        let totals: [String] = [
            "Total", "", "\(total.count)", "", "", "",
            money(total.gross), money(total.deductions), money(total.net),
            total.miles > 0 ? milesText(total.miles) : "",
            total.netPerMile.map(money) ?? "", "", "", "",
        ]
        lines.append(totals.map(csvField).joined(separator: ","))
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    static func csvField(_ raw: String) -> String {
        // A leading = + - @ would run as a formula in a spreadsheet.
        var value = raw
        if let first = value.first, "=+-@".contains(first), Double(value) == nil { value = "'" + value }
        guard value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") else {
            return value
        }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func money(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private static func milesText(_ value: Double) -> String {
        if value.rounded() == value { return String(Int(value)) }
        return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private static func day(_ date: Date, _ trucking: TruckingWeek) -> String {
        let parts = trucking.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func round2(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }
}

private extension PaycheckFigures {
    var year: Int { week.year }
}

/// `yyyy-MM-dd` from the statement parser → a calendar day (noon, so a time-zone shift keeps the day).
public enum PaycheckDates {
    public static func day(fromISO iso: String, calendar: Calendar = .current) -> Date? {
        let pieces = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard pieces.count == 3, (1...12).contains(pieces[1]), (1...31).contains(pieces[2]) else { return nil }
        var components = DateComponents()
        components.year = pieces[0]
        components.month = pieces[1]
        components.day = pieces[2]
        components.hour = 12
        return calendar.date(from: components)
    }

    /// Noon on the last day of `week`: the default pay date when adding a missing week.
    public static func defaultPayDate(for week: WeekRef, trucking: TruckingWeek) -> Date? {
        guard let end = trucking.endDate(of: week) else { return nil }
        return trucking.calendar.date(byAdding: .hour, value: 12, to: end)
    }
}
