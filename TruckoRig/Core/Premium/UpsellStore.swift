import Foundation

/// Remembers which trial touches were already shown, per journal.
struct UpsellStore {
    private let defaults: UserDefaults
    private let prefix: String

    init(scope: AccountScope, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.prefix = "truckorig.\(scope.storeKey).upsell"
    }

    func load() -> UpsellRecord {
        let last = defaults.object(forKey: prefix + ".last") as? Double
        let handled = defaults.stringArray(forKey: prefix + ".handled") ?? []
        return UpsellRecord(
            lastShownAt: last.map { Date(timeIntervalSince1970: $0) },
            handled: Set(handled)
        )
    }

    func save(_ record: UpsellRecord) {
        if let last = record.lastShownAt {
            defaults.set(last.timeIntervalSince1970, forKey: prefix + ".last")
        }
        // Keep the list short: week keys pile up over the years.
        let kept = record.handled.sorted().suffix(60)
        defaults.set(Array(kept), forKey: prefix + ".handled")
    }

    func markShown(_ key: String, now: Date = Date()) {
        var record = load()
        record.handled.insert(key)
        record.lastShownAt = now
        save(record)
    }

    var shownTouches: Set<TrialTouch> {
        let handled = load().handled
        return Set(TrialTouch.allCases.filter { handled.contains($0.key) })
    }
}
