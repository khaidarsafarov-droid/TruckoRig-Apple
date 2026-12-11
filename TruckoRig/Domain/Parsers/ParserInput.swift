import Foundation

/// Light clean-up every load parser entry point applies before reading a text.
///
/// It only rewrites forms the parsers could not read at all, so text that parsed before parses the same:
/// a leading byte-order mark, decomposed accents, `C$` / `CA$` / `€` / `EUR` money, and kilometres in a
/// text that names no miles. Port of the Android Gemini quick wins (#525–#527).
public enum ParserInput {
    public static func prepare(_ text: String) -> String {
        var out = text
        if out.unicodeScalars.first == "\u{FEFF}" { out.unicodeScalars.removeFirst() }
        out = out.precomposedStringWithCanonicalMapping
        out = normalizeMoney(out)
        out = kilometresToMiles(out)
        return out
    }

    // MARK: - Money

    private static let canadianDollar = Rx("(?<![A-Za-z])(?:CAD|CA|C)\\$", options: [])
    private static let euroBefore = Rx("(?:€|(?<![A-Za-z])EUR)[\\t ]?(?=\\d)", options: [])
    private static let euroAfter = Rx("(\\d[\\d,]*(?:\\.\\d{1,2})?)[\\t ]?€", options: [])

    /// `C$2,400` and `€2,400` read as `$2,400`. The journal keeps one currency, like Android.
    static func normalizeMoney(_ text: String) -> String {
        guard text.contains("$") || text.contains("€") || text.contains("EUR") else { return text }
        var out = canadianDollar.replacing(in: text, with: "\\$")
        out = euroBefore.replacing(in: out, with: "\\$")
        out = euroAfter.replacing(in: out, with: "\\$$1")
        return out
    }

    // MARK: - Distance

    static let kilometresPerMile = 1.609344

    /// `mi` counts only after a digit on the same line, or as a `Mi:` label. A bare `MI` or an `MI-59` highway is
    /// Michigan, not a miles figure.
    private static let milesWord = Rx(
        "(?<![\\p{L}])(?:miles?|millas|milles|миль|мили|милі|mil)(?![\\p{L}])" +
            "|(?<=\\d)[\\t ]*mi(?![\\p{L}]|\\s*[-–—]\\s*\\d)" +
            "|(?<![\\p{L}])mi[\\t ]*[:=][\\t ]*\\d"
    )
    private static let kilometres = Rx(
        "(?<![\\d.,/])(\\d{1,3}(?:,\\d{3})+|\\d+)(\\.\\d+)?[\\t ]*" +
            "(?:km|kms|kilomet(?:er|re)s?|км|километр(?:а|ов|ы)?)(?![\\p{L}])"
    )

    /// `Distance: 1,609 km` becomes `Distance: 1000 mi` when the text has no miles figure of its own.
    /// When both units appear, the miles win and nothing is rewritten.
    static func kilometresToMiles(_ text: String) -> String {
        let lower = text.lowercased()
        let hasKilometres = lower.contains("km") || lower.contains("км") || lower.contains("kilomet")
            || lower.contains("километр")
        guard hasKilometres else { return text }
        guard !milesWord.containsMatch(in: text) else { return text }
        var out = text
        for match in kilometres.matches(in: text).reversed() {
            let whole = match.groupOrEmpty(1).replacingOccurrences(of: ",", with: "")
            guard let value = Double(whole + match.groupOrEmpty(2)), value > 0 else { continue }
            // Int(exactly:) also refuses 2^63, which `<= Double(Int.max)` lets through and then traps on.
            guard let miles = Int(exactly: (value / kilometresPerMile).rounded()), miles > 0 else { continue }
            out.replaceSubrange(match.range, with: "\(miles) mi")
        }
        return out
    }
}

