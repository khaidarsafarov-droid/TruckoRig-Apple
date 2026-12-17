import Foundation

/// Pickup alarms the driver chose after saving a load (area 1 parity 10), kept like Android
/// LoadAlarmStore so an edit or a document attach re-arms the chosen time instead of a silent one.
enum PickupAlarmStore {
    struct Entry: Codable, Equatable {
        var triggerAt: Date
        var pickup: Date
    }

    private static let key = "pickupAlarms.chosen"

    static func put(_ entry: Entry, loadID: UUID, defaults: UserDefaults = .standard) {
        var all = load(defaults)
        all[loadID.uuidString] = entry
        save(all, defaults)
    }

    static func get(loadID: UUID, defaults: UserDefaults = .standard) -> Entry? {
        load(defaults)[loadID.uuidString]
    }

    static func remove(loadID: UUID, defaults: UserDefaults = .standard) {
        var all = load(defaults)
        guard all.removeValue(forKey: loadID.uuidString) != nil else { return }
        save(all, defaults)
    }

    private static func load(_ defaults: UserDefaults) -> [String: Entry] {
        guard let data = defaults.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    private static func save(_ all: [String: Entry], _ defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(all), forKey: key)
    }
}
