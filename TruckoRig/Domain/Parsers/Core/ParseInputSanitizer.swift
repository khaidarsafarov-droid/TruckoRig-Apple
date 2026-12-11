import Foundation

/// Bounds and cleans text before a parser runs. Length caps and the removal of control and
/// invisible characters are what keep a hostile paste from blowing up a regex.
public enum ParseInputSanitizer {
    public static let maxDocumentCharacters = 200_000
    public static let maxFieldCharacters = 128
    public static let maxBackupBytes = 32 * 1024 * 1024

    /// NFC, no zero-width characters, no control characters other than tab and newlines.
    /// The result is cut at `limit` Unicode scalars.
    public static func document(_ text: String, limit: Int = maxDocumentCharacters) -> String {
        sanitize(text, limit: limit)
    }

    public static func field(_ text: String, limit: Int = maxFieldCharacters) -> String {
        sanitize(text, limit: limit)
    }

    public static func sanitize(_ text: String, limit: Int) -> String {
        var scalars: [Unicode.Scalar] = []
        scalars.reserveCapacity(min(text.unicodeScalars.count, max(0, limit)))
        let source = text.precomposedStringWithCanonicalMapping.unicodeScalars
        for scalar in source {
            if scalars.count >= limit { break }
            if isDropped(scalar) { continue }
            scalars.append(scalar)
        }
        return String(String.UnicodeScalarView(scalars))
    }

    /// True when `pattern` has a nested unbounded quantifier, which is the usual ReDoS shape.
    /// Parsers should keep patterns off this list; the test suite checks the shared ones.
    public static func hasNestedUnboundedQuantifier(_ pattern: String) -> Bool {
        // One flag per open group: does it contain an unbounded quantifier?
        var groups: [Bool] = []
        var previousWasQuantifier = false
        var inClass = false
        let chars = Array(pattern)
        var index = 0
        while index < chars.count {
            let char = chars[index]
            if char == "\\", index + 1 < chars.count {
                index += 2
                previousWasQuantifier = false
                continue
            }
            if inClass {
                if char == "]" { inClass = false }
                index += 1
                continue
            }
            switch char {
            case "[":
                inClass = true
                previousWasQuantifier = false
            case "(":
                groups.append(false)
                previousWasQuantifier = false
            case ")":
                let inner = groups.popLast() ?? false
                let next = index + 1 < chars.count ? chars[index + 1] : nil
                if inner, next == "*" || next == "+" || next == "{" { return true }
                if inner, !groups.isEmpty { groups[groups.count - 1] = true }
                previousWasQuantifier = false
            case "*", "+":
                if previousWasQuantifier { return true }
                if !groups.isEmpty { groups[groups.count - 1] = true }
                previousWasQuantifier = true
            case "{":
                var close = index + 1
                while close < chars.count, chars[close] != "}" { close += 1 }
                let body = close < chars.count ? String(chars[(index + 1)..<close]) : ""
                if body.hasSuffix(","), !groups.isEmpty { groups[groups.count - 1] = true }
                index = close
                previousWasQuantifier = true
            default:
                previousWasQuantifier = false
            }
            index += 1
        }
        return false
    }

    private static func isDropped(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        if value == 0x09 || value == 0x0A || value == 0x0D { return false }
        if value < 0x20 || value == 0x7F { return true }
        switch value {
        case 0x00AD, 0x200B, 0x200C, 0x200D, 0x200E, 0x200F, 0x2060, 0xFEFF, 0xFE0E, 0xFE0F:
            return true
        default:
            return false
        }
    }
}

/// Cyrillic letters that Vision substitutes for Latin when `en-US` and `ru-RU` run together.
public enum OcrHomoglyphs {
    private static let pairs: [Character: Character] = [
        "А": "A", "В": "B", "С": "C", "Е": "E", "Н": "H", "К": "K", "М": "M",
        "О": "O", "Р": "P", "Т": "T", "Х": "X", "У": "Y",
        "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x",
        "к": "k", "м": "m", "т": "t", "н": "h", "в": "b",
    ]

    /// Folds lookalikes inside a word that already has a Latin letter, or a digit word made only of lookalikes.
    /// A Russian word with no Latin letter is left alone.
    public static func fold(_ text: String) -> String {
        var out = ""
        var word = ""
        func flush() {
            guard !word.isEmpty else { return }
            let chars = Array(word)
            // A word with a Latin letter is folded. A digit word is folded only when every letter is a
            // lookalike (`1О0`), so a Russian date such as `15ноя` keeps its letters.
            let hasLatin = chars.contains { $0.isASCII && $0.isLetter }
            let digitsWithLookalikes = chars.contains(where: \.isNumber)
                && chars.allSatisfy { $0.isNumber || ($0.isASCII && $0.isLetter) || pairs[$0] != nil }
            if hasLatin || digitsWithLookalikes {
                for char in chars {
                    out.append(pairs[char] ?? char)
                }
            } else {
                out.append(word)
            }
            word = ""
        }
        for char in text {
            if char.isLetter || char.isNumber {
                word.append(char)
            } else {
                flush()
                out.append(char)
            }
        }
        flush()
        return out
    }
}
