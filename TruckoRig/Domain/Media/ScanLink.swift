import Foundation

/// Which record a saved scan belongs to (`scan.linkedEntityType` / `linkedEntityId`). Same text keys
/// as Android `ScanLinkType`, so a backup links the same way on both phones.
public enum ScanLinkType: String, Equatable, Sendable, CaseIterable {
    case load
    case diesel
    case paycheck
    case maintenance
    case expense

    public static func fromKey(_ raw: String?) -> ScanLinkType? {
        let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return ScanLinkType(rawValue: key)
    }
}

/// Expense form values read from a scanned receipt (Android `ExpenseScanSeed`).
public struct ExpenseScanSeed: Equatable, Sendable {
    public var totalCents: Int64?
    public var date: String?
    public var vendor: String?
    public var categoryKey: String?
    /// A lumper receipt: the broker usually pays it back, so it starts as "Pending reimbursement".
    public var reimbursable: Bool

    public static func from(_ text: String) -> ExpenseScanSeed {
        let reading = ServiceReceiptEngine.read(text, kind: .expense)
        return ExpenseScanSeed(
            totalCents: reading["totalCents"].flatMap { Int64($0) }.flatMap { $0 > 0 ? $0 : nil },
            date: reading["date"],
            vendor: reading["vendor"],
            categoryKey: reading["category"],
            reimbursable: reading["reimbursable"] == "true"
        )
    }
}

/// Repair visit values read from a scanned shop invoice (Android `MaintenanceScanSeed`).
public struct MaintenanceScanSeed: Equatable, Sendable {
    public var totalCents: Int64?
    public var date: String?
    public var vendor: String?

    public static func from(_ text: String) -> MaintenanceScanSeed {
        let reading = ServiceReceiptEngine.read(text, kind: .maintenance)
        return MaintenanceScanSeed(
            totalCents: reading["totalCents"].flatMap { Int64($0) }.flatMap { $0 > 0 ? $0 : nil },
            date: reading["date"],
            vendor: reading["vendor"]
        )
    }
}
