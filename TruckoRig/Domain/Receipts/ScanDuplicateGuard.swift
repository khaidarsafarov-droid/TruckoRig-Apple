import Foundation

/// A saved entry the guard compares a fresh scan against: business day `yyyy-MM-dd` and amount in cents.
public struct SavedAmount: Equatable, Sendable {
    public var id: String
    public var date: String
    public var totalCents: Int64

    public init(id: String, date: String, totalCents: Int64) {
        self.id = id
        self.date = date
        self.totalCents = totalCents
    }
}

/// Warns before the same receipt is saved twice (photo taken again, the PDF shared from Telegram after the
/// camera scan). Same rule as Android `ScanDuplicateGuard`: the exact amount on the same day, or one day apart
/// because a receipt printed after midnight is often logged on the day before.
public enum ScanDuplicateGuard {
    private static let maxDayGap = 1

    public static func find(date: String?, totalCents: Int64?, saved: [SavedAmount]) -> SavedAmount? {
        guard let day = dayNumber(date), let totalCents, totalCents > 0 else { return nil }
        return saved
            .filter { $0.totalCents == totalCents }
            .compactMap { entry in dayNumber(entry.date).map { (entry, abs($0 - day)) } }
            .filter { $0.1 <= maxDayGap }
            .min { $0.1 < $1.1 }?
            .0
    }

    private static func dayNumber(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let parts = raw.prefix(10).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let dayOfMonth = Int(parts[2]),
              let day = ParserDay(year: year, month: month, day: dayOfMonth),
              let date = day.date(timeZone: utc, hour: 12) else { return nil }
        return Int(date.timeIntervalSince1970 / 86_400)
    }

    private static let utc = TimeZone(identifier: "UTC") ?? .current
}
