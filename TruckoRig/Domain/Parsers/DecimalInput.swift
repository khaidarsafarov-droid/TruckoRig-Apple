import Foundation

/// How a numeric token should be read. Amounts keep a 3-digit group as thousands (`2,500`).
/// Unit prices and quantities treat a single 3-digit comma as a decimal (`3,899` → 3.899,
/// `120,543` → 120.543) because fuel receipts print three decimal places.
public enum NumberKind: String, Sendable, Equatable, Codable {
    case amount
    case unitPrice
    case miles
    case quantity
}

/// One parsed number plus the confidence that came from the token itself.
public struct ParsedNumber: Equatable, Sendable {
    /// ASCII form such as `-2500.50`, safe to turn into cents.
    public let canonical: String
    public let decimal: Decimal
    public let confidence: Double
    public let warnings: Set<ParseWarning>

    public var value: Double { NSDecimalNumber(decimal: decimal).doubleValue }

    public init(canonical: String, decimal: Decimal, confidence: Double, warnings: Set<ParseWarning>) {
        self.canonical = canonical
        self.decimal = decimal
        self.confidence = confidence
        self.warnings = warnings
    }
}

/// The one parser for amounts, miles and gallons typed by the driver or read by OCR.
///
/// Port of Android `DecimalInput`. Accepts US `2,500.50`, EU `2.500,50`, decimal comma `25,5`,
/// plain `2500`, optional `$` / `USD` / `CAD` / `EUR`, accounting negatives `($50.00)`, and
/// a thousands space (`1 234,56`). A date (`12.05.26`) and a glued pair of columns (`12 34`)
/// are rejected. `parse(_:)` is the amount reading, which is what existing callers expect.
public enum DecimalInput {
    private static let maxInputLength = 64
    private static let maxAbsValue = Decimal(1_000_000_000_000)
    private static let posix = Locale(identifier: "en_US_POSIX")

