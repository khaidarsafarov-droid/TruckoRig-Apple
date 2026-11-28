import Foundation

/// Broker header/footer address lines (`Broker: ...`, `Remit to:`, `Bill to:`, `PO Box`, `MC#`, `DOT#`).
/// The broker's own office city must never become a pickup or delivery. Used only for the last-resort
/// "first and last city" guess, never on labelled stop sections. Port of Android `BrokerAddressLines` (#526).
enum BrokerAddressLines {
    /// Line starts that introduce the broker's own address; the address may continue on the next line.
    private static let header = Rx(
        "^\\W*(?:broker|billing|bill\\s+to|remit(?:\\s+(?:to|payment|invoices?))?|send\\s+invoices?(?:\\s+to)?|" +
            "invoices?\\s+to|corporate\\s+office|headquarters)\\b[^:\\n]{0,40}:"
    )
    /// Address fragments that are the broker's wherever they sit on a line.
    private static let inline = Rx("\\bp\\.?\\s*o\\.?\\s*box\\s+\\d|\\b(?:mc|dot)\\s*#\\s*\\d")

    /// `text` without broker address lines (a header line, the line after it, and PO Box / MC# / DOT# lines).
    static func strip(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        return lines.indices.filter { index in
            let previous = index > 0 ? lines[index - 1] : ""
            return !header.containsMatch(in: lines[index]) && !inline.containsMatch(in: lines[index])
                && !header.containsMatch(in: previous)
        }.map { lines[$0] }.joined(separator: "\n")
    }

    /// What `find` reads outside broker address lines when that still leaves two; otherwise all of it.
    static func preferNonBroker<T>(_ text: String, _ find: (String) -> [T]) -> [T] {
        let outside = find(strip(text))
        return outside.count >= 2 ? outside : find(text)
    }
}
