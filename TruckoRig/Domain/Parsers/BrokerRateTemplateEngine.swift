import Foundation

/// Labels a driver taught with /teach. Built-in brokers still win when they match.
public struct TaughtBrokerTemplate: Equatable, Codable, Sendable {
    public var tripLabel: String
    public var rateLabel: String

    public init(tripLabel: String, rateLabel: String) {
        self.tripLabel = tripLabel
        self.rateLabel = rateLabel
    }
}

/// In-memory copy of the taught labels. The bot publishes this before it parses.
public enum UserBrokerTemplates {
    public static let maxCount = 20
    nonisolated(unsafe) public static var current: [TaughtBrokerTemplate] = []

    public static func adding(
        _ template: TaughtBrokerTemplate,
        to existing: [TaughtBrokerTemplate]
    ) -> [TaughtBrokerTemplate] {
        let trip = template.tripLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let rate = template.rateLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trip.isEmpty, !rate.isEmpty else { return existing }
        let next = TaughtBrokerTemplate(tripLabel: trip, rateLabel: rate)
        let rest = existing.filter { $0.tripLabel != next.tripLabel || $0.rateLabel != next.rateLabel }
        return Array(([next] + rest).prefix(maxCount))
    }
}

/// Labeled total versus linehaul + fuel + accessorials, in cents.
public struct RatePartCheck: Equatable, Sendable {
    public var labeledCents: Int64
    public var partsCents: Int64

    public init(labeledCents: Int64, partsCents: Int64) {
        self.labeledCents = labeledCents
        self.partsCents = partsCents
    }
}

