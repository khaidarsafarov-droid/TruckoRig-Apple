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
        var depth = 0
        var previousWasQuantifier = false
        let chars = Array(pattern)
        var index = 0
        while index < chars.count {
            let char = chars[index]
            if char == "\\", index + 1 < chars.count {
                index += 2
                previousWasQuantifier = false
                continue
            }
            if char == "(" { depth += 1 }
            if char == ")" {
                depth = max(0, depth - 1)
                if previousWasQuantifier, depth > 0 { return true }
            }
            let isQuantifier = char == "*" || char == "+"
            if isQuantifier, previousWasQuantifier { return true }
            previousWasQuantifier = isQuantifier || char == "}"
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

    /// Folds lookalikes inside a word that already has a Latin letter or a digit.
    /// A Russian word with no Latin letter is left alone.
    public static func fold(_ text: String) -> String {
        var out = ""
        var word = ""
        func flush() {
            guard !word.isEmpty else { return }
            let chars = Array(word)
            let hasLatinOrDigit = chars.contains { ($0.isASCII && $0.isLetter) || $0.isNumber }
            if hasLatinOrDigit {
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
