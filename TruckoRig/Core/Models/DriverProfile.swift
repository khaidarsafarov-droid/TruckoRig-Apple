import Foundation
import Observation

/// The driver and their truck. Exactly one row per account.
@Observable
final class DriverProfile: Identifiable {
    var id: UUID
    /// First and last name, stored as one string.
    var name: String?
    var truckModel: String?
    var truckYear: Int?
    var licensePlate: String?
    var homeState: String?
    /// Android `TruckType` raw value. Empty means Other.
    var truckType: String?
    var experienceYears: Int?
    var preferredLanguage: AppLanguage
    var weeklyGoal: Double
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String? = nil,
        truckModel: String? = nil,
        truckYear: Int? = nil,
        licensePlate: String? = nil,
        homeState: String? = nil,
        truckType: String? = nil,
        experienceYears: Int? = nil,
        preferredLanguage: AppLanguage = .system,
        weeklyGoal: Double = 0,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.truckModel = truckModel
        self.truckYear = truckYear
        self.licensePlate = licensePlate
        self.homeState = homeState
        self.truckType = truckType
        self.experienceYears = experienceYears
        self.preferredLanguage = preferredLanguage
        self.weeklyGoal = weeklyGoal
        self.updatedAt = updatedAt
    }

    /// Splits a stored `"First Last"` name. A single word stays the given name.
    var givenAndFamilyName: (given: String, family: String) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let space = trimmed.firstIndex(of: " ") else { return (given: trimmed, family: "") }
        let givenName = String(trimmed[..<space])
        let familyName = String(trimmed[trimmed.index(after: space)...]).trimmingCharacters(in: .whitespaces)
        return (given: givenName, family: familyName)
    }

    static func fullName(given: String, family: String) -> String? {
        [given, family]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .nonEmpty
    }

    var resolvedTruckType: ProfileTruckType { ProfileTruckType.resolve(truckType) }

    var truckDescription: String {
        let parts = [truckYear.map(String.init), truckModel].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }
}

/// Android `TruckType`. Other is the empty default and stays off the profile until chosen.
enum ProfileTruckType: String, CaseIterable, Identifiable {
    case flatbed
    case reefer
    case dryVan
    case tanker
    case other

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .flatbed: return "profile.truck.flatbed"
        case .reefer: return "profile.truck.reefer"
        case .dryVan: return "profile.truck.dryVan"
        case .tanker: return "profile.truck.tanker"
        case .other: return "profile.truck.other"
        }
    }

    var emoji: String {
        switch self {
        case .flatbed: return "📦"
        case .reefer: return "❄️"
        case .dryVan: return "🚛"
        case .tanker: return "🛢️"
        case .other: return "🛣️"
        }
    }

    static func resolve(_ raw: String?) -> ProfileTruckType {
        let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return .other }
        if let exact = ProfileTruckType(rawValue: text) { return exact }
        let lower = text.lowercased()
        let labels = [
            "flatbed": ProfileTruckType.flatbed,
            "reefer": ProfileTruckType.reefer,
            "dry van": ProfileTruckType.dryVan,
            "dryvan": ProfileTruckType.dryVan,
            "tanker": ProfileTruckType.tanker,
            "other": ProfileTruckType.other,
        ]
        return labels[lower] ?? .other
    }
}
