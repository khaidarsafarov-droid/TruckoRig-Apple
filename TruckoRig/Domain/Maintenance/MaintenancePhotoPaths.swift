import Foundation

/// Photos attached to one shop visit.
///
/// A visit is several archive lines. Every line of the visit carries the same `photoPath` text,
/// which holds the relative paths of all the visit's photos (`receipts/<file>`), one per line of
/// text. Older data holds a single path, which is the same format with one entry. Keeping the
/// list inside the existing `photoPath` field means backups, iCloud sync and restore carry the
/// photos without a new table or a new backup field.
public enum MaintenancePhotoPaths {
    public static let separator: Character = "\n"

    /// Paths in stored order, without blanks or repeats.
    public static func split(_ stored: String?) -> [String] {
        guard let stored else { return [] }
        var seen = Set<String>()
        var paths: [String] = []
        for part in stored.split(whereSeparator: { $0 == separator || $0 == "\r" }) {
            let path = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if path.isEmpty || !seen.insert(path).inserted { continue }
            paths.append(path)
        }
        return paths
    }

    /// Text to store, or nil when there is no photo left.
    public static func join(_ paths: [String]) -> String? {
        let clean = split(paths.joined(separator: String(separator)))
        return clean.isEmpty ? nil : clean.joined(separator: String(separator))
    }

    public static func adding(_ path: String, to stored: String?) -> String? {
        join(split(stored) + [path])
    }

    public static func removing(_ path: String, from stored: String?) -> String? {
        join(split(stored).filter { $0 != path })
    }
}
