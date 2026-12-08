import Foundation

/// The receipt photo that is on disk but not saved as a visit yet.
///
/// The path survives the camera sheet and a process kill. The next time Maintenance opens,
/// the photo is offered again instead of being dropped.
struct PendingMaintenanceReceipt: Equatable, Codable {
    var path: String
    var visitIDs: [String]
    var createdAt: Int64?
}

enum PendingReceiptStore {
    private static let key = "truckorig.maintenance.pendingReceipt"

    static func load() -> PendingMaintenanceReceipt? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PendingMaintenanceReceipt.self, from: data)
    }

    static func save(_ receipt: PendingMaintenanceReceipt) {
        guard let data = try? JSONEncoder().encode(receipt) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
