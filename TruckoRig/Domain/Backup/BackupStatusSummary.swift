import Foundation

/// The backup status at the top of the Backup page: when a backup file was last saved from this device.
public enum BackupStatusSummary {
    /// GB-138 5.19: three states for the row. A backup file older than a week is not green.
    public enum Level: Equatable, Sendable {
        case protected
        case stale
        case unprotected
    }

    /// `lastFileExport` is epoch seconds; 0 means no backup file was saved from this device yet.
    public static func level(
        lastFileExport: Double,
        now: Date,
        staleAfter: TimeInterval = 7 * 24 * 3600
    ) -> Level {
        guard lastFileExport > 0 else { return .unprotected }
        let last = Date(timeIntervalSince1970: lastFileExport)
        return now.timeIntervalSince(last) > staleAfter ? .stale : .protected
    }
}
