import Foundation

/// Rate lines that leave no doubt, read before any heuristic: a revised rate (`NEW RATE: $1,495.00`) beats the
/// previous one, an explicit total (`Total USD $1,210.00`, `Total pay $1,435.00 (Rate includes tarp fee)`) beats a
/// line item such as `Flat Rate $900.00`, and a currency-labelled rate (`Rate: CAD $1485.00`) beats a bare number.
/// Port of Android `RateSignals`.
enum RateSignals {
    private static let amount = "(\\d{1,3}(?:,\\d{3})+(?:\\.\\d{1,2})?|\\d+(?:\\.\\d{1,2})?)"
    private static let revised = Rx(
        "(?m)^[\\t *>-]*(?:new|revised|updated|corrected|final)\\s+(?:total\\s+|carrier\\s+)?(?:rate|pay)\\b" +
            "[\\t :=\\-]*(?:usd|cad|us\\$)?\\s*\\$?\\s*" + amount
    )
    private static let total = Rx(
        "(?m)^[\\t *>-]*total(?:[\\t ]+(?:pay(?:out)?|rate|amount|carrier[\\t ]+pay|due|charges?))?[\\t :=\\-]*" +
            "(?:usd|cad)?[\\t ]*\\$[\\t ]*" + amount
    )
    private static let currencyRate = Rx("(?m)^[\\t *>-]*rate[\\t ]*:[\\t ]*(?:usd|cad)[\\t ]*\\$?[\\t ]*" + amount)
    private static let previousLine = Rx("\\b(?:previous|prior|original|old|voided|superseded)\\b")

    /// The rate a revised / total / currency line states; nil when the text has none of them.
    static func explicitRate(_ text: String) -> Double? {
        for (index, pattern) in [revised, total, currencyRate].enumerated() {
            for m in pattern.matches(in: text) {
                if index > 0 && previousLine.containsMatch(in: String(text[m.range])) { continue }
                if let value = Double(m.groupOrEmpty(1).replacingOccurrences(of: ",", with: "")),
                   (100...50_000).contains(value) {
                    return value
                }
            }
        }
        return nil
    }
}
