import Foundation

/// The one-line backup status at the top of Settings: is anything copying the journal off this phone, and when it last did.
public enum BackupStatusSummary: Equatable, Sendable {
    /// iCloud auto-backup is on and has run at least once (epoch milliseconds).
    case icloudOn(lastBackupMillis: Int64)
    /// iCloud auto-backup is on but no copy was written yet.
    case icloudOnNever
    /// iCloud is available but auto-backup is off.
    case icloudOff
    /// iCloud is signed out, missing, or this build has no iCloud (sideload). Only backup files protect the data.
    case icloudUnavailable
    /// iCloud is still being checked.
    case checking

    public enum ICloudState: Equatable, Sendable {
        case unknown
        case available
        case unavailable
    }

    public static func make(icloud: ICloudState, autoBackupOn: Bool, lastSyncMillis: Int64) -> Self {
        switch icloud {
        case .unknown:
            return .checking
        case .unavailable:
            return .icloudUnavailable
        case .available:
            guard autoBackupOn else { return .icloudOff }
            return lastSyncMillis > 0 ? .icloudOn(lastBackupMillis: lastSyncMillis) : .icloudOnNever
        }
    }

    /// Green dot when a copy exists and auto-backup keeps it fresh; warning otherwise.
    public var isProtected: Bool {
        if case .icloudOn = self { return true }
        return false
    }

    /// GB-138 5.19: three states for the row. A copy older than a week is not green.
    public enum Level: Equatable, Sendable {
        case protected
        case stale
        case unprotected
    }

    public func level(now: Date, staleAfter: TimeInterval = 7 * 24 * 3600) -> Level {
        guard isProtected else { return .unprotected }
        return isStale(now: now, staleAfter: staleAfter) ? .stale : .protected
    }

    /// The last copy is older than `staleAfter` (default 7 days) even though auto-backup is on.
    public func isStale(now: Date, staleAfter: TimeInterval = 7 * 24 * 3600) -> Bool {
        guard case .icloudOn(let millis) = self else { return false }
        let last = Date(timeIntervalSince1970: Double(millis) / 1000)
        return now.timeIntervalSince(last) > staleAfter
    }
}
