import Foundation

/// Gallery search, selection, and empty-state rules shared by the Photos and Scans tabs (same as Android Gallery).
public enum GalleryRules {

    /// Case- and accent-insensitive match of every word in `query` against the joined fields
    /// (Trip ID, route, file name, place line or scan text and category). An empty query matches everything.
    public static func matches(query: String, fields: [String?]) -> Bool {
        let words = query
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !words.isEmpty else { return true }
        let hay = fields.compactMap { $0 }.joined(separator: " ")
        return words.allSatisfy { word in
            hay.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    /// Which empty state the library shows.
    public enum EmptyKind: Equatable, Sendable {
        /// There are files to show.
        case hasItems
        /// Nothing captured yet on this tab: offer camera, scanner, and import.
        case nothingYet
        /// Files exist, but the search or a filter hides all of them: offer Clear filters.
        case noMatches
    }

    public static func emptyKind(totalCount: Int, visibleCount: Int) -> EmptyKind {
        if visibleCount > 0 { return .hasItems }
        return totalCount == 0 ? .nothingYet : .noMatches
    }

    /// Select all when not everything is selected; otherwise clear.
    public static func toggleAll<ID: Hashable>(selected: Set<ID>, all: [ID]) -> Set<ID> {
        let everything = Set(all)
        return everything.isSubset(of: selected) && !everything.isEmpty ? [] : everything
    }

    /// Drops selected ids that are no longer on screen (after a delete or a move).
    public static func prune<ID: Hashable>(selected: Set<ID>, visible: [ID]) -> Set<ID> {
        selected.intersection(visible)
    }

    // MARK: Sort inside a load

    public enum Sort: String, CaseIterable, Sendable {
        case newest
        case oldest
    }

    /// Newest first or oldest first. Ties keep their input order.
    public static func sorted<T>(_ items: [T], by sort: Sort, date: (T) -> Date) -> [T] {
        let indexed = items.enumerated().map { ($0.offset, $0.element) }
        return indexed.sorted { lhs, rhs in
            let left = date(lhs.1)
            let right = date(rhs.1)
            if left == right { return lhs.0 < rhs.0 }
            return sort == .newest ? left > right : left < right
        }
        .map(\.1)
    }

    // MARK: By load

    /// How many files each load has; files without a load are left out.
    public static func countsByLoad(_ loadIDs: [UUID?]) -> [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for id in loadIDs.compactMap({ $0 }) {
            counts[id, default: 0] += 1
        }
        return counts
    }

    // MARK: Storage

    /// Bytes and file counts on this device, split into photos and scans.
    public struct StorageUsage: Equatable, Sendable {
        public var photoBytes: Int64
        public var photoCount: Int
        public var scanBytes: Int64
        public var scanCount: Int

        public init(photoBytes: Int64 = 0, photoCount: Int = 0, scanBytes: Int64 = 0, scanCount: Int = 0) {
            self.photoBytes = photoBytes
            self.photoCount = photoCount
            self.scanBytes = scanBytes
            self.scanCount = scanCount
        }

        public var totalBytes: Int64 { photoBytes + scanBytes }
        public var totalCount: Int { photoCount + scanCount }
    }

    /// Clean up offers files older than this many months.
    public static let cleanupMonths = 12

    public static func cleanupCutoff(now: Date, months: Int = cleanupMonths, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .month, value: -months, to: now) ?? now
    }

    /// Files taken before the cutoff.
    public static func olderThan<T>(_ items: [T], cutoff: Date, date: (T) -> Date) -> [T] {
        items.filter { date($0) < cutoff }
    }

    /// Clean up asks for a fresh backup first when there is none in the last `maxAgeDays` days.
    public static func cleanupNeedsBackup(lastBackup: Date?, now: Date, maxAgeDays: Int = 7) -> Bool {
        guard let lastBackup else { return true }
        return now.timeIntervalSince(lastBackup) > TimeInterval(maxAgeDays) * 86_400
    }
}
