import Foundation

/// Which state a load counts for: pickup (outbound) or delivery (inbound).
public enum RateMapDirection: String, CaseIterable, Sendable {
    case outbound
    case inbound

    public var key: String { rawValue }

    public init(key: String?) {
        self = RateMapDirection(rawValue: Self.normalized(key)) ?? .outbound
    }
}

/// Calendar period of the map; default `month`.
public enum RateMapPeriod: String, CaseIterable, Sendable {
    case week
    case month
    case quarter
    case ytd
    case all

    public var key: String { rawValue }

    public init(key: String?) {
        self = RateMapPeriod(rawValue: RateMapDirection.normalized(key)) ?? .month
    }
}

/// $/mi basis: all miles (loaded + deadhead, matches My numbers RPM) or loaded only.
public enum RateMapMilesBasis: String, CaseIterable, Sendable {
    case allMiles = "all_miles"
    case loadedOnly = "loaded_only"

    public var key: String { rawValue }

    public init(key: String?) {
        self = RateMapMilesBasis(rawValue: RateMapDirection.normalized(key)) ?? .allMiles
    }
}

extension RateMapDirection {
    static func normalized(_ raw: String?) -> String {
        raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
    }
}

/// Saved Rate map choices (per user; backup `rateMapPrefs`), Android `RateMapPrefs`.
public struct RateMapPrefs: Equatable, Sendable {
    public var direction: RateMapDirection
    public var period: RateMapPeriod
    public var milesBasis: RateMapMilesBasis
    /// Two-letter uppercase state code, or nil.
    public var selectedState: String?

    public init(
        direction: RateMapDirection = .outbound,
        period: RateMapPeriod = .month,
        milesBasis: RateMapMilesBasis = .allMiles,
        selectedState: String? = nil
    ) {
        self.direction = direction
        self.period = period
        self.milesBasis = milesBasis
        self.selectedState = Self.stateCode(selectedState)
    }

    /// Trimmed, uppercased, kept only when it is two letters long (Android `BackupRateMapPrefs.toPrefs`).
    public static func stateCode(_ raw: String?) -> String? {
        guard let code = raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), code.count == 2 else {
            return nil
        }
        return code
    }
}
