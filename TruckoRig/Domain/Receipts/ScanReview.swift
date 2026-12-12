import Foundation

/// Badge next to a recognized field on the review screen.
public enum ReviewBadge: String, Sendable {
    /// Read from a label on the document: emerald check.
    case confirmed
    /// Inferred or unlabeled: amber "Check".
    case check
    /// Required for this entry but not found: red "Not found".
    case missing
}

public struct ScanReviewField: Equatable, Sendable {
    public var key: String
    public var value: String?
    public var badge: ReviewBadge
}

/// What the unified review screen shows for a scan: the business date first, then the money fields, each with a
/// badge. Shared with Android `ScanReview`; both apps run the same cases.
public struct ScanReview: Equatable, Sendable {
    public var kind: ReceiptKind
    /// `fill_date` (diesel), `delivery_date` (load) or `week_ending` (paycheck); nil for other papers.
    public var dateRole: String?
    public var fields: [ScanReviewField]

    public var missing: [String] { fields.filter { $0.badge == .missing }.map(\.key) }

    /// The date came only from the pickup line, so the driver should confirm the delivery date.
    public var needsDeliveryConfirm: Bool { fields.contains { $0.key == "pickupOnly" && $0.value == "true" } }

    /// The business day the entry would be saved under (fill date, delivery date or week ending).
    public var businessDate: String? { fields.first { $0.key == "date" || $0.key == "weekEndDate" }?.value }

    /// The amount the duplicate guard compares: diesel total or paycheck net, in cents.
    public var amountCents: Int64? {
        fields.first { $0.key == "totalCents" || $0.key == "netCents" }?.value.flatMap { Int64($0) }
    }

    private static let layout: [ReceiptKind: [(String, Bool)]] = [
        .diesel: [("date", true), ("totalCents", true), ("gallonsMilli", false), ("ppgMilli", false)],
        .load: [("date", true)],
        .paycheck: [("weekEndDate", true), ("grossCents", false), ("netCents", true)],
    ]

    private static let dateRoles: [ReceiptKind: String] = [
        .diesel: "fill_date",
        .load: "delivery_date",
        .paycheck: "week_ending",
    ]

    public static func kind(for category: ScanDocumentCategory) -> ReceiptKind {
        switch category {
        case .load: return .load
        case .diesel: return .diesel
        case .paycheck: return .paycheck
        default: return .unknown
        }
    }

    public static func of(_ reading: ReceiptReading) -> ScanReview {
        let kind: ReceiptKind = reading.kind == .def ? .diesel : reading.kind
        var rows = (layout[kind] ?? []).map { key, required -> ScanReviewField in
            let value = reading[key]
            let badge: ReviewBadge
            if value == nil {
                badge = required ? .missing : .check
            } else {
                badge = reading.confidence[key] == .high ? .confirmed : .check
            }
            return ScanReviewField(key: key, value: value, badge: badge)
        }
        if let pickupOnly = reading["pickupOnly"] {
            rows.append(ScanReviewField(key: "pickupOnly", value: pickupOnly, badge: .check))
        }
        return ScanReview(kind: kind, dateRole: dateRoles[kind], fields: rows)
    }
}

/// US display of engine values: `$438.02`, `112.345`, `$3.899`, `Dec 9, 2026`. Same as Android `ScanReviewFormat`.
public enum ScanReviewFormat {
    public static func value(key: String, raw: String) -> String {
        if key.hasSuffix("Cents") { return Int64(raw).map(money) ?? raw }
        if key == "gallonsMilli" { return Int64(raw).map(thousandths) ?? raw }
        if key == "ppgMilli" { return Int64(raw).map { "$" + thousandths($0) } ?? raw }
        if key == "date" || key == "weekEndDate" { return date(raw) }
        return raw
    }

    public static func money(_ cents: Int64) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        formatter.usesGroupingSeparator = true
        let dollars = formatter.string(from: NSNumber(value: cents / 100)) ?? String(cents / 100)
        return "$" + dollars + "." + String(format: "%02lld", cents % 100)
    }

    private static func thousandths(_ value: Int64) -> String {
        String(value / 1000) + "." + String(format: "%03lld", value % 1000)
    }

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    private static func date(_ raw: String) -> String {
        let parts = raw.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]),
              ParserDay(year: parts[0], month: parts[1], day: parts[2]) != nil else { return raw }
        return "\(months[parts[1] - 1]) \(parts[2]), \(parts[0])"
    }
}
