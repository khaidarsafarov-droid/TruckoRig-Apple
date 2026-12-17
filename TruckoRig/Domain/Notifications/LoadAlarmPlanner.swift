import Foundation

/// Pure decisions for offering and choosing a pickup alarm, matching Android LoadAlarmPlanner
/// (area 1 parity 10): after a new load is saved with a pickup still ahead, the driver picks
/// 2 h before, 1 h before, a custom time, or no alarm. Nothing is scheduled silently.
public enum LoadAlarmPlanner {
    public static let hour: TimeInterval = 3600

    public enum Preset: Int, CaseIterable, Sendable {
        case twoHours = 2
        case oneHour = 1

        public var hoursBefore: Int { rawValue }
    }

    public struct Offer: Equatable, Sendable {
        public let pickup: Date
        public let availablePresets: [Preset]
    }

    /// The pickup the offer counts from: the earliest pickup stop time, else the start of the
    /// pickup day (stored pickup date, else the load date), like Android getFirstPickUpMillis.
    public static func pickupInstant(
        firstPickupStop: Date?,
        pickupDate: String?,
        loadDate: String?,
        timeZone: TimeZone = .current
    ) -> Date? {
        if let firstPickupStop { return firstPickupStop }
        let day = [pickupDate, loadDate]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { $0.count >= 10 }
            .flatMap { FinanceDate(iso: String($0.prefix(10))) }
        guard let day else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.startOfDay(for: day.noon(in: timeZone))
    }

    /// An offer only when the pickup is strictly in the future. Presets whose time already passed
    /// are left out; a custom time stays possible.
    public static func buildOffer(pickup: Date?, now: Date = Date()) -> Offer? {
        guard let pickup, pickup > now else { return nil }
        let presets = Preset.allCases.filter {
            isValid(trigger: trigger(pickup: pickup, preset: $0), pickup: pickup, now: now)
        }
        return Offer(pickup: pickup, availablePresets: presets)
    }

    public static func trigger(pickup: Date, preset: Preset) -> Date {
        pickup.addingTimeInterval(-Double(preset.hoursBefore) * hour)
    }

    /// Strictly after now and strictly before the pickup.
    public static func isValid(trigger: Date, pickup: Date, now: Date = Date()) -> Bool {
        trigger > now && trigger < pickup
    }
}
