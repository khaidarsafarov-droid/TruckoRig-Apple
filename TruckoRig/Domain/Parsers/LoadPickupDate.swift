import Foundation

/// The real pickup day of a load (`load.pickupDate`). A rate con or BOL brought in as a document keeps
/// the pickup date printed in its first stop. Pickup alarms use it when no pickup time is known.
/// Same rule as Android `LoadPickupDate`.
public enum LoadPickupDate {
    /// The first stop's pickup date in `text`, or nil when the document has none.
    public static func fromDocument(_ text: String, today: Date = Date(), timeZone: TimeZone = .current) -> String? {
        PickupDateFinder.find(text, today: ParserDay(today, timeZone: timeZone)).map(\.iso)
    }

    /// `yyyy-MM-dd` when `raw` starts with a real calendar day, else nil.
    public static func valid(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let day = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(10))
        return FinanceDate(iso: day)?.iso
    }

    /// The day pickup alarms start from: the stored pickup date, else the load date.
    public static func alarmDay(pickupDate: String?, loadDate: String) -> String {
        valid(pickupDate) ?? loadDate
    }

    /// The pickup notification instant: only an exact pickup time that is still more than a minute
    /// ahead. A day without a time no longer rings at 00:00, and a past pickup never fires a phantom
    /// alarm right away (GB-138 7.4).
    public static func notificationInstant(firstPickupAt: Date?, now: Date = Date()) -> Date? {
        guard let firstPickupAt, firstPickupAt.timeIntervalSince(now) > 60 else { return nil }
        return firstPickupAt
    }

    /// When the pickup notification fires: the parsed pickup time, else the start of the pickup day
    /// (`alarmDay`: the stored pickup date, else the load date, like Android) while that is still ahead.
    /// Nil means no notification.
    public static func alarmInstant(
        firstPickupAt: Date?,
        pickupDate: String?,
        loadDate: String? = nil,
        now: Date = Date(),
        timeZone: TimeZone = .current
    ) -> Date? {
        if let firstPickupAt { return firstPickupAt }
        guard let day = (valid(pickupDate) ?? valid(loadDate)).flatMap(FinanceDate.init(iso:)) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = calendar.startOfDay(for: day.noon(in: timeZone))
        return start > now ? start : nil
    }
}
