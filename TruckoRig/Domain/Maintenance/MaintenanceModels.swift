import Foundation

/// Miles since the last service, or a calendar date. Port of `MaintenanceReminderType`.
public enum MaintenanceReminderType: String, Codable, Sendable, Equatable {
    case miles = "MILES"
    case date = "DATE"
}

/// One ТО reminder. Field names match Android `MaintenanceTask`.
///
/// `id` is a UUID string. Android uses a Room autoincrement `Long`; iOS keeps the UUID primary
/// keys the rest of the journal already uses.
public struct MaintenanceTask: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var startDate: String
    public var reminderType: MaintenanceReminderType
    public var intervalMiles: Double?
    public var odometerAtStart: Double?
    public var dueDate: String?
    /// Explicit repeat in days (Android `repeatIntervalDays`). `nil` or 0: the date does not repeat.
    /// With `intervalMiles` also set the reminder is due on whichever comes first.
    public var repeatIntervalDays: Int?
    /// Miles snooze added onto the mileage target in this cycle. Reset by Done. Android `snoozeMiles`.
    public var snoozeMiles: Int64
    public var isCompleted: Bool
    public var completedAt: Int64?
    public var notifiedAt: Int64?
    public var createdAt: Int64
    public var updatedAt: Int64

    public init(
        id: String = UUID().uuidString,
        title: String,
        startDate: String,
        reminderType: MaintenanceReminderType,
        intervalMiles: Double? = nil,
        odometerAtStart: Double? = nil,
        dueDate: String? = nil,
        isCompleted: Bool = false,
        completedAt: Int64? = nil,
        notifiedAt: Int64? = nil,
        createdAt: Int64 = 0,
        updatedAt: Int64 = 0,
        repeatIntervalDays: Int? = nil,
        snoozeMiles: Int64 = 0
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.reminderType = reminderType
        self.intervalMiles = intervalMiles
        self.odometerAtStart = odometerAtStart
        self.dueDate = dueDate
        self.repeatIntervalDays = repeatIntervalDays
        self.snoozeMiles = max(0, snoozeMiles)
        self.isCompleted = isCompleted
        self.completedAt = completedAt
        self.notifiedAt = notifiedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// One saved service line. Several lines entered together form a visit.
///
/// `photoPath` holds the visit's photo paths (see `MaintenancePhotoPaths`). Photos are only
/// stored and shown. `ocrText` belongs to receipts read by older versions; it stays in the data
/// so nothing is lost, but nothing writes it any more.
public struct MaintenanceArchiveEntry: Equatable, Identifiable, Sendable {
    public var id: String
    public var serviceName: String
    public var serviceDate: String
    public var description: String
    public var amount: MoneyCents
    public var photoPath: String?
    public var ocrText: String?
    public var createdAt: Int64
    /// Truck odometer at the visit, whole miles. Every line of a visit carries the same value.
    public var odometer: Int?
    /// `MaintenanceCategory` raw value. Every line of a visit carries the same value.
    public var category: String

    public init(
        id: String = UUID().uuidString,
        serviceName: String = "",
        serviceDate: String,
        description: String,
        amount: MoneyCents,
        photoPath: String? = nil,
        ocrText: String? = nil,
        createdAt: Int64 = 0,
        odometer: Int? = nil,
        category: String = MaintenanceCategory.other.rawValue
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

/// History filter group of a visit. Raw values are the backup `category` strings on both platforms.
public enum MaintenanceCategory: String, CaseIterable, Sendable, Equatable {
    case oil
    case tires
    case inspection
    case repair
    case other

    /// Unknown or blank strings read as `other`.
    public init(raw: String?) {
        let key = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        self = MaintenanceCategory(rawValue: key) ?? .other
    }

    /// Russian "ТО" (техобслуживание): "то", "то-1", "то-2"…
    private static let russianMaintenance = Array("то")

    /// True when `word` occurs as a whole word, same as Android: the char before is missing or not a
    /// letter/digit, and the char after is missing or not a letter ("то", "то-1", "(то)", not "авто-…").
    /// Works in Unicode scalars, like Kotlin's UTF-16 chars for BMP text.
    static func startsWord(_ text: String, _ word: [Character]) -> Bool {
        let chars = Array(text.unicodeScalars)
        let needle = word.flatMap { Array(String($0).unicodeScalars) }
        guard !needle.isEmpty, chars.count >= needle.count else { return false }
        for at in 0...(chars.count - needle.count) where Array(chars[at..<(at + needle.count)]) == needle {
            let before = at > 0 ? chars[at - 1] : nil
            let afterIndex = at + needle.count
            let after = afterIndex < chars.count ? chars[afterIndex] : nil
            let startOK = before.map { !isLetterOrDigit($0) } ?? true
            let endOK = after.map { !$0.properties.isAlphabetic } ?? true
            if startOK && endOK { return true }
        }
        return false
    }

    /// Kotlin `Char.isLetterOrDigit`: letters, letter numbers (Ⅰ) and decimal digits.
    private static func isLetterOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        let type = scalar.properties.generalCategory
        return scalar.properties.isAlphabetic || type == .letterNumber || type == .decimalNumber
    }

    /// Category guessed from a reminder title (EN / RU / ES / FR keywords). Same lists and the same
    /// order (oil, tires, inspection, repair) as Android `MaintenanceCategory.infer`.
    public static func infer(fromTitle title: String) -> MaintenanceCategory {
        let text = title.lowercased()
        let groups: [(MaintenanceCategory, [String])] = [
            (.oil, [
                "oil", "pm ", "pm-", "lube", "filter", "масл", "фильтр", "aceite", "lubric", "huile", "vidange",
            ]),
            (.tires, ["tire", "tyre", "шин", "резин", "llanta", "neumát", "neumat", "pneu"]),
            (.inspection, [
                "inspect", "dot", "техосмотр", "осмотр", "инспек", "inspección", "inspeccion", "contrôle", "controle",
            ]),
            (.repair, ["repair", "brake", "ремонт", "тормоз", "repar", "répar", "frein", "freno"]),
        ]
        for (category, words) in groups {
            if words.contains(where: { text.contains($0) }) { return category }
            if category == .oil, startsWord(text, russianMaintenance) { return category }
        }
        return .other
    }
}

/// The driver's real odometer reading at a moment. Later loads are added on top of it.
public struct OdometerCalibration: Equatable, Sendable {
    /// Whole miles.
    public var value: Int64
    /// Epoch millis when the reading was entered.
    public var at: Int64

    public init(value: Int64, at: Int64) {
        self.value = value
        self.at = at
    }
}

/// Progress snapshot for a miles-based or date-based ТО task.
public struct MaintenanceProgress: Equatable, Sendable {
    public var task: MaintenanceTask
    public var milesDrivenSinceStart: Double
    public var estimatedOdometer: Double?
    public var targetOdometer: Double?
    public var milesRemaining: Double?
    public var daysRemaining: Int64?
    public var isDue: Bool
    public var loadsCounted: Int
    public var progressFraction: Double
    /// Target minus estimated odometer, negative once overdue. `nil` for a date-only reminder.
    public var signedMilesRemaining: Double?

    public init(
        task: MaintenanceTask,
        milesDrivenSinceStart: Double,
        estimatedOdometer: Double?,
        targetOdometer: Double?,
        milesRemaining: Double?,
        daysRemaining: Int64?,
        isDue: Bool,
        loadsCounted: Int = 0,
        progressFraction: Double = 0,
        signedMilesRemaining: Double? = nil
    ) {
        self.task = task
        self.milesDrivenSinceStart = milesDrivenSinceStart
        self.estimatedOdometer = estimatedOdometer
        self.targetOdometer = targetOdometer
        self.milesRemaining = milesRemaining
        self.daysRemaining = daysRemaining
        self.isDue = isDue
        self.loadsCounted = loadsCounted
        self.progressFraction = progressFraction
        self.signedMilesRemaining = signedMilesRemaining
    }
}

/// One shop visit: several saved services that were typed in together.
/// Its cost is the sum of the line prices.
public struct MaintenanceVisit: Equatable, Sendable {
    public var shopName: String
    public var serviceDate: String
    /// Relative paths of the visit's photos, in the order they were added.
    public var photoPaths: [String]
    public var createdAt: Int64
    public var lines: [MaintenanceArchiveEntry]

    public var total: Double { totalCents.dollars }
    public var totalCents: MoneyCents { lines.reduce(MoneyCents.zero) { $0 + $1.amount } }
    public var ids: [String] { lines.map(\.id) }
    /// First odometer stored on any line.
    public var odometer: Int? { lines.lazy.compactMap(\.odometer).first }
    public var category: MaintenanceCategory {
        MaintenanceCategory(raw: lines.first { MaintenanceCategory(raw: $0.category) != .other }?.category)
    }

    public init(
        shopName: String,
        serviceDate: String,
        photoPaths: [String] = [],
        createdAt: Int64,
        lines: [MaintenanceArchiveEntry]
    ) {
        self.shopName = shopName
        self.serviceDate = serviceDate
        self.photoPaths = photoPaths
        self.createdAt = createdAt
        self.lines = lines
    }
}
