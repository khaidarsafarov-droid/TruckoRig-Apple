import Foundation

/// Scan -> record: which add screen a scanned document opens (Android `ScanEntryHandoff.target`).
/// Rate cons, fuel receipts and settlements become records; everything else stays a document.
public enum ScanEntryKind: String, Equatable, Sendable {
    case load
    case diesel
    case paycheck

    public static func forCategory(_ category: ScanDocumentCategory) -> ScanEntryKind? {
        switch category {
        case .load: return .load
        case .diesel: return .diesel
        case .paycheck: return .paycheck
        default: return nil
        }
    }
}
