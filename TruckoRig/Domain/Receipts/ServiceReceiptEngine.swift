import Foundation

/// Shop or road receipts that are not fuel: a repair bill or a misc expense (tolls, lumper, scales…).
public enum ServiceKind: String, CaseIterable, Sendable {
    case maintenance
    case expense
}

/// One reading of a service receipt, keyed like `ReceiptReading` so both apps compare exact strings.
public struct ServiceReading: Equatable, Sendable {
    public var kind: ServiceKind
    public var fields: [String: String] = [:]
    public var confidence: [String: FieldConfidence] = [:]

    public subscript(_ key: String) -> String? { fields[key] }

    mutating func set(_ key: String, _ value: String?, _ level: FieldConfidence) {
        guard let value, !value.isEmpty else { return }
        fields[key] = value
        confidence[key] = level
    }
}

/// Stage 4 of the camera plan, shared with Android `ServiceReceiptEngine` and checked by the same
/// `service_vectors.json` on both sides.
///
/// Field keys: `totalCents` (Grand Total / Amount Due wins over line items), `date` (yyyy-MM-dd), `vendor`,
/// and for expenses `category` (`ExpenseCategory` raw value) plus `reimbursable` ("true" for a lumper receipt,
/// which the broker usually pays back).
public enum ServiceReceiptEngine {
    private static let categoryRules: [(ExpenseCategory, Rx)] = [
        (.lumper, Rx(#"\blumper|unload(?:ing)?\s*(?:fee|service)|capstone|\bNFI\b|грузчик|разгрузк"#)),
        (.tolls, Rx(#"\btolls?\b|e-?z\s*-?pass|turnpike|thruway|i-?pass|sunpass|peach\s*pass|toll\s*plaza|платн"#)),
        (.scales, Rx(
            #"cat\s*scale|scale\s*ticket|certified\s*(?:weight|scale)|\bweigh(?:t)?\s*(?:ticket|station)|взвеш"#
        )),
        (.wash, Rx(#"truck\s*wash|blue\s*beacon|\bwash\b|мойк"#)),
        (.showers, Rx(#"\bshowers?\b|душ"#)),
        (.parking, Rx(#"parking|reserve\s*-?\s*it|park\s*my\s*truck|truck\s*smart|стоянк|парковк"#)),
    ]

    public static func read(_ text: String, kind: ServiceKind) -> ServiceReading {
        var reading = ServiceReading(kind: kind)
        let clean = ReceiptParsingEngine.foldDigitO(text)
        guard !clean.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return reading }
        let parsed = ServiceReceiptTextParser.parse(clean)
        let labeled = ServiceReceiptTextParser.labeledTotal(clean)
        let total = (labeled ?? parsed.amount).flatMap(ReceiptParsingEngine.cents)
        reading.set("totalCents", total, labeled == nil ? .medium : .high)
        reading.set("date", parsed.date.map { String($0.prefix(10)) }, .high)
        reading.set("vendor", parsed.serviceName?.trimmingCharacters(in: .whitespacesAndNewlines), .medium)
        if kind == .expense {
            let guess = category(clean)
            reading.set("category", guess?.rawValue, .medium)
            if guess == .lumper { reading.set("reimbursable", "true", .medium) }
        }
        return reading
    }

    /// First matching expense category. Lumper goes first because it also sets the reimbursement hint.
    public static func category(_ text: String) -> ExpenseCategory? {
        categoryRules.first { $0.1.containsMatch(in: text) }?.0
    }
}
