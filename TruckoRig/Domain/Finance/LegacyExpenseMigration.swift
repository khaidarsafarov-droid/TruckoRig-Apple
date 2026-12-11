import Foundation

/// GRDB `v12_expenses_reports` backfill rules (Android `MIGRATION_48_49` uses the same ones).
public enum LegacyExpenseMigration {
    /// Calendar date of a stored instant in the device zone at upgrade time.
    public static func localDate(epochMillis: Int64, zone: TimeZone) -> String {
        FinanceDate.of(epochMillis: epochMillis, zone: zone).iso
    }

    /// Same, for the seconds-since-1970 Doubles GRDB stored for `date` and `updatedAt`.
    public static func localDate(epochSeconds: Double, zone: TimeZone) -> String {
        FinanceDate.of(date: Date(timeIntervalSince1970: epochSeconds), zone: zone).iso
    }

    /// Double dollars -> Int64 cents, half away from zero.
    public static func cents(fromDollars dollars: Double) -> Int64 {
        FinanceMetrics.cents(fromDollars: dollars)
    }
}

/// A fuel fill's date fields. `fillDate` is set from the picker; `addedAt` is an immutable stamp.
///
/// Editing the amount never changes either. Only an explicit new fill date changes `fillDate`.
public struct DieselFillRecord: Equatable, Sendable {
    public var fillDate: FinanceDate
    public let addedAtMillis: Int64
    public var totalCents: Int64

    public init(fillDate: FinanceDate, addedAtMillis: Int64, totalCents: Int64) {
        self.fillDate = fillDate
        self.addedAtMillis = addedAtMillis
        self.totalCents = totalCents
    }

    public func edited(totalCents: Int64, fillDate: FinanceDate?) -> DieselFillRecord {
        DieselFillRecord(fillDate: fillDate ?? self.fillDate, addedAtMillis: addedAtMillis, totalCents: totalCents)
    }
}
