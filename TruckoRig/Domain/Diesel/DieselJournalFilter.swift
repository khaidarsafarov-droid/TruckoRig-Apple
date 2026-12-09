import Foundation

/// One diesel row the journal can slice by week or calendar day.
public struct DieselJournalRow: Equatable, Sendable {
    public var id: String
    public var recordedAt: Date
    public var sourceFileName: String?

    public init(id: String, recordedAt: Date, sourceFileName: String? = nil) {
        self.id = id
        self.recordedAt = recordedAt
        self.sourceFileName = sourceFileName
    }
}

/// Week and calendar-day slices of diesel fills.
///
/// Each fill stays on the week of its own date. A spreadsheet that crosses Saturday night
/// must not pull Monday's row back onto the first date in the file.
public enum DieselJournalFilter {

    public static func reportingWeek(
        of row: DieselJournalRow,
        among rows: [DieselJournalRow],
        week: TruckingWeek
    ) -> WeekRef {
        _ = rows
        return week.week(for: row.recordedAt)
    }

    public static func forWeek(
        _ rows: [DieselJournalRow],
        weekNumber: Int,
        year: Int,
        week: TruckingWeek
    ) -> [DieselJournalRow] {
        rows.filter { row in
            let ref = reportingWeek(of: row, among: rows, week: week)
            return ref.weekNumber == weekNumber && ref.year == year
        }
        .sorted { $0.recordedAt > $1.recordedAt }
    }

    /// Ids already stored for this spreadsheet week. Open In and the in-app picker share this
    /// so a second file can replace the week instead of appending a copy of every fill.
    public static func existingIDs(
        _ rows: [DieselJournalRow],
        weekNumber: Int,
        year: Int,
        week: TruckingWeek
    ) -> Set<String> {
        Set(forWeek(rows, weekNumber: weekNumber, year: year, week: week).map(\.id))
    }

    public static func forDate(_ rows: [DieselJournalRow], iso: String, week: TruckingWeek) -> [DieselJournalRow] {
        rows.filter { isoDay($0.recordedAt, week: week) == iso }
            .sorted { $0.recordedAt > $1.recordedAt }
    }

    static func isoDay(_ date: Date, week: TruckingWeek) -> String {
        let parts = week.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
