import Foundation

/// Date strings pulled off receipts and settlements.
///
/// Ports the Android `ParseUtils.normalizeDate` / `normalizeTextMonthDate` paths that receipts use.
/// A missing year uses `defaultYear` (the load parser still owns Relay's year repair).
public enum ReceiptDateParser {

    public static func normalize(
        _ raw: String?,
        defaultYear: Int = Calendar.current.component(.year, from: Date()),
        preferDayFirst: Bool = false
    ) -> String {
        StrictDateCore.parse(raw, defaultYear: defaultYear, preferDayFirst: preferDayFirst)?.iso ?? ""
    }

    public static func textMonth(_ raw: String, defaultYear: Int) -> String {
        StrictDateCore.parse(raw, defaultYear: defaultYear)?.iso ?? ""
    }
}
