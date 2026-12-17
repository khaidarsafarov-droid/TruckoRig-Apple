import Foundation

/// GB-138 2.7: what a load file is. Backup key `docTag` on `photos[]` and `scans[]`, same values as
/// Android; left out of the file when the file has no tag.
public enum LoadDocTag: String, Equatable, Sendable, CaseIterable {
    case bol = "BOL"
    case rateCon = "RATE_CON"
    case lumper = "LUMPER"
    case scale = "SCALE"
    case receipt = "RECEIPT"
    case other = "OTHER"

    /// Nil means untagged. A value this version doesn't know (from a newer app) also reads as untagged.
    public static func fromStored(_ value: String?) -> LoadDocTag? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return nil }
        return allCases.first { $0.rawValue.caseInsensitiveCompare(trimmed) == .orderedSame }
    }
}
