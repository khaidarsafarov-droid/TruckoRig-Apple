import Foundation

public struct MoneyHit: Equatable, Sendable {
    public var canonical: String
    public var value: Double
    public var confidence: Double
    public var warnings: Set<ParseWarning>
}

/// Finds money in a document without treating ZIP codes, years, dates, load IDs or weights as money.
/// A hit needs a currency marker (`$`, `USD`, `CAD`, `EUR`, `CA$`, `C$`, `€`) or accounting parentheses.
public enum MoneyScan {
    private static let markers = ["ca$", "c$", "usd", "cad", "eur", "$", "€"]
    private static let blockedTail = ["lb", "lbs", "kg", "kgs", "oz", "gal", "gals", "gallon", "gallons"]

    public static func amounts(in text: String, kind: NumberKind = .amount) -> [MoneyHit] {
        let chars = Array(text)
        let lower = Array(text.lowercased())
        var hits: [MoneyHit] = []
        var index = 0
        while index < chars.count {
            if let found = marker(at: index, lower: lower, chars: chars) {
                let numberStart = skipSpace(chars, found)
                if let hit = number(chars, lower: lower, from: numberStart, kind: kind),
                   !tailIsUnit(lower, from: hit.end) {
                    hits.append(hit.hit)
                    index = hit.end
                    continue
                }
            }
            if chars[index] == "(", let hit = accounting(chars, from: index, kind: kind) {
                hits.append(hit.hit)
                index = hit.end
                continue
            }
            index += 1
        }
        return hits
    }

    private static func marker(
        at index: Int,
        lower: [Character],
        chars: [Character]
    ) -> Int? {
        if index > 0, chars[index - 1].isNumber { return nil }
        for marker in markers where index + marker.count <= lower.count {
            let slice = String(lower[index..<(index + marker.count)])
            if slice == marker {
                if index > 0, chars[index - 1].isLetter, marker != "$", marker != "€" { return nil }
                return (index + marker.count)
            }
        }
        return nil
    }

    private static func number(
        _ chars: [Character],
        lower: [Character],
        from start: Int,
        kind: NumberKind
    ) -> (hit: MoneyHit, end: Int)? {
        var index = start
        if index < chars.count, chars[index] == "-" { index += 1 }
        let bodyStart = index
        var seenDigit = false
        var separators = 0
        while index < chars.count {
            let char = chars[index]
            if char.isNumber {
                seenDigit = true
                index += 1
                continue
            }
            if char == "," || char == "." {
                separators += 1
                if separators > 6 { return nil }
                index += 1
                continue
            }
            if char == " ", seenDigit, index + 1 < chars.count, chars[index + 1].isNumber {
                index += 1
                continue
            }
            break
        }
        guard seenDigit, bodyStart < index else { return nil }
        if looksLikeDate(chars, from: bodyStart, to: index) { return nil }
        let token = String(chars[start..<index])
        guard let parsed = DecimalInput.parseDetailed(token, kind: kind) else { return nil }
        if isIdentifier(chars, from: bodyStart, to: index) { return nil }
        let hit = MoneyHit(
            canonical: parsed.canonical,
            value: parsed.value,
            confidence: parsed.confidence,
            warnings: parsed.warnings
        )
        return (hit, index)
    }

    private static func accounting(
        _ chars: [Character],
        from start: Int,
        kind: NumberKind
    ) -> (hit: MoneyHit, end: Int)? {
        guard chars[start] == "(" else { return nil }
        var index = start + 1
        while index < chars.count, chars[index] == " " { index += 1 }
        let hadCurrency = marker(at: index, lower: Array(String(chars).lowercased()), chars: chars) != nil
        if !hadCurrency, chars[index] != "-" { return nil }
        var end = index
        while end < chars.count, chars[end] != ")" { end += 1 }
        guard end < chars.count else { return nil }
        let token = String(chars[start...end])
        guard let parsed = DecimalInput.parseDetailed(token, kind: kind) else { return nil }
        return (MoneyHit(
            canonical: parsed.canonical,
            value: parsed.value,
            confidence: parsed.confidence,
            warnings: parsed.warnings
        ), end + 1)
    }

    private static func looksLikeDate(_ chars: [Character], from start: Int, to end: Int) -> Bool {
        let slice = String(chars[start..<end])
        if slice.contains("/") { return true }
        let dots = slice.filter { $0 == "." }.count
        if dots >= 2 { return true }
        return false
    }

    /// A long digit run with no separator is a load id or a phone, not a price.
    private static func isIdentifier(_ chars: [Character], from start: Int, to end: Int) -> Bool {
        let slice = chars[start..<end]
        guard slice.allSatisfy(\.isNumber), slice.count >= 8 else { return false }
        return true
    }

    private static func tailIsUnit(_ lower: [Character], from index: Int) -> Bool {
        var cursor = index
        while cursor < lower.count, lower[cursor] == " " { cursor += 1 }
        for unit in blockedTail where cursor + unit.count <= lower.count {
            let slice = String(lower[cursor..<(cursor + unit.count)])
            if slice == unit {
                let after = cursor + unit.count
                if after == lower.count || !lower[after].isLetter { return true }
            }
        }
        return false
    }

    private static func skipSpace(_ chars: [Character], _ index: Int) -> Int {
        var cursor = index
        while cursor < chars.count, chars[cursor] == " " || chars[cursor] == "\t" { cursor += 1 }
        return cursor
    }
}
