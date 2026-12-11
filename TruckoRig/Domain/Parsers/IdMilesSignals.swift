import Foundation

/// Load id and loaded miles the layered parsers missed: `Груз №35978246`, `Рейс 55437576`, `Yuk 72273303`,
/// `Order: 98204869`, an id column under an `Order #` / `Load#` table header, `Милі: 1006`, `Mil: 1405`,
/// `Loaded miles: 681` (not the total with deadhead) and a fuel surcharge billed per mile. OCR words that mix
/// Cyrillic look-alikes into Latin (`Lоаd`, `Мilеs`) are folded first. Port of Android `IdMilesSignals`.
enum IdMilesSignals {
    private static let labeledId = Rx(
        "(?m)^[\\t ]*(?:груз|рейс|заказ|yuk|reys|carga|viaje|load|order|trip)[\\t ]*(?:№|#|no\\.?|id|number)?" +
            "[\\t ]*[:\\-]?[\\t ]*([A-Z0-9][A-Z0-9\\-]{4,19})\\b"
    )
    private static let idHeader = Rx("^(?:order|load|trip)\\s*(?:#|no\\.?|id|number)$")
    private static let loadedMiles = Rx("\\bloaded\\s+miles?\\s*[:\\-]?\\s*(\\d[\\d,]*(?:\\.\\d+)?)")
    private static let labeledMiles = Rx(
        "(?m)(?<![\\p{L}])(?:miles?|millas|mil|мили|милі|миль|mi)[\\t ]*[:\\-–—][\\t ]*(\\d[\\d,]*(?:\\.\\d+)?)"
    )
    /// `MI-59`, `mi - 59`, `MI–59`: a Michigan highway, not a miles label (any case, spaced or en/em dash).
    private static let michiganHighway = Rx("^mi[\\t ]*[-–—]")
    private static let fscPerMile = Rx("fuel\\s*surcharge\\s*\\|\\s*(\\d[\\d,]*)\\s*\\|\\s*miles?\\b")
    private static let homoglyphs: [Character: Character] = [
        "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x", "і": "i",
        "А": "A", "В": "B", "Е": "E", "К": "K", "М": "M", "Н": "H", "О": "O", "Р": "P",
        "С": "C", "Т": "T", "Х": "X", "І": "I",
    ]

    /// Folds Cyrillic look-alikes to Latin only inside words that already contain Latin letters.
    static func foldMixedScript(_ text: String) -> String {
        var out = ""
        var word = ""
        func flush() {
            let latin = word.contains { $0.isASCII && $0.isLetter }
            out += latin && word.contains(where: { homoglyphs[$0] != nil })
                ? String(word.map { homoglyphs[$0] ?? $0 }) : word
            word = ""
        }
        for char in text {
            if char.isLetter { word.append(char) } else { flush(); out.append(char) }
        }
        flush()
        return out
    }

    static func loadId(_ raw: String) -> String? {
        let text = foldMixedScript(raw)
        if let id = labeledId.matches(in: text).map({ $0.groupOrEmpty(1).uppercased() })
            .first(where: { $0.filter(\.isNumber).count >= 4 }) {
            return id
        }
        return idUnderHeader(text)
    }

    /// `Order # Total Weight …` then `17944390 44000.00 …`: the token in the id column of the next row.
    private static func idUnderHeader(_ text: String) -> String? {
        let lines = text.components(separatedBy: "\n")
        guard lines.count > 1 else { return nil }
        for index in 0..<(lines.count - 1) {
            let tokens = lines[index].split(whereSeparator: \.isWhitespace).map(String.init)
            var merged: [String] = []
            for token in tokens {
                if token == "#", let last = merged.popLast() {
                    merged.append(last + " #")
                } else {
                    merged.append(token)
                }
            }
            guard let column = merged.firstIndex(where: { idHeader.containsMatch(in: $0) }) else { continue }
            let row = lines[index + 1].split(whereSeparator: \.isWhitespace).map(String.init)
            guard column < row.count else { continue }
            let value = row[column]
            if (5...20).contains(value.count) && value.allSatisfy(\.isNumber) { return value }
        }
        return nil
    }

    /// Miles stated by a label; `loaded` is true when the text names loaded miles explicitly.
    static func miles(_ raw: String) -> (value: Double, loaded: Bool)? {
        let text = foldMixedScript(raw)
        if let value = loadedMiles.firstMatch(in: text).flatMap({ parse($0.groupOrEmpty(1)) }) { return (value, true) }
        if let value = labeledMiles.matches(in: text).lazy.compactMap({ match -> Double? in
            let slice = String(text[match.range])
            if michiganHighway.containsMatch(in: slice) { return nil }
            return parse(match.groupOrEmpty(1))
        }).first {
            return (value, false)
        }
        return fscPerMile.firstMatch(in: text).flatMap { parse($0.groupOrEmpty(1)) }.map { ($0, false) }
    }

    private static func parse(_ value: String) -> Double? {
        guard let number = Double(value.replacingOccurrences(of: ",", with: "")), (20...5_000).contains(number)
        else { return nil }
        return number
    }
}
