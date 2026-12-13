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
}
