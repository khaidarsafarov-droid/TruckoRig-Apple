import Foundation

/// Editable form state for a load, shared by the add and edit screens.
///
/// Kept free of persistence types so validation can be tested directly and so an invalid form
/// never reaches the database.
public struct LoadDraft: Equatable, Sendable {
    public var tripId: String
    public var date: Date
    public var totalRate: Double
    public var totalMiles: Double
    public var stops: [StopDraft]
    public var actualFinishDate: Date?
    public var isDispute: Bool
    public var disputeCompleted: Bool
    public var disputeResponseDate: Date?
    public var disputeAmount: Double?
    public var disputeApplyToLoad: Bool
    public var disputeAmountApplied: Bool
    public var equipmentType: String?
    public var deadheadMiles: Double
    public var rawMessage: String?
    /// Booking details (GB-138 1.12, Android Load.broker / pickupWindow / deliveryWindow). Blank = none.
    public var broker = ""
    /// Pickup appointment "HH:mm" or window "HH:mm-HH:mm", free text. Blank = none.
    public var pickupWindow = ""
    public var deliveryWindow = ""

    public init(
        tripId: String = "",
        date: Date = Date(),
        totalRate: Double = 0,
        totalMiles: Double = 0,
        stops: [StopDraft] = [],
        actualFinishDate: Date? = nil,
        isDispute: Bool = false,
        disputeCompleted: Bool = false,
        disputeResponseDate: Date? = nil,
        disputeAmount: Double? = nil,
        disputeApplyToLoad: Bool = false,
        disputeAmountApplied: Bool = false,
        equipmentType: String? = nil,
        deadheadMiles: Double = 0,
        rawMessage: String? = nil
    ) {
        self.tripId = tripId
        self.date = date
        self.totalRate = totalRate
        self.totalMiles = totalMiles
        self.stops = stops
        self.actualFinishDate = actualFinishDate
        self.isDispute = isDispute
        self.disputeCompleted = disputeCompleted
        self.disputeResponseDate = disputeResponseDate
        self.disputeAmount = disputeAmount
        self.disputeApplyToLoad = disputeApplyToLoad
        self.disputeAmountApplied = disputeAmountApplied
        self.equipmentType = equipmentType
        self.deadheadMiles = deadheadMiles
        self.rawMessage = rawMessage
    }

    public var drivenMiles: Double { totalMiles + max(0, deadheadMiles) }

    public init(parsed: ParsedLoad, fallbackDate: Date = Date()) {
        self.init(
            tripId: parsed.tripId,
            date: parsed.date ?? fallbackDate,
            totalRate: parsed.totalRate,
            totalMiles: parsed.totalMiles,
            stops: parsed.stops,
            rawMessage: parsed.rawMessage
        )
    }

    // MARK: - Derived

    public var pickups: [StopDraft] { stops.filter { $0.type == .pickup } }
    public var deliveries: [StopDraft] { stops.filter { $0.type == .delivery } }
    public var pointA: String { pickups.first?.cityState ?? "" }
    public var pointB: String { deliveries.last?.cityState ?? "" }
    public var ratePerMile: Double { RPMCalculator.ratePerMile(rate: totalRate, miles: drivenMiles) }

    /// Stops renumbered from 1 in their current order.
    public var normalizedStops: [StopDraft] {
        stops.enumerated().map { index, stop in
            var copy = stop
            copy.stopNumber = index + 1
            return copy
        }
    }

    /// Rewrites `stopNumber` to match the current array order, used after a drag or delete.
    public mutating func renumberStops() {
        stops = normalizedStops
    }

    // MARK: - Validation

    public enum ValidationError: Equatable, Sendable {
        case missingTripId
        case nonPositiveRate
        case negativeMiles
        case finishBeforeStart
    }