/// Text from a file whose encoding nobody declared: a Telegram document or a picked `.txt` / `.csv`.
public enum TextDecoding {
    /// UTF-16 with a BOM, then UTF-8 (BOM dropped), then Windows-1251 (Russian Windows exports), then Latin-1.
    /// `latin1Fallback: false` returns nil instead, for callers that must not read binary bytes as text.
    public static func decode(_ data: Data, latin1Fallback: Bool = true) -> String? {
        let bytes = [UInt8](data.prefix(3))
        if bytes.count >= 2, (bytes[0] == 0xFF && bytes[1] == 0xFE) || (bytes[0] == 0xFE && bytes[1] == 0xFF) {
            return String(data: data, encoding: .utf16)
        }
        var body = data
        if bytes == [0xEF, 0xBB, 0xBF] { body = data.dropFirst(3) }
        if let text = String(data: body, encoding: .utf8) { return text }
        // Control bytes mean a binary file, not a Windows text export.
        let binary = body.contains { $0 < 0x20 && ![0x09, 0x0A, 0x0C, 0x0D].contains($0) }
        if !binary, let text = windows1251(body), looksCyrillic(text) { return text }
        guard latin1Fallback else { return nil }
        return String(String.UnicodeScalarView(body.map { Unicode.Scalar($0) }))
    }

    /// Code points for bytes 0x80–0xBF; 0xC0–0xFF are А–я in order. Decoded by hand because the Foundation
    /// converter is not the same on every platform. 0x98 is unassigned and maps to U+FFFD.
    private static let cp1251High: [UInt32] = [
        0x0402, 0x0403, 0x201A, 0x0453, 0x201E, 0x2026, 0x2020, 0x2021,
        0x20AC, 0x2030, 0x0409, 0x2039, 0x040A, 0x040C, 0x040B, 0x040F,
        0x0452, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
        0xFFFD, 0x2122, 0x0459, 0x203A, 0x045A, 0x045C, 0x045B, 0x045F,
        0x00A0, 0x040E, 0x045E, 0x0408, 0x00A4, 0x0490, 0x00A6, 0x00A7,
        0x0401, 0x00A9, 0x0404, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x0407,
        0x00B0, 0x00B1, 0x0406, 0x0456, 0x0491, 0x00B5, 0x00B6, 0x00B7,
        0x0451, 0x2116, 0x0454, 0x00BB, 0x0458, 0x0405, 0x0455, 0x0457,
    ]

    static func windows1251(_ data: Data) -> String? {
        var scalars = String.UnicodeScalarView()
        for byte in data {
            let value: UInt32
            switch byte {
            case 0x00..<0x80: value = UInt32(byte)
            case 0x80..<0xC0: value = cp1251High[Int(byte) - 0x80]
            default: value = 0x0410 + UInt32(byte) - 0xC0
            }
            guard let scalar = Unicode.Scalar(value) else { return nil }
            scalars.append(scalar)
        }
        return String(scalars)
    }

    /// Windows-1251 decodes any byte string. Only trust it when whole words come out Russian/Ukrainian:
    /// a word of two or more Cyrillic letters with no Latin letter in it. A lone lookalike ("48×40" -> "48Ч40",
    /// "€100" -> "Ђ100") or a Latin word with one accented letter ("été" -> "йtй") is Windows-1252, not 1251.
    private static func looksCyrillic(_ text: String) -> Bool {
        var cyrillicWords = 0
        var mixedWords = 0
        var cyrillic = 0
        var latin = 0
        func flush() {
            if cyrillic >= 2 && latin == 0 { cyrillicWords += 1 } else if cyrillic > 0 && latin > 0 { mixedWords += 1 }
            cyrillic = 0
            latin = 0
        }
        for scalar in text.unicodeScalars {
            if isRussianOrUkrainian(scalar) {
                cyrillic += 1
            } else if scalar.properties.isAlphabetic {
                latin += 1
            } else {
                flush()
            }
        }
        flush()
        return cyrillicWords > 0 && cyrillicWords > mixedWords
    }

    private static func isRussianOrUkrainian(_ scalar: Unicode.Scalar) -> Bool {
        (0x0410...0x044F).contains(scalar.value)
            || [0x0401, 0x0451, 0x0404, 0x0406, 0x0407, 0x0454, 0x0456, 0x0457, 0x0490, 0x0491].contains(scalar.value)
    }
}
