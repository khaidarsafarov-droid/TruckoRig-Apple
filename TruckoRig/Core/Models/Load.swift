import Foundation
import Observation

/// One trip in the driver's journal. The trip ID is the natural key: Relay reposts the same trip
/// many times, and re-importing must update the row rather than create a second one.
@Observable
final class Load: Identifiable, Hashable {
    var id: UUID
    var tripId: String

    /// Day the load is filed under — the first pickup, anchored at local noon.
    var date: Date
    var totalRate: Double
    var totalMiles: Double
    /// `"City, ST"` of the first pickup.
    var pointA: String?
    /// `"City, ST"` of the last delivery.
    var pointB: String?
    var puCount: Int
    var delCount: Int
    var stopCount: Int
    /// Reporting week the load settles in.
    var weekNumber: Int
    var year: Int
    var rawMessage: String?

    /// Set once when the load is first created and never touched again, so the journal can always
    /// tell when a trip entered the system regardless of later edits.
    var parsedAt: Date
    var updatedAt: Date

    var isDispute: Bool
    var disputeCompleted: Bool
    var disputeResponseDate: Date?
    var disputeAmount: Double?
    /// When completed, add `disputeAmount` to the rate once. Android `disputeApplyToLoad`.
    var disputeApplyToLoad: Bool
    /// True after that amount has been added, so a later save does not add it again.
    var disputeAmountApplied: Bool
    /// Android equipment enum name, for example `DRY_VAN`.
    var equipmentType: String?
    /// Empty miles before the first pickup. Driven miles are loaded miles plus this.
    var deadheadMiles: Double

    /// Driver override for when the load actually ended, used instead of the last delivery.
    var actualFinishDate: Date?
    /// Cached first pickup / last delivery instants so list queries do not have to load stops.
    var firstPickupAt: Date?
    var lastDeliveryAt: Date?
    /// Cached PU→DEL duration in days, for rows fetched without their stops.
    var durationDays: Double

    /// Broker or shipper cancelled the load. While true, `totalRate` holds the TONU pay and
    /// `totalMiles` is 0. See `LoadCancellation`.
    var isCancelled: Bool
    /// When the driver marked the load cancelled.
    var cancelledAt: Date?
    /// Rate before the cancellation, restored by "Restore load".
    var originalRate: Double?
    /// Loaded miles before the cancellation, restored by "Restore load".
    var originalMiles: Double?
    /// First pickup day `yyyy-MM-dd` read from the rate con (document imports). Nil: unknown.
    var pickupDate: String?
    /// Saved rate confirmation file (bare name under `scans/`).
    var rateConFileName: String?
    /// Booking details (GB-138 1.12, Android Room 52). Nil = not entered.
    var broker: String?
    /// Appointment "HH:mm" or window "HH:mm-HH:mm", free text.
    var pickupWindow: String?
    var deliveryWindow: String?

    var stops: [Stop]?
    var penalties: [Penalty]?
    var photos: [Photo]?
    var scans: [Scan]?

    static func == (lhs: Load, rhs: Load) -> Bool { lhs.id == rhs.id }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    init(
        id: UUID = UUID(),
        tripId: String,
        date: Date,
        totalRate: Double = 0,
        totalMiles: Double = 0,
        pointA: String? = nil,
        pointB: String? = nil,
        puCount: Int = 0,
        delCount: Int = 0,
        stopCount: Int = 0,
        weekNumber: Int = 0,
        year: Int = 0,
        rawMessage: String? = nil,
        parsedAt: Date = Date(),
        updatedAt: Date = Date(),
        isDispute: Bool = false,
        disputeCompleted: Bool = false,
        disputeResponseDate: Date? = nil,
        disputeAmount: Double? = nil,
        disputeApplyToLoad: Bool = false,
        disputeAmountApplied: Bool = false,
        equipmentType: String? = nil,
        deadheadMiles: Double = 0,
        actualFinishDate: Date? = nil,
        firstPickupAt: Date? = nil,
        lastDeliveryAt: Date? = nil,
        durationDays: Double = 0,
        isCancelled: Bool = false,
        cancelledAt: Date? = nil,
        originalRate: Double? = nil,
        originalMiles: Double? = nil,
        pickupDate: String? = nil,
        rateConFileName: String? = nil,
        broker: String? = nil,
        pickupWindow: String? = nil,
        deliveryWindow: String? = nil
    ) {
        self.id = id
        self.tripId = TripID.normalize(tripId)
        self.date = date
        self.totalRate = totalRate
        self.totalMiles = totalMiles
        self.pointA = pointA
        self.pointB = pointB
        self.puCount = puCount
        self.delCount = delCount
        self.stopCount = stopCount
        self.weekNumber = weekNumber
        self.year = year
        self.rawMessage = rawMessage
        self.parsedAt = parsedAt
        self.updatedAt = updatedAt
        self.isDispute = isDispute
        self.disputeCompleted = disputeCompleted
        self.disputeResponseDate = disputeResponseDate
        self.disputeAmount = disputeAmount
        self.disputeApplyToLoad = disputeApplyToLoad
        self.disputeAmountApplied = disputeAmountApplied
        self.equipmentType = equipmentType
        self.deadheadMiles = deadheadMiles
        self.actualFinishDate = actualFinishDate
        self.firstPickupAt = firstPickupAt
        self.lastDeliveryAt = lastDeliveryAt
        self.durationDays = durationDays
        self.isCancelled = isCancelled
        self.cancelledAt = cancelledAt
        self.originalRate = originalRate
        self.originalMiles = originalMiles
        self.pickupDate = pickupDate
        self.rateConFileName = rateConFileName
        self.broker = broker
        self.pickupWindow = pickupWindow
        self.deliveryWindow = deliveryWindow
    }
}