/// Broker rate-confirmation templates beside the Relay parser (Android `BrokerRateTemplateEngine`).
public enum BrokerRateTemplateEngine {
    public static func parseOne(
        _ raw: String,
        fileName: String? = nil,
        reference: Date = Date(),
        userTemplates: [TaughtBrokerTemplate] = UserBrokerTemplates.current
    ) -> ParsedLoad? {
        let text = StyledTextNormalizer.normalize(raw.replacingOccurrences(of: "\r\n", with: "\n"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        guard let template = bestMatch(text, fileName: fileName, userTemplates: userTemplates) else { return nil }
        guard let rate = firstAmount(template.rate, text), rate > 0 else { return nil }
        let ends = BrokerStopReader.pair(text)
        guard !ends.pickup.isEmpty || !ends.delivery.isEmpty else { return nil }
        let trip = firstToken(template.tripId, text) ?? ""
        let miles = miles(in: text, rate: rate)
        return ParsedLoad(
            tripId: trip.isEmpty ? "T-\(Int(reference.timeIntervalSince1970))" : trip,
            totalRate: rate,
            totalMiles: miles,
            date: reference,
            stops: BrokerStopReader.stops(pickup: ends.pickup, delivery: ends.delivery),
            rawMessage: raw
        )
    }

    /// Null unless a built-in template has a total, linehaul, fuel and accessorials.
    /// A mismatch does not drop the load; the bot asks which amount to keep.
    public static func ratePartCheck(_ raw: String) -> RatePartCheck? {
        let text = StyledTextNormalizer.normalize(raw.replacingOccurrences(of: "\r\n", with: "\n"))
        guard let template = bestMatch(text, fileName: nil, userTemplates: []) else { return nil }
        guard let total = firstAmount(template.rate, text),
              let linehaul = firstAmount(template.linehaul, text),
              let fuel = firstAmount(template.fuel, text),
              let accessorials = firstAmount(template.accessorials, text)
        else { return nil }
        let parts = MoneyCents.fromDollars(linehaul).cents
            + MoneyCents.fromDollars(fuel).cents
            + MoneyCents.fromDollars(accessorials).cents
        return RatePartCheck(
            labeledCents: MoneyCents.fromDollars(total).cents,
            partsCents: parts
        )
    }

    public static func partsAgree(_ raw: String) -> Bool? {
        guard let check = ratePartCheck(raw) else { return nil }
        return check.labeledCents == check.partsCents
    }

    public static var builtinCount: Int { builtins.count }

    static func bestMatch(
        _ text: String,
        fileName: String?,
        userTemplates: [TaughtBrokerTemplate]
    ) -> BrokerTemplate? {
        let haystack = [fileName, text].compactMap { $0 }.joined(separator: "\n")
        if let builtin = builtins.filter({ matches($0, haystack) }).max(by: { specificity($0) < specificity($1) }) {
            return builtin
        }
        let taught = userTemplates.map(userTemplate)
        return taught.filter { matches($0, haystack) }.max { specificity($0) < specificity($1) }
    }

    private static func userTemplate(_ taught: TaughtBrokerTemplate) -> BrokerTemplate {
        BrokerTemplate(
            id: "user",
            matchAny: [],
            matchAll: [taught.tripLabel, taught.rateLabel],
            tripId: [FieldRule(type: "after", label: taught.tripLabel, section: nil)],
            rate: [FieldRule(type: "lineAmount", label: taught.rateLabel, section: nil)],
            linehaul: [],
            fuel: [],
            accessorials: []
        )
    }

    private static func matches(_ template: BrokerTemplate, _ text: String) -> Bool {
        if template.matchAll.contains(where: { !text.localizedCaseInsensitiveContains($0) }) { return false }
        if template.matchAny.isEmpty { return !template.matchAll.isEmpty }
        return template.matchAny.contains { text.localizedCaseInsensitiveContains($0) }
    }

    private static func specificity(_ template: BrokerTemplate) -> Int {
        template.matchAll.reduce(0) { $0 + $1.count } + (template.matchAny.map(\.count).max() ?? 0)
    }

    private static func firstAmount(_ rules: [FieldRule], _ text: String) -> Double? {
        for rule in rules {
            if let value = amount(rule, text), value > 0 { return value }
        }
        return nil
    }

    private static func firstToken(_ rules: [FieldRule], _ text: String) -> String? {
        for rule in rules {
            if let token = token(rule, text), !token.isEmpty { return token.uppercased() }
        }
        return nil
    }

    private static func amount(_ rule: FieldRule, _ text: String) -> Double? {
        let scope = scope(text, rule.section)
        if rule.type == "lineAmount" { return lastMoney(onLinesContaining: rule.label, in: scope) }
        if rule.type == "after" { return moneyAfter(rule.label, scope) }
        return nil
    }

    private static func token(_ rule: FieldRule, _ text: String) -> String? {
        guard rule.type == "after", !rule.label.isEmpty else { return nil }
        let scope = scope(text, rule.section)
        guard let range = scope.range(of: rule.label, options: .caseInsensitive) else { return nil }
        let rest = String(scope[range.upperBound...].prefix(80))
        return firstGroup(#"([A-Za-z0-9][A-Za-z0-9\-]{3,})"#, in: rest)
    }

    private static func lastMoney(onLinesContaining label: String, in text: String) -> Double? {
        guard !label.isEmpty else { return nil }
        var found: Double?
        for line in lines(text) where line.range(of: label, options: .caseInsensitive) != nil {
            let amounts = amountsOnMoneyLine(line)
            if let last = amounts.last { found = last }
        }
        return found
    }

    /// The first amount after the label on its line, with the same rules as a money line.
    private static func moneyAfter(_ label: String, _ text: String) -> Double? {
        for line in lines(text) {
            guard let range = line.range(of: label, options: .caseInsensitive) else { continue }
            let rest = String(line[range.upperBound...])
            if let marked = marked(rest).first { return marked }
            if isNonMoneyLine(line) { return nil }
            return plain(rest).first
        }
        return nil
    }

    /// `\r\n` and a lone `\r` end a line too.
    private static func lines(_ text: String) -> [String] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    }

    /// `$1,850.5`. Not `-$150.00`, `($150.00)` or a per-unit `$2.15/mi`; no third decimal.
    private static let currencyMoney = #"(?<![-(])\$[ \t\u00A0]*(\d(?:[\d,]*\d)?(?:\.\d{1,2})?)"#
        + #"(?!\d|\.\d|[ \t]*/[ \t]*[A-Za-z])"#
    /// A bare number that is not part of a date, a negative, a 3-decimal number or a ratio.
    private static let plainMoney = #"(?<![-(\d.,$/])(\d(?:[\d,]*\d)?(?:\.\d{1,2})?)(?![\d/]|[.,]\d|-\d)"#
    /// Weight and count lines. `Overweight` is a permit note, not a weight.
    private static let nonMoneyLine = #"\bweight\b|\bwgt\b|\bwt\b|(?<![A-Za-z])(?:lbs?|kgs?)\b|"#
        + #"\b(?:miles?|mi|km|pieces?|pcs|pallets?|plts?|cases?|qty|quantity|stops?)\b"#
    /// Dates and a ZIP after a state code are not the rate.
    private static let notAmounts = #"\d{1,4}[./-]\d{1,2}[./-]\d{1,4}|\b[A-Z]{2}[ \t]+\d{5}(?:-\d{4})?\b"#

    private static func marked(_ text: String) -> [Double] {
        allGroups(currencyMoney, in: text).map(NumberParsing.parseMoney).filter { $0 > 0 }
    }

    private static func plain(_ text: String) -> [Double] {
        let cleaned = text.replacingOccurrences(of: notAmounts, with: " ", options: .regularExpression)
        return allGroups(plainMoney, in: cleaned).map(NumberParsing.parseMoney).filter { $0 > 0 }
    }

    private static func isNonMoneyLine(_ line: String) -> Bool {
        line.range(of: nonMoneyLine, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A dollar amount wins. A weight or count with no dollar sign is not the rate. One decimal stays whole.
    private static func amountsOnMoneyLine(_ line: String) -> [Double] {
        let dollars = marked(line)
        if !dollars.isEmpty { return dollars }
        if isNonMoneyLine(line) { return [] }
        return plain(line)
    }

    private static func scope(_ text: String, _ section: String?) -> String {
        guard let section, !section.isEmpty else { return text }
        guard let range = text.range(of: section, options: .caseInsensitive) else { return "" }
        return String(text[range.lowerBound...].prefix(1_600))
    }

    private static func miles(in text: String, rate: Double) -> Double {
        let raw = firstGroup(#"(?:Total\s*Loaded\s*)?Miles\s*:\s*([\d.,]+)"#, in: text) ?? "0"
        return NumberParsing.sanitizeLoadedMiles(NumberParsing.parseMiles(raw), totalRate: rate)
    }

    private static func firstGroup(_ pattern: String, in text: String) -> String? {
        allGroups(pattern, in: text).first
    }

    private static func allGroups(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard match.numberOfRanges > 1, let span = Range(match.range(at: 1), in: text) else { return nil }
            let value = String(text[span]).trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
    }
}

struct FieldRule: Equatable {
    var type: String
    var label: String
    var section: String?
}

struct BrokerTemplate: Equatable {
    var id: String
    var matchAny: [String]
    var matchAll: [String]
    var tripId: [FieldRule]
    var rate: [FieldRule]
    var linehaul: [FieldRule]
    var fuel: [FieldRule]
    var accessorials: [FieldRule]
}

enum BrokerStopReader {
    static func pair(_ text: String) -> (pickup: String, delivery: String) {
        var pickup = ""
        var delivery = ""
        var mode = "pu"
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let lower = line.lowercased()
            if lower.hasPrefix("deliver") || lower.hasPrefix("del-address") || lower.hasPrefix("del address") {
                mode = "del"
            } else if lower.hasPrefix("pick up") || lower.hasPrefix("pick-up") || lower.hasPrefix("pickups")
                || lower.hasPrefix("pick ups") || lower.hasPrefix("pu-address") || lower.hasPrefix("pu address") {
                mode = "pu"
            }
            guard let value = address(on: line) else { continue }
            if mode == "del" {
                if delivery.isEmpty { delivery = value }
            } else if pickup.isEmpty {
                pickup = value
            }
        }
        return (pickup, delivery)
    }

    static func stops(pickup: String, delivery: String) -> [StopDraft] {
        var stops: [StopDraft] = []
        if !pickup.isEmpty { stops.append(stop(.pickup, pickup, number: 1)) }
        if !delivery.isEmpty { stops.append(stop(.delivery, delivery, number: stops.count + 1)) }
        return stops
    }

    private static func address(on line: String) -> String? {
        let labels = ["pu-address:", "del-address:", "pu-address", "del-address", "address:"]
        let lower = line.lowercased()
        for label in labels where lower.hasPrefix(label) {
            let value = String(line.dropFirst(label.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmed = value.hasPrefix(":") ? String(value.dropFirst()).trimmingCharacters(in: .whitespaces) : value
            if trimmed.count >= 6, trimmed.range(of: #"^\d{1,2}[./-]\d"#, options: .regularExpression) == nil {
                return trimmed
            }
        }
        return nil
    }

    private static func stop(_ type: StopType, _ address: String, number: Int) -> StopDraft {
        StopDraft(type: type, stopNumber: number, fullAddress: address, city: address)
    }
}

private let builtins: [BrokerTemplate] = [
    BrokerTemplate(
        id: "tql",
        matchAny: ["TQL"],
        matchAll: ["Load Information"],
        tripId: [FieldRule(type: "after", label: "PO#", section: nil)],
        rate: [FieldRule(type: "lineAmount", label: "Total", section: "Load Information")],
        linehaul: [], fuel: [], accessorials: []
    ),
    BrokerTemplate(
        id: "ch_robinson",
        matchAny: ["C.H. Robinson", "CH Robinson"],
        matchAll: [],
        tripId: [FieldRule(type: "after", label: "confirmation - #", section: nil)],
        rate: [FieldRule(type: "lineAmount", label: "total", section: nil)],
        linehaul: [], fuel: [], accessorials: []
    ),
    BrokerTemplate(
        id: "echo",
        matchAny: [],
        matchAll: ["Echo", "pay summary"],
        tripId: [FieldRule(type: "after", label: "service for load #", section: nil)],
        rate: [FieldRule(type: "lineAmount", label: "total", section: "pay summary")],
        linehaul: [], fuel: [], accessorials: []
    ),
    BrokerTemplate(
        id: "jb_hunt",
        matchAny: ["J.B. Hunt", "JB Hunt"],
        matchAll: [],
        tripId: [FieldRule(type: "after", label: "Carrier Confirmation for Load", section: nil)],
        rate: [FieldRule(type: "lineAmount", label: "Total Rate", section: nil)],
        linehaul: [], fuel: [], accessorials: []
    ),
    BrokerTemplate(
        id: "uber_freight",
        matchAny: [],
        matchAll: ["Uber Freight"],
        tripId: [
            FieldRule(type: "after", label: "Load #", section: nil),
            FieldRule(type: "after", label: "Load ID", section: nil),
        ],
        rate: [
            FieldRule(type: "lineAmount", label: "Total Rate", section: nil),
            FieldRule(type: "lineAmount", label: "Total", section: nil),
        ],
        linehaul: [], fuel: [], accessorials: []
    ),
    BrokerTemplate(
        id: "schneider",
        matchAny: [],
        matchAll: ["Schneider", "Shipment ID"],
        tripId: [FieldRule(type: "after", label: "Shipment ID:", section: nil)],
        rate: [FieldRule(type: "lineAmount", label: "Total", section: "AGREED TO RATE")],
        linehaul: [FieldRule(type: "lineAmount", label: "Linehaul", section: nil)],
        fuel: [FieldRule(type: "lineAmount", label: "Fuel Surcharge", section: nil)],
        accessorials: [FieldRule(type: "lineAmount", label: "Accessorials", section: nil)]
    ),
    BrokerTemplate(
        id: "landstar",
        matchAny: [],
        matchAll: ["Landstar"],
        tripId: [FieldRule(type: "after", label: "fb #:", section: nil)],
        rate: [FieldRule(type: "lineAmount", label: "carrier pay", section: nil)],
        linehaul: [], fuel: [], accessorials: []
    ),
    BrokerTemplate(
        id: "coyote",
        matchAny: ["Coyote"],
        matchAll: [],
        tripId: [],
        rate: [FieldRule(type: "lineAmount", label: "Total", section: nil)],
        linehaul: [], fuel: [], accessorials: []
    ),
    BrokerTemplate(
        id: "arrive",
        matchAny: [],
        matchAll: ["Arrive Logistics"],
        tripId: [],
        rate: [FieldRule(type: "lineAmount", label: "Total", section: nil)],
        linehaul: [], fuel: [], accessorials: []
    ),
    BrokerTemplate(
        id: "integrity_express",
        matchAny: [],
        matchAll: ["Integrity Express", "IEL PO"],
        tripId: [FieldRule(type: "after", label: "IEL PO#", section: nil)],
        rate: [FieldRule(type: "lineAmount", label: "Estimated Rate", section: nil)],
        linehaul: [], fuel: [], accessorials: []
    ),
]