    public static func parseDetailed(_ raw: String?, kind: NumberKind = .amount) -> ParsedNumber? {
        guard let raw else { return nil }
        let trimmed = normalizeSpaces(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxInputLength else { return nil }
        if trimmed.contains("\n") || trimmed.contains("\r") { return nil }
        if let direct = parseCore(trimmed, kind: kind, ocrRepaired: false) { return direct }
        guard let repaired = repairOcrDigits(trimmed) else { return nil }
        return parseCore(repaired, kind: kind, ocrRepaired: true)
    }

    public static func canonical(_ raw: String?, kind: NumberKind = .amount) -> String? {
        parseDetailed(raw, kind: kind)?.canonical
    }

    public static func parse(_ raw: String?, kind: NumberKind = .amount) -> Double? {
        parseDetailed(raw, kind: kind)?.value
    }

    public static func parse(_ raw: String?) -> Double? {
        parse(raw, kind: .amount)
    }

    // MARK: - Core

    private static func parseCore(_ input: String, kind: NumberKind, ocrRepaired: Bool) -> ParsedNumber? {
        var text = input
        var warnings = Set<ParseWarning>()
        var confidence = ocrRepaired ? 0.75 : 1.0
        if ocrRepaired { warnings.insert(.ocrRepaired) }

        var negative = false
        if text.hasPrefix("("), text.hasSuffix(")"), text.count >= 2 {
            negative = true
            warnings.insert(.accountingNegative)
            text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        if let stripped = stripSign(text) {
            // `(-50.00)` or `-50.00-` marks the sign twice; that is not a positive number.
            if negative { return nil }
            negative = true
            text = stripped
        } else {
            text = stripPlus(text)
        }
        text = stripCurrency(text, kind: kind)
        if let stripped = stripSign(text) {
            // `(-50.00)` or `-50.00-` marks the sign twice; that is not a positive number.
            if negative { return nil }
            negative = true
            text = stripped
        } else {
            text = stripPlus(text)
        }
        guard let collapsed = validateAndStripGroupingSpaces(text) else { return nil }
        text = collapsed
        guard !text.isEmpty, text.allSatisfy({ $0.isNumber || $0 == "," || $0 == "." }) else { return nil }
        guard let separated = normalizeSeparators(text, kind: kind) else { return nil }
        warnings.formUnion(separated.warnings)
        confidence = min(1, max(0, confidence - separated.penalty))

        let canonical = negative ? "-" + separated.canonical : separated.canonical
        guard let decimal = Decimal(string: canonical, locale: posix) else { return nil }
        let magnitude = decimal < 0 ? -decimal : decimal
        if magnitude > maxAbsValue { return nil }
        let asDouble = NSDecimalNumber(decimal: decimal).doubleValue
        guard asDouble.isFinite else { return nil }
        return ParsedNumber(canonical: canonical, decimal: decimal, confidence: confidence, warnings: warnings)
    }

    private static func stripSign(_ text: String) -> String? {
        if text.hasPrefix("-") { return String(text.dropFirst()).trimmingCharacters(in: .whitespaces) }
        if text.hasSuffix("-"), text.count > 1 {
            return String(text.dropLast()).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    private static func stripPlus(_ text: String) -> String {
        if text.hasPrefix("+") { return String(text.dropFirst()).trimmingCharacters(in: .whitespaces) }
        return text
    }

    private static func stripCurrency(_ text: String, kind: NumberKind) -> String {
        var out = text
        var changed = true
        while changed {
            changed = false
            let next = stripCurrencySuffix(stripCurrencyPrefix(out), kind: kind)
            if next != out {
                out = next
                changed = true
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    private static let currencyPrefixes = ["ca$", "c$", "usd", "cad", "eur", "$", "€"]

    private static func stripCurrencyPrefix(_ text: String) -> String {
        let lower = text.lowercased()
        for prefix in currencyPrefixes where lower.hasPrefix(prefix) {
            return String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    private static func stripCurrencySuffix(_ text: String, kind: NumberKind) -> String {
        let lower = text.lowercased()
        for suffix in currencyPrefixes where lower.hasSuffix(suffix) {
            let head = text.dropLast(suffix.count)
            let previous = head.last
            if previous == nil || previous?.isNumber == true || previous == " " {
                return String(head).trimmingCharacters(in: .whitespaces)
            }
        }
        // `500 miles` is a distance; as an amount it is not money.
        guard kind == .miles else { return text }
        let units = [" miles", " mile", " mi.", " mi"]
        for unit in units where lower.hasSuffix(unit) {
            return String(text.dropLast(unit.count)).trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    /// Spaces are a thousands separator only (`1 234 567.50`). `12 34` is two columns and is rejected.
    private static func validateAndStripGroupingSpaces(_ text: String) -> String? {
        guard text.contains(" ") else { return text }
        let parts = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        if parts.contains(where: \.isEmpty) { return nil }
        guard let first = parts.first, (1...3).contains(first.count), first.allSatisfy(\.isNumber) else { return nil }
        if parts.count > 2 {
            for part in parts.dropFirst().dropLast() {
                guard part.count == 3, part.allSatisfy(\.isNumber) else { return nil }
            }
        }
        let lastDigits = parts[parts.count - 1].prefix { $0.isNumber }
        guard lastDigits.count == 3 else { return nil }
        return parts.joined()
    }

    private struct Separated {
        var canonical: String
        var warnings: Set<ParseWarning>
        var penalty: Double
    }

    private static func normalizeSeparators(_ body: String, kind: NumberKind) -> Separated? {
        let lastComma = body.lastIndex(of: ",")
        let lastDot = body.lastIndex(of: ".")
        if let lastComma, let lastDot {
            let decimal: Character = lastComma > lastDot ? "," : "."
            let grouping: Character = decimal == "," ? "." : ","
            let decimalIndex = decimal == "," ? lastComma : lastDot
            if body.firstIndex(of: decimal) != decimalIndex { return nil }
            let intPart = String(body[..<decimalIndex])
            let frac = String(body[body.index(after: decimalIndex)...])
            guard isValidGroupedInt(intPart, separator: grouping), !frac.isEmpty, frac.allSatisfy(\.isNumber) else {
                return nil
            }
            let canonical = intPart.replacingOccurrences(of: String(grouping), with: "") + "." + frac
            return Separated(canonical: canonical, warnings: [], penalty: 0)
        }
        if let lastComma {
            return commaOnly(body, lastComma: lastComma, kind: kind)
        }
        if let lastDot {
            return dotOnly(body, lastDot: lastDot)
        }
        guard body.allSatisfy(\.isNumber) else { return nil }
        return Separated(canonical: body, warnings: [], penalty: 0)
    }

    private static func commaOnly(_ body: String, lastComma: String.Index, kind: NumberKind) -> Separated? {
        let parts = body.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 2 {
            let left = parts[0]
            let right = parts[1]
            guard !left.isEmpty, !right.isEmpty, left.allSatisfy(\.isNumber), right.allSatisfy(\.isNumber) else {
                return nil
            }
            if right.count == 3 {
                let canBeThousands = (1...3).contains(left.count) && left != "0" && !left.hasPrefix("0")
                if !canBeThousands {
                    return Separated(canonical: left + "." + right, warnings: [], penalty: 0)
                }
                if kind == .unitPrice || kind == .quantity {
                    return Separated(
                        canonical: left + "." + right,
                        warnings: [.ambiguousThreeDigitComma],
                        penalty: 0.20
                    )
                }
                let penalty = left.count == 1 && !right.hasSuffix("0") ? 0.25 : 0
                let warnings: Set<ParseWarning> = penalty > 0 ? [.ambiguousThreeDigitComma] : []
                return Separated(canonical: left + right, warnings: warnings, penalty: penalty)
            }
            return Separated(canonical: left + "." + right, warnings: [], penalty: 0)
        }
        if isValidGroupedInt(body, separator: ",") {
            return Separated(canonical: body.replacingOccurrences(of: ",", with: ""), warnings: [], penalty: 0)
        }
        let prefix = String(body[..<lastComma])
        let tail = String(body[body.index(after: lastComma)...])
        if (1...2).contains(tail.count), tail.allSatisfy(\.isNumber), isValidGroupedInt(prefix, separator: ",") {
            return Separated(
                canonical: prefix.replacingOccurrences(of: ",", with: "") + "." + tail,
                warnings: [.repeatedSeparatorAsDecimal],
                penalty: 0.25
            )
        }
        return nil
    }

    private static func dotOnly(_ body: String, lastDot: String.Index) -> Separated? {
        let parts = body.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if parts.count == 2 {
            let left = parts[0]
            let right = parts[1]
            guard !right.isEmpty, right.allSatisfy(\.isNumber) else { return nil }
            if !left.isEmpty, !left.allSatisfy(\.isNumber) { return nil }
            let cleanLeft = left.isEmpty ? "0" : left
            return Separated(canonical: cleanLeft + "." + right, warnings: [], penalty: 0)
        }
        if isValidGroupedInt(body, separator: ".") {
            return Separated(canonical: body.replacingOccurrences(of: ".", with: ""), warnings: [], penalty: 0)
        }
        _ = lastDot
        return nil
    }

    private static func isValidGroupedInt(_ part: String, separator: Character) -> Bool {
        let groups = part.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
        if groups.contains(where: { $0.isEmpty || !$0.allSatisfy(\.isNumber) }) { return false }
        if groups.count == 1 { return true }
        guard let first = groups.first, (1...3).contains(first.count) else { return false }
        return groups.dropFirst().allSatisfy { $0.count == 3 }
    }

    private static func normalizeSpaces(_ raw: String) -> String {
        var out = ""
        out.reserveCapacity(raw.count)
        for scalar in raw.unicodeScalars {
            switch scalar.value {
            case 0x00A0, 0x2009, 0x202F:
                out.append(" ")
            case 0x2212:
                out.append("-")
            case 0x2013, 0x2014:
                out.append("-")
            case 0x200B, 0xFEFF:
                continue
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// Repairs O/0, l/1 and S/5 only next to a digit, and only after a clean parse failed.
    private static func repairOcrDigits(_ text: String) -> String? {
        guard text.contains(where: \.isNumber) else { return nil }
        var changed = false
        var out = ""
        let chars = Array(text)
        for index in chars.indices {
            let char = chars[index]
            let prevIsNum = index > chars.startIndex && isNumericNeighbor(chars[chars.index(before: index)])
            let nextIndex = chars.index(after: index)
            let nextIsNum = nextIndex < chars.endIndex && isNumericNeighbor(chars[nextIndex])
            var mapped = char
            if prevIsNum || nextIsNum {
                switch char {
                case "O", "o": mapped = "0"
                case "l", "I", "|": mapped = "1"
                case "S" where prevIsNum: mapped = "5"
                case "B": mapped = "8"
                default: break
                }
            }
            if mapped != char { changed = true }
            out.append(mapped)
        }
        return changed ? out : nil
    }

    private static func isNumericNeighbor(_ char: Character) -> Bool {
        char.isNumber || char == "." || char == ","
    }
}
