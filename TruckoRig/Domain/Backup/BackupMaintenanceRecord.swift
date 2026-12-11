import Foundation

public struct BackupMaintenanceTask: Equatable, Sendable {
    public var id: Int64
    public var title: String
    public var startDate: String
    public var reminderType: String
    public var intervalMiles: Double?
    public var odometerAtStart: Double?
    public var dueDate: String?
    /// Repeat in days. The file carries it as `intervalDays` and `repeatIntervalDays` (both written,
    /// `intervalDays` read first). `nil`: no day repeat.
    public var repeatIntervalDays: Int?
    /// Miles snoozed onto the mileage target this cycle. Written only when over 0; missing = 0.
    public var snoozeMiles: Int64?
    public var isCompleted: Bool
    public var completedAt: Int64?
    public var notifiedAt: Int64?
    public var createdAt: Int64
    public var updatedAt: Int64

    public init(
        id: Int64 = 0,
        title: String = "",
        startDate: String = "",
        reminderType: String = "DATE",
        intervalMiles: Double? = nil,
        odometerAtStart: Double? = nil,
        dueDate: String? = nil,
        isCompleted: Bool = false,
        completedAt: Int64? = nil,
        notifiedAt: Int64? = nil,
        createdAt: Int64 = 0,
        updatedAt: Int64 = 0,
        repeatIntervalDays: Int? = nil,
        snoozeMiles: Int64? = nil
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.reminderType = reminderType
        self.intervalMiles = intervalMiles
        self.odometerAtStart = odometerAtStart
        self.dueDate = dueDate
        self.repeatIntervalDays = repeatIntervalDays
        self.snoozeMiles = snoozeMiles
        self.isCompleted = isCompleted
        self.completedAt = completedAt
        self.notifiedAt = notifiedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct BackupMaintenanceArchive: Equatable, Sendable {
    public var id: Int64
    public var serviceName: String
    public var serviceDate: String
    public var description: String
    /// Dollars, not cents. Android writes `amount.cents / 100.0`.
    public var amount: Double
    public var photoPath: String?
    public var ocrText: String?
    public var createdAt: Int64
    /// Whole miles at the visit. Absent in older files.
    public var odometer: Int?
    /// `oil`, `tires`, `inspection`, `repair` or `other`. Absent in older files (reads as `other`).
    public var category: String?

    public init(
        id: Int64 = 0,
        serviceName: String = "",
        serviceDate: String = "",
        description: String = "",
        amount: Double = 0,
        photoPath: String? = nil,
        ocrText: String? = nil,
        createdAt: Int64 = 0,
        odometer: Int? = nil,
        category: String? = nil
    ) {
        self.id = id
        self.serviceName = serviceName
        self.serviceDate = serviceDate
        self.description = description
        self.amount = amount
        self.photoPath = photoPath
        self.ocrText = ocrText
        self.createdAt = createdAt
        self.odometer = odometer
        self.category = category
    }
}

/// Top-level `odometerCalibration { value, at }`: the driver's last real odometer reading
/// (whole miles) and when it was entered (epoch millis).
public struct BackupOdometerCalibration: Equatable, Sendable {
    public var value: Int64
    public var at: Int64

    public init(value: Int64 = 0, at: Int64 = 0) {
        self.value = value
        self.at = at
    }
}