    public var validationErrors: [ValidationError] {
        var errors: [ValidationError] = []
        if !TripID.isValid(tripId) { errors.append(.missingTripId) }
        if totalRate <= 0 { errors.append(.nonPositiveRate) }
        if totalMiles < 0 || deadheadMiles < 0 { errors.append(.negativeMiles) }
        if let finish = actualFinishDate,
           let start = pickups.compactMap(\.scheduledTime).min(),
           finish < start {
            errors.append(.finishBeforeStart)
        }
        return errors
    }

    public var isValid: Bool { validationErrors.isEmpty }

    /// Add Load accepts a blank Trip ID (spot or cash loads); one is generated on save (GB-138 1.4).
    public var validationErrorsAllowingBlankTrip: [ValidationError] {
        validationErrors.filter { $0 != .missingTripId }
    }

    /// No address at all, no delivery, or no miles: Add Load asks before saving (Android
    /// AddLoadConfirmIncompleteDialog, GB-138 1.5).
    public var isIncomplete: Bool {
        let blank: (String) -> Bool = { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return stops.allSatisfy { blank($0.cityState) } || blank(pointB) || totalMiles <= 0
    }

    /// A revised rate con for a trip already in the journal: the new trip details, keeping what the
    /// driver recorded on the saved one (finish date, dispute), like Android ExistingTripLoadMerge.
    public static func mergingRevised(_ revised: LoadDraft, into existing: LoadDraft) -> LoadDraft {
        var merged = revised
        merged.tripId = existing.tripId
        merged.actualFinishDate = revised.actualFinishDate ?? existing.actualFinishDate
        merged.isDispute = existing.isDispute
        merged.disputeCompleted = existing.disputeCompleted
        merged.disputeResponseDate = existing.disputeResponseDate
        merged.disputeAmount = existing.disputeAmount
        merged.disputeApplyToLoad = existing.disputeApplyToLoad
        merged.disputeAmountApplied = existing.disputeAmountApplied
        if existing.disputeAmountApplied, let amount = existing.disputeAmount, amount > 0 {
            // The saved rate already carries the settled dispute; the revised one does not yet.
            merged.totalRate = revised.totalRate + amount
        }
        if LoadBooking.clean(merged.broker) == nil { merged.broker = existing.broker }
        if LoadBooking.clean(merged.pickupWindow) == nil { merged.pickupWindow = existing.pickupWindow }
        if LoadBooking.clean(merged.deliveryWindow) == nil { merged.deliveryWindow = existing.deliveryWindow }
        let revisedEquipment = merged.equipmentType?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if revisedEquipment.isEmpty { merged.equipmentType = existing.equipmentType }
        if merged.deadheadMiles <= 0, existing.deadheadMiles > 0 {
            merged.deadheadMiles = existing.deadheadMiles
        }
        if merged.rawMessage == nil { merged.rawMessage = existing.rawMessage }
        return merged
    }

    /// Edit Load opened and saved with no keystrokes. Money is read back from the field text.
    public func savingUntouchedForm(locale: Locale = Locale(identifier: "en_US_POSIX")) -> LoadDraft {
        var copy = self
        copy.totalRate = MoneyFieldText.commit(
            text: MoneyFieldText.prefill(dollars: totalRate, locale: locale),
            original: totalRate,
            locale: locale
        )
        if let disputeAmount {
            let committed = MoneyFieldText.commit(
                text: MoneyFieldText.prefill(dollars: disputeAmount, locale: locale),
                original: disputeAmount,
                locale: locale
            )
            copy.disputeAmount = committed > 0 ? committed : nil
        }
        return copy
    }
}

/// Android BookingText rules: trimmed, at most 80 characters, blank stored as nil.
public enum LoadBooking {
    public static let maxLength = 80

    public static func clean(_ text: String?) -> String? {
        guard let text else { return nil }
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength))
        return trimmed.isEmpty ? nil : trimmed
    }

    /// "08:00-12:00", "08:00" or "" from a parsed appointment window (Android windowValue).
    public static func windowValue(_ window: TimeWindowText?) -> String {
        [window?.start, window?.end].compactMap { $0 }.joined(separator: "-")
    }
}
