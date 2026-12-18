import Foundation

/// One parsed or hand-edited stop, before it becomes a SwiftData `Stop`.
public struct StopDraft: Equatable, Hashable, Sendable, Identifiable {
    /// Stable row identity for the editor. Two stops with the same text stay distinct rows.
    /// Equality ignores it so a parsed stop still matches a hand-built one.
    public var id: UUID
    public var type: StopType
    public var stopNumber: Int
    /// Relay `PU#` code of the leg this stop belongs to.
    public var puNumber: String?
    public var note: String?
    /// Relay warehouse code, e.g. `SWF2`.
    public var facility: String?
    public var fullAddress: String
    public var city: String
    public var state: String
    public var zip: String
    /// Original schedule text as printed by Relay, e.g. `07/06 08:00 EDT`.
    public var scheduledTimeRaw: String
    /// `scheduledTimeRaw` resolved to an instant, honouring the printed timezone when known.
    public var scheduledTime: Date?
    /// Calendar day exactly as printed (`YYYY-MM-DD`), independent of the device timezone.
    ///
    /// Week attribution uses this so a driver crossing timezones never sees a load jump days.
    public var localDay: String?
    /// Timezone abbreviation trailing the schedule text, e.g. `EDT`.
    public var timezone: String

    public init(
        type: StopType,
        stopNumber: Int = 0,
        puNumber: String? = nil,
        note: String? = nil,
        facility: String? = nil,
        fullAddress: String = "",
        city: String = "",
        state: String = "",
        zip: String = "",
        scheduledTimeRaw: String = "",
        scheduledTime: Date? = nil,
        localDay: String? = nil,
        timezone: String = "",
        id: UUID = UUID()
    ) {
        self.id = id
        self.type = type
        self.stopNumber = stopNumber
        self.puNumber = puNumber
        self.note = note
        self.facility = facility
        self.fullAddress = fullAddress
        self.city = city
        self.state = state
        self.zip = zip
        self.scheduledTimeRaw = scheduledTimeRaw
        self.scheduledTime = scheduledTime
        self.localDay = localDay
        self.timezone = timezone
    }

    /// One place line. A city that already ends with the state is not written twice,
    /// and `City, ST ZIP` replaces the shorter `City, ST` instead of sitting under it.
    public var cityState: String {
        Self.placeLine(city: city, state: state, fullAddress: fullAddress)
    }

    public static func placeLine(city: String, state: String, fullAddress: String) -> String {
        let cityTrim = city.trimmingCharacters(in: .whitespacesAndNewlines)
        let stateTrim = state.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = fullAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let line: String
        if cityTrim.isEmpty && stateTrim.isEmpty {
            line = ""
        } else if stateTrim.isEmpty || Self.cityAlreadyShows(stateTrim, in: cityTrim) {
            line = cityTrim.isEmpty ? stateTrim : cityTrim
        } else if cityTrim.isEmpty {
            line = stateTrim
        } else {
            line = "\(cityTrim), \(stateTrim)"
        }
        if address.isEmpty { return line }
        if line.isEmpty || address.hasPrefix(line) { return address }
        if line.hasPrefix(address) { return line }
        return line
    }

    /// Rebuilds the stored fullAddress from edited city, state and ZIP so stale parsed addresses
    /// never linger after the driver edits a stop's location.
    public static func rebuiltAddress(city: String, state: String, zip: String) -> String {
        let base = placeLine(city: city, state: state, fullAddress: "")
        let zipTrim = zip.trimmingCharacters(in: .whitespacesAndNewlines)
        if zipTrim.isEmpty { return base }
        if base.isEmpty { return zipTrim }
        return "\(base) \(zipTrim)"
    }

    private static func cityAlreadyShows(_ state: String, in city: String) -> Bool {
        let upperCity = city.uppercased()
        let upperState = state.uppercased()
        return upperCity == upperState
            || upperCity.hasSuffix(", \(upperState)")
            || upperCity.hasSuffix(" \(upperState)")
    }

    public static func == (lhs: StopDraft, rhs: StopDraft) -> Bool {
        lhs.type == rhs.type
            && lhs.stopNumber == rhs.stopNumber
            && lhs.puNumber == rhs.puNumber
            && lhs.note == rhs.note
            && lhs.facility == rhs.facility
            && lhs.fullAddress == rhs.fullAddress
            && lhs.city == rhs.city
            && lhs.state == rhs.state
            && lhs.zip == rhs.zip
            && lhs.scheduledTimeRaw == rhs.scheduledTimeRaw
            && lhs.scheduledTime == rhs.scheduledTime
            && lhs.localDay == rhs.localDay
            && lhs.timezone == rhs.timezone
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(type)
        hasher.combine(stopNumber)
        hasher.combine(puNumber)
        hasher.combine(note)
        hasher.combine(facility)
        hasher.combine(fullAddress)
        hasher.combine(city)
        hasher.combine(state)
        hasher.combine(zip)
        hasher.combine(scheduledTimeRaw)
        hasher.combine(scheduledTime)
        hasher.combine(localDay)
        hasher.combine(timezone)
    }
}

/// Printed stop zones, shortened to ET / CT / MT / PT.
public enum USTimeZoneLabel {
    public static func shortLabel(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return nil }
        let upper = token.uppercased().replacingOccurrences(of: " ", with: "")
        switch upper {
        case "ET", "EST", "EDT", "AMERICA/NEW_YORK", "AMERICA/DETROIT", "AMERICA/INDIANA/INDIANAPOLIS":
            return "ET"
        case "CT", "CST", "CDT", "AMERICA/CHICAGO":
            return "CT"
        case "MT", "MST", "MDT", "AMERICA/DENVER", "AMERICA/PHOENIX", "AMERICA/BOISE":
            return "MT"
        case "PT", "PST", "PDT", "AMERICA/LOS_ANGELES":
            return "PT"
        default:
            if upper.contains("NEW_YORK") || upper.contains("EASTERN") { return "ET" }
            if upper.contains("CHICAGO") || upper.contains("CENTRAL") { return "CT" }
            if upper.contains("DENVER") || upper.contains("MOUNTAIN") || upper.contains("PHOENIX") { return "MT" }
            if upper.contains("LOS_ANGELES") || upper.contains("PACIFIC") { return "PT" }
            return nil
        }
    }
}
