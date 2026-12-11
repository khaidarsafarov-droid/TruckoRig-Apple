import Foundation

/// Manual per-diem calendar edits on top of load-derived on-duty days.
public struct PerDiemOverrideSnapshot: Equatable, Sendable {
    public var included: Set<String>
    public var excluded: Set<String>

    public init(included: Set<String> = [], excluded: Set<String> = []) {
        self.included = included
        self.excluded = excluded
    }
}

public enum PerDiemOverrideMutation: Equatable, Sendable {
    case upsertIncluded
    case upsertExcluded
    case delete
}

public enum PerDiemDayOverrides {
    public static func apply(autoDates: Set<String>, snapshot: PerDiemOverrideSnapshot) -> Set<String> {
        autoDates.subtracting(snapshot.excluded).union(snapshot.included)
    }

    public static func mutationForToggle(
        isoDate: String,
        autoDates: Set<String>,
        effectiveDates: Set<String>
    ) -> PerDiemOverrideMutation {
        let on = effectiveDates.contains(isoDate)
        let auto = autoDates.contains(isoDate)
        switch (on, auto) {
        case (true, true): return .upsertExcluded
        case (true, false): return .delete
        case (false, true): return .delete
        case (false, false): return .upsertIncluded
        }
    }
}

/// IRS-style trucker per-diem estimate. Days are the same on-road windows as the weekly goal
/// (see `TaxEngine.perDiemDays`): every load that overlaps the year counts, whatever week-year its
/// paycheck belongs to.
///
/// Rate is per DATE (`TaxEngine.perDiemRateCents`): $69 before Oct 1 2024, $80 from then
/// (Notices 2023-68, 2024-68). DOT hours-of-service drivers deduct 80% of it. Same as Android
/// `PerDiemCalculator`.
public enum PerDiemCalculator {
    /// One load's on-duty interval: pickup (or filing day) through actual finish, else last delivery.
    public static func dutyInterval(_ load: LoadSummary, zone: TimeZone) -> TaxEngine.DutyInterval? {
        guard let pickup = load.firstPickupAt ?? load.filedOn else { return nil }
        let start = FinanceDate.of(date: pickup, zone: zone)
        let end = (load.actualFinishAt ?? load.lastDeliveryAt).map { FinanceDate.of(date: $0, zone: zone) } ?? start
        return TaxEngine.DutyInterval(start: start, end: end)
    }

    /// Unique `yyyy-MM-dd` dates covered by `loads` that fall in `year`. Pass ALL loads: the
    /// year filter is the date overlap, never the reporting week-year.
    public static func uniqueOnDutyDates(
        loads: [LoadSummary],
        year: Int,
        today: Date,
        calendar: Calendar
    ) -> Set<String> {
        let zone = calendar.timeZone
        let intervals = loads.compactMap { dutyInterval($0, zone: zone) }
        let days = TaxEngine.perDiemDays(intervals, year: year, today: FinanceDate.of(date: today, zone: zone))
        return Set(days.map(\.iso))
    }

    public static func dayCount(loads: [LoadSummary], year: Int, today: Date, calendar: Calendar) -> Int {
        uniqueOnDutyDates(loads: loads, year: year, today: today, calendar: calendar).count
    }

    /// Full IRS rate (cents) for one `yyyy-MM-dd` date; today's rate when the text is not a date.
    public static func rateCents(_ isoDate: String) -> Int64 {
        TaxEngine.perDiemRateCents(FinanceDate(iso: isoDate) ?? FinanceDate.of(date: Date()))
    }

    /// Deductible (80%) cents for one `yyyy-MM-dd` date.
    public static func deductibleCents(_ isoDate: String) -> Int64 {
        TaxEngine.perDiemDeductibleCents(FinanceDate(iso: isoDate) ?? FinanceDate.of(date: Date()))
    }

    public static func totals<S: Sequence>(_ isoDates: S) -> TaxEngine.PerDiemTotals where S.Element == String {
        TaxEngine.perDiemTotals(isoDates.compactMap { FinanceDate(iso: $0) })
    }
}

/// What the driver can include in the accountant workbook.
public enum AccountantExportSection: String, CaseIterable, Sendable {
    case loads
    case diesel
    case perDiem
    case maintenance
    case expenses
    case all

    public static func resolve(_ sections: Set<AccountantExportSection>) -> Set<AccountantExportSection> {
        if sections.contains(.all) || sections.isEmpty {
            return [.loads, .diesel, .perDiem, .maintenance, .expenses]
        }
        return sections.subtracting([.all])
    }
}

public enum AccountantExport {
    public static func isEmpty(sections: Set<AccountantExportSection>, counts: [AccountantExportSection: Int]) -> Bool {
        let resolved = AccountantExportSection.resolve(sections)
        return resolved.allSatisfy { (counts[$0] ?? 0) == 0 }
    }
}
