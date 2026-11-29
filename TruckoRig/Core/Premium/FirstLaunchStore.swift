import Foundation
import Security

/// First-launch date: the start of the 14-day in-app trial (`first_launch_timestamp`).
///
/// Kept in the Keychain (this device only), which iOS keeps across a delete and reinstall, so
/// reinstalling does not start a new open week. A copy in `UserDefaults` covers a Keychain error.
struct FirstLaunchStore {
    static let service = "com.truckorig.premium.first-launch"
    static let account = "first_launch"
    static let defaultsKey = "truckorig.premium.firstLaunchAt"

    var defaults: UserDefaults = .standard

    /// Reads the recorded date, or records `now` on the very first launch.
    func ensure(now: Date = Date()) -> Date {
        if let stored = read() {
            defaults.set(stored.timeIntervalSince1970, forKey: Self.defaultsKey)
            return stored
        }
        let local = defaults.double(forKey: Self.defaultsKey)
        let start = local > 0 ? Date(timeIntervalSince1970: local) : now
        write(start)
        defaults.set(start.timeIntervalSince1970, forKey: Self.defaultsKey)
        return start
    }

    /// Moves the stored start earlier (a restored backup started the trial before). Never later.
    func lower(to date: Date) {
        if let stored = read(), stored <= date { return }
        let data = Data(String(date.timeIntervalSince1970).utf8)
        let status = SecItemUpdate(baseQuery() as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound { write(date) }
        defaults.set(date.timeIntervalSince1970, forKey: Self.defaultsKey)
    }

    private func read() -> Date? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let text = String(data: data, encoding: .utf8),
              let seconds = Double(text), seconds > 0 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    private func write(_ date: Date) {
        var query = baseQuery()
        query[kSecValueData as String] = Data(String(date.timeIntervalSince1970).utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        _ = SecItemAdd(query as CFDictionary, nil)
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account,
        ]
    }
}
