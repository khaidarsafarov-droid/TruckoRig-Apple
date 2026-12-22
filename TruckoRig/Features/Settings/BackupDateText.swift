import Foundation

/// Date label for a backup file (epoch milliseconds). A missing date stays blank-safe.
enum BackupDateText {
    static func text(_ exportedAt: Int64, locale: Locale = AppLocale.locale) -> String {
        guard exportedAt > 0 else { return String(localized: "settings.backup.dateUnknown") }
        return DateFormatCache.string(
            from: Date(timeIntervalSince1970: Double(exportedAt) / 1000),
            dateStyle: .medium,
            timeStyle: .short,
            locale: locale
        )
    }
}
