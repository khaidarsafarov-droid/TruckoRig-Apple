import Foundation

/// First worksheet tables of an `.xlsx` package.
///
/// Port of Android `XlsxWorkbookReader`. Stored zip entries are read here. Deflated workbooks
/// (what Excel writes) come in already unzipped, as name/XML pairs.
public enum XlsxTableReader {

    /// Nil when the package is deflated or not a zip. Empty when it has no sheet.
    public static func primaryTable(data: Data) -> [[String]]? {
        guard let files = ZipStore.storedFiles(in: data) else { return nil }
        let named = files.compactMap { file -> (String, String)? in
            guard let text = String(data: file.data, encoding: .utf8) else { return nil }
            return (file.name, text)
        }
        return primaryTable(files: named)
    }

    /// The sheet whose header recognises the most fuel columns. Ties go to the larger sheet.
    public static func primaryTable(files: [(name: String, xml: String)]) -> [[String]] {
        let shared = files.first { $0.name == "xl/sharedStrings.xml" }.map { parseSharedStrings($0.xml) } ?? []
        let sheets = files
            .filter { $0.name.hasPrefix("xl/worksheets/sheet") && $0.name.hasSuffix(".xml") }
            .sorted { $0.name < $1.name }
            .map { parseSheet($0.xml, sharedStrings: shared) }
            .filter { !$0.isEmpty }
        return sheets.max { lhs, rhs in
            let left = DieselSpreadsheetParser.headerQuality(lhs)
            let right = DieselSpreadsheetParser.headerQuality(rhs)
            if left != right { return left < right }
            return lhs.count < rhs.count
        } ?? []
    }

    static func parseSharedStrings(_ xml: String) -> [String] {
        var items: [String] = []
        for chunk in capture(xml, pattern: #"<si\b[^>]*>(.*?)</si>"#) {
            let text = capture(chunk, pattern: #"<t(?:\s[^>]*)?>(.*?)</t>"#).map(unescapeXML).joined()
            items.append(text)
        }
        return items
    }

    static func parseSheet(_ xml: String, sharedStrings: [String]) -> [[String]] {
        parseSheetRows(xml, sharedStrings: sharedStrings)
    }

    private static func parseSheetRows(_ xml: String, sharedStrings: [String]) -> [[String]] {
        var rows: [(Int, [Int: String])] = []
        let ns = xml as NSString
        guard let rowRegex = try? NSRegularExpression(
            pattern: #"<row\b([^>]*)>(.*?)</row>"#,
            options: [.dotMatchesLineSeparators]
        ) else {
            return []
        }
        let cellRegex = try? NSRegularExpression(
            pattern: #"<c\b([^>]*)>(.*?)</c>"#,
            options: [.dotMatchesLineSeparators]
        )
        let matches = rowRegex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            guard match.numberOfRanges >= 3 else { continue }
            let attrs = ns.substring(with: match.range(at: 1))
            let inner = ns.substring(with: match.range(at: 2))
            guard let rowNumber = firstInt(attrs, #"r="(\d+)""#) else { continue }
            var cells: [Int: String] = [:]
            let innerNS = inner as NSString
            let cellMatches = cellRegex?.matches(in: inner, range: NSRange(location: 0, length: innerNS.length)) ?? []
            for cell in cellMatches {
                guard cell.numberOfRanges >= 3 else { continue }
                let cellAttrs = innerNS.substring(with: cell.range(at: 1))
                let cellInner = innerNS.substring(with: cell.range(at: 2))
                guard let ref = firstMatch(cellAttrs, #"r="([A-Za-z]+)(\d+)""#, groups: 2),
                      let letters = ref.first else { continue }
                let column = columnIndex(letters)
                let type = firstMatch(cellAttrs, #"t="([^"]+)""#)?.first
                let value = firstMatch(cellInner, #"<v>(.*?)</v>"#)?.first
                    ?? firstMatch(cellInner, #"<t(?:\s[^>]*)?>(.*?)</t>"#)?.first
                guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let text: String
                if type == "s", let index = Int(value), sharedStrings.indices.contains(index) {
                    text = sharedStrings[index]
                } else if type == "inlineStr" {
                    text = unescapeXML(value)
                } else {
                    text = value
                }
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { cells[column] = trimmed }
            }
            if !cells.isEmpty { rows.append((rowNumber, cells)) }
        }
        guard !rows.isEmpty else { return [] }
        let maxColumn = rows.map { $0.1.keys.max() ?? 0 }.max() ?? 0
        return rows.sorted { $0.0 < $1.0 }.map { _, cells in
            (0...maxColumn).map { cells[$0] ?? "" }
        }
    }

    static func columnIndex(_ letters: String) -> Int {
        var index = 0
        for scalar in letters.uppercased().unicodeScalars {
            guard scalar.value >= 65, scalar.value <= 90 else { continue }
            index = index * 26 + Int(scalar.value - 64)
        }
        return index - 1
    }

    private static func capture(_ xml: String, pattern: String, groups: Int = 1) -> [String] {
        firstMatches(xml, pattern, group: groups == 1 ? 1 : 1)
    }

    private static func firstInt(_ text: String, _ pattern: String) -> Int? {
        firstMatch(text, pattern)?.first.flatMap(Int.init)
    }

    private static func firstMatch(_ text: String, _ pattern: String, groups: Int = 1) -> [String]? {
        let results = firstMatches(text, pattern, group: 1, extraGroups: groups)
        return results.isEmpty ? nil : results
    }

    private static func firstMatches(_ text: String, _ pattern: String, group: Int, extraGroups: Int = 1) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: pattern,
            options: [.dotMatchesLineSeparators]
        ) else { return [] }
        let ns = text as NSString
        if extraGroups > 1 {
            let fullRange = NSRange(location: 0, length: ns.length)
            guard let match = regex.firstMatch(in: text, range: fullRange) else { return [] }
            return (1...extraGroups).map { index in
                guard match.numberOfRanges > index, match.range(at: index).location != NSNotFound else { return "" }
                return ns.substring(with: match.range(at: index))
            }
        }
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard match.numberOfRanges > group, match.range(at: group).location != NSNotFound else { return nil }
            return ns.substring(with: match.range(at: group))
        }
    }

    private static func unescapeXML(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
    }
}
