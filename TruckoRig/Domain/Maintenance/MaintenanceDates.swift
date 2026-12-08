import Foundation

/// Medium dates for cards. Storage stays `YYYY-MM-DD`.
public enum MaintenanceDates {
    public static func localized(_ iso: String, locale: Locale, calendar: Calendar) -> String {
        guard let day = MaintenanceMileage.parseDay(String(iso.prefix(10)), calendar: calendar) else {
            return String(iso.prefix(10))
        }
        return format(day, locale: locale, calendar: calendar)
    }

    public static func localized(millis: Int64, locale: Locale, calendar: Calendar) -> String {
        format(Date(timeIntervalSince1970: Double(millis) / 1_000), locale: locale, calendar: calendar)
    }

    private static func format(_ date: Date, locale: Locale, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}
