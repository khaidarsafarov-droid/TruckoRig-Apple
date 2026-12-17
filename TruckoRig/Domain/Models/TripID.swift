import Foundation

/// Trip ID handling. The trip ID is the journal's natural key, so normalization has to be
/// identical everywhere a load can enter the app: parser, manual entry and import.
public enum TripID {

    /// Canonical form used for storage and comparison.
    public static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// Whether two trip IDs refer to the same trip.
    public static func matches(_ lhs: String, _ rhs: String) -> Bool {
        normalize(lhs) == normalize(rhs)
    }

    public static func isValid(_ raw: String) -> Bool {
        !normalize(raw).isEmpty
    }

    /// Trip ID for a load saved without one: M-yyyyMMdd-XXXXXX, the format Android
    /// ManualLoadFactory.generateTripId uses (GB-138 1.4).
    public static func generateManual(date: Date, timeZone: TimeZone = .current, suffix: String? = nil) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let day = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let tail = suffix ?? String((0..<6).map { _ in alphabet.randomElement() ?? "X" })
        return "M-\(day)-\(tail)"
    }
}
