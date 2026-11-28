import Foundation

/// Where a stop sits in the trip. Pickup/delivery are the first/last stop; everything between is intermediate.
public enum StopRole: String, Sendable { case pickup, intermediate, delivery }

/// How the appointment time is meant: an exact time, a window, first-come-first-served, before or after a time.
public enum TimeKind: String, Sendable { case exact, window, fcfs, before, after }

/// One stop with everything the text says about it.
public struct StopDetail: Equatable, Sendable {
    public var role: StopRole
    /// Relay hub code such as BFI4, PDX9, GEG1.
    public var facilityCode: String?
    public var street: String?
    public var city: String
    public var state: String
    public var zip: String?
    /// ISO date (yyyy-MM-dd).
    public var date: String?
    /// "HH:mm" 24-hour clocks.
    public var timeStart: String?
    public var timeEnd: String?
    public var timeKind: TimeKind?

    public init(role: StopRole = .intermediate, facilityCode: String? = nil, street: String? = nil, city: String,
                state: String, zip: String? = nil, date: String? = nil, timeStart: String? = nil,
                timeEnd: String? = nil, timeKind: TimeKind? = nil) {
        self.role = role
        self.facilityCode = facilityCode
        self.street = street
        self.city = city
        self.state = state
        self.zip = zip
        self.date = date
        self.timeStart = timeStart
        self.timeEnd = timeEnd
        self.timeKind = timeKind
    }

    /// "BFI4 — Kent, WA" for Relay hubs, "Phoenix, AZ" otherwise.
    public var displayLocation: String {
        let place = state.isEmpty ? city : "\(city), \(state)"
        guard let code = facilityCode, !code.isEmpty else { return place }
        return "\(code) — \(place)"
    }

    /// "2026-12-01 ≤ 10:00", "2026-11-29 08:00–14:00 FCFS", "11:00"; nil when the stop has no date or time.
    public var windowSummary: String? {
        var time: String?
        switch timeKind {
        case .before: time = timeEnd.map { "≤ \($0)" }
        case .after: time = timeStart.map { "≥ \($0)" }
        case .fcfs: time = "FCFS " + [timeStart, timeEnd].compactMap { $0 }.joined(separator: "–")
        default: time = [timeStart, timeEnd].compactMap { $0 }.joined(separator: "–")
        }
        let parts = [date, time?.trimmingCharacters(in: .whitespaces)].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

/// Reference numbers that are not the load id. PU# is shown as a hint only.
public struct LoadReferences: Equatable, Sendable {
    public var pickupNumber: String?
    public var bolNumber: String?
    public var poNumber: String?
    public var apptNumber: String?

    public init(pickupNumber: String? = nil, bolNumber: String? = nil, poNumber: String? = nil,
                apptNumber: String? = nil) {
        self.pickupNumber = pickupNumber
        self.bolNumber = bolNumber
        self.poNumber = poNumber
        self.apptNumber = apptNumber
    }

    public var isEmpty: Bool { pickupNumber == nil && bolNumber == nil && poNumber == nil && apptNumber == nil }
}

public enum DetailWarning: String, Sendable {
    case deliveryBeforePickup = "DELIVERY_BEFORE_PICKUP"
    /// The only id in the text is the pickup number, so it was used as the load id: the driver should check it.
    case pickupNumberUsedAsId = "PICKUP_NUMBER_USED_AS_ID"
}

/// The parts of a pasted load beyond the flat form fields. Nothing here is stored yet; the review card shows it.
public struct LoadDetails: Equatable, Sendable {
    public var references = LoadReferences()
    public var stops: [StopDetail] = []
    public var weightLbs: Int?
    public var equipment: String?
    public var warnings: Set<DetailWarning> = []

    public init() {}
}
