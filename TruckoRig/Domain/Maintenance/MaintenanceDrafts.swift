import Foundation

/// Editor state for a new or edited reminder. Port of `TaskDraft` validation in
/// `MaintenanceViewModel.saveTask`.
///
/// Repeat is explicit: every `intervalMiles` miles and/or every `repeatDays` days, both optional.
/// With both set the reminder is due on whichever comes first. With neither, `dueDate` is a
/// one-time date. `reminderType` is derived on save: miles when a mile interval is set.
public struct MaintenanceTaskDraft: Equatable, Sendable {
    public var title: String
    public var startDate: String
    public var reminderType: MaintenanceReminderType
    public var intervalMiles: String
    public var odometerAtStart: String
    public var dueDate: String
    public var repeatDays: String

    public init(
        title: String = "",
        startDate: String,
        reminderType: MaintenanceReminderType = .miles,
        intervalMiles: String = "",
        odometerAtStart: String = "",
        dueDate: String,
        repeatDays: String = ""
    ) {
        self.title = title
        self.startDate = startDate
        self.reminderType = reminderType
        self.intervalMiles = intervalMiles
        self.odometerAtStart = odometerAtStart
        self.dueDate = dueDate
        self.repeatDays = repeatDays
    }

    /// Opens a saved reminder for editing.
    public init(task: MaintenanceTask) {
        self.init(
            title: task.title,
            startDate: task.startDate,
            reminderType: task.reminderType,
            intervalMiles: task.intervalMiles.map { MaintenanceTaskDraft.wholeText($0) } ?? "",
            odometerAtStart: task.odometerAtStart.map { MaintenanceTaskDraft.wholeText($0) } ?? "",
            dueDate: task.dueDate ?? "",
            repeatDays: task.repeatIntervalDays.flatMap { $0 > 0 ? String($0) : nil } ?? ""
        )
    }

    public enum Failure: String, Equatable, Sendable, Error {
        case emptyTitle
        case invalidInterval
        case invalidOdometer
        case invalidDueDate
        case invalidRepeatDays
    }

    private static func blank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func wholeText(_ value: Double) -> String {
        String(Int64(value.rounded(.toNearestOrAwayFromZero)))
    }

    /// The due date the editor should show: start + repeat days when a repeat is typed.
    public static func defaultDueDate(startDate: String, repeatDays: Int?, calendar: Calendar) -> String? {
        guard let days = repeatDays, days > 0,
              let start = MaintenanceMileage.parseDay(String(startDate.prefix(10)), calendar: calendar),
              let due = calendar.date(byAdding: .day, value: days, to: start)
        else { return nil }
        return MaintenanceMileage.isoDay(due, calendar: calendar)
    }

    /// `editing` keeps the saved reminder's id, creation moment and completion state.
    public func validated(
        nowMillis: Int64,
        editing: MaintenanceTask? = nil,
        calendar: Calendar = Calendar(identifier: .gregorian)
    ) -> Result<MaintenanceTask, Failure> {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty { return .failure(.emptyTitle) }
        var miles: Double?
        if !Self.blank(intervalMiles) {
            guard let interval = DecimalInput.parse(intervalMiles), interval > 0 else {
                return .failure(.invalidInterval)
            }
            miles = interval
        }
        var days: Int?
        if !Self.blank(repeatDays) {
            guard let parsed = DecimalInput.parse(repeatDays), parsed >= 1, parsed <= 36_500,
                  parsed.rounded() == parsed else {
                return .failure(.invalidRepeatDays)
            }
            days = Int(parsed)
        }
        var odometer: Double?
        if !Self.blank(odometerAtStart) {
            guard let parsed = DecimalInput.parse(odometerAtStart), parsed >= 0 else {
                return .failure(.invalidOdometer)
            }
            odometer = parsed
        }
        if miles != nil && odometer == nil { return .failure(.invalidOdometer) }
        var due: String? = Self.blank(dueDate) ? nil : dueDate.trimmingCharacters(in: .whitespacesAndNewlines)
        if due == nil {
            due = Self.defaultDueDate(startDate: startDate, repeatDays: days, calendar: calendar)
        }
        if miles == nil && due == nil {
            return .failure(reminderType == .miles && days == nil ? .invalidInterval : .invalidDueDate)
        }
        var task = editing ?? MaintenanceTask(
            title: title,
            startDate: startDate,
            reminderType: .miles,
            createdAt: nowMillis,
            updatedAt: nowMillis
        )
        task.title = title
        task.startDate = startDate
        task.reminderType = miles != nil ? .miles : .date
        task.intervalMiles = miles
        task.odometerAtStart = odometer
        task.dueDate = due
        task.repeatIntervalDays = days
        // Changed miles interval starts fresh: no leftover snooze (same as Android).
        if let editing, editing.intervalMiles != miles { task.snoozeMiles = 0 }
        task.updatedAt = nowMillis
        if editing != nil { task.notifiedAt = nil }
        return .success(task)
    }
}

public struct MaintenanceArchiveLineDraft: Equatable, Sendable, Identifiable {
    /// Editor row identity. Amount and description stay the equality, so a line
    /// still matches after the screen rebuilds it.
    public var id: UUID
    public var description: String
    public var amount: String

    public init(description: String = "", amount: String = "", id: UUID = UUID()) {
        self.id = id
        self.description = description
        self.amount = amount
    }

    public static func == (lhs: MaintenanceArchiveLineDraft, rhs: MaintenanceArchiveLineDraft) -> Bool {
        lhs.description == rhs.description && lhs.amount == rhs.amount
    }

    public func parsedAmount() -> Double? { DecimalInput.parse(amount) }
}

/// One shop visit typed by hand: any number of lines, each with its own name and price.
/// The visit total is the sum of the line prices.
///
/// `photoPath` (the visit's photo list) and `ocrText` are only carried through when a saved
/// visit is edited, so its photos stay attached.
public struct MaintenanceArchiveDraft: Equatable, Sendable {
    public var serviceName: String
    public var serviceDate: String
    public var lines: [MaintenanceArchiveLineDraft]
    public var photoPath: String?
    public var ocrText: String?
    /// Creation stamp of the visit being edited. Keeping it keeps the visit grouped.
    public var createdAt: Int64?
    /// Odometer typed for the visit, in storage miles. Blank: not recorded.
    public var odometer: String
    public var category: MaintenanceCategory

    public init(
        serviceName: String = "",
        serviceDate: String,
        lines: [MaintenanceArchiveLineDraft] = [MaintenanceArchiveLineDraft()],
        photoPath: String? = nil,
        ocrText: String? = nil,
        createdAt: Int64? = nil,
        odometer: String = "",
        category: MaintenanceCategory = .other
    ) {
        self.serviceName = serviceName
        self.serviceDate = serviceDate
        self.lines = lines
        self.photoPath = photoPath
        self.ocrText = ocrText
        self.createdAt = createdAt
        self.odometer = odometer
        self.category = category
    }

    /// Opens a saved visit for editing. Each saved line becomes one editable row.
    public init(visit: MaintenanceVisit) {
        self.init(
            serviceName: visit.shopName,
            serviceDate: visit.serviceDate,
            lines: visit.lines.map {
                MaintenanceArchiveLineDraft(
                    description: $0.description,
                    amount: $0.amount.cents == 0 ? "0" : MaintenanceArchiveDraft.formatAmount($0.amount.dollars)
                )
            },
            photoPath: MaintenancePhotoPaths.join(visit.photoPaths),
            ocrText: visit.lines.compactMap(\.ocrText).first,
            createdAt: visit.createdAt,
            odometer: visit.odometer.map(String.init) ?? "",
            category: visit.category
        )
    }

    public enum Failure: String, Equatable, Sendable {
        case emptyLines
        case emptyDescription
        case invalidAmount
        case invalidOdometer
    }

    /// Whole miles, or `nil` when blank. Unparseable text is reported by `validationError`.
    public func parsedOdometer() -> Int? {
        guard let value = DecimalInput.parse(odometer), value >= 0, value < 100_000_000 else { return nil }
        return Int(value.rounded(.toNearestOrAwayFromZero))
    }

    public func filledLines() -> [MaintenanceArchiveLineDraft] {
        lines.filter {
            !$0.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !$0.amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    public func validationError() -> Failure? {
        let filled = filledLines()
        if filled.isEmpty { return .emptyLines }
        for line in filled {
            if line.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .emptyDescription }
            guard let amount = line.parsedAmount(), amount >= 0 else { return .invalidAmount }
        }
        if !odometer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, parsedOdometer() == nil {
            return .invalidOdometer
        }
        return nil
    }

    /// Sum of the filled line prices, in cents, as it will be saved. Lines that do not parse
    /// count as zero, so the running total never fails while the driver is typing.
    public func totalCents() -> MoneyCents {
        filledLines().reduce(MoneyCents.zero) { total, line in
            guard let amount = line.parsedAmount(), amount >= 0 else { return total }
            return total + MoneyCents.fromDollars(amount)
        }
    }

    public func toEntries(createdAt: Int64) -> [MaintenanceArchiveEntry] {
        guard validationError() == nil else { return [] }
        return filledLines().map { line in
            MaintenanceArchiveEntry(
                serviceName: serviceName.trimmingCharacters(in: .whitespacesAndNewlines),
                serviceDate: serviceDate,
                description: line.description.trimmingCharacters(in: .whitespacesAndNewlines),
                amount: MoneyCents.fromDollars(line.parsedAmount() ?? 0),
                photoPath: photoPath,
                ocrText: ocrText,
                createdAt: self.createdAt ?? createdAt,
                odometer: parsedOdometer(),
                category: category.rawValue
            )
        }
    }

    public static func formatAmount(_ value: Double) -> String {
        value > 0 ? String(format: "%.2f", locale: Locale(identifier: "en_US"), value) : ""
    }
}

/// One-time read of the stage-1 stub row (`dueDate` / `dueOdometer` / `cost` / `notes`).
///
/// The stub was not the Android model. A miles number becomes the interval with odometer 0,
/// because that column stored a single mileage figure and Android's base reading was never
/// captured. A cost or note becomes one archive line so the history is not dropped.
public enum MaintenanceLegacyImport {

    public struct Stub: Equatable, Sendable {
        public var id: String
        public var title: String
        public var dueDateISO: String?
        public var dueOdometer: Int?
        public var completedAtMillis: Int64?
        public var cost: Double?
        public var notes: String?
        public var updatedAtMillis: Int64

        public init(
            id: String,
            title: String,
            dueDateISO: String? = nil,
            dueOdometer: Int? = nil,
            completedAtMillis: Int64? = nil,
            cost: Double? = nil,
            notes: String? = nil,
            updatedAtMillis: Int64
        ) {
            self.id = id
            self.title = title
            self.dueDateISO = dueDateISO
            self.dueOdometer = dueOdometer
            self.completedAtMillis = completedAtMillis
            self.cost = cost
            self.notes = notes
            self.updatedAtMillis = updatedAtMillis
        }
    }

    public struct Imported: Equatable, Sendable {
        public var task: MaintenanceTask
        public var archive: MaintenanceArchiveEntry?
    }

    public static func convert(_ stub: Stub, fallbackStartDate: String) -> Imported {
        let start = stub.dueDateISO ?? fallbackStartDate
        let task: MaintenanceTask
        if let odometer = stub.dueOdometer {
            task = MaintenanceTask(
                id: stub.id,
                title: stub.title,
                startDate: start,
                reminderType: .miles,
                intervalMiles: Double(odometer),
                odometerAtStart: 0,
                isCompleted: stub.completedAtMillis != nil,
                completedAt: stub.completedAtMillis,
                createdAt: stub.updatedAtMillis,
                updatedAt: stub.updatedAtMillis
            )
        } else {
            task = MaintenanceTask(
                id: stub.id,
                title: stub.title,
                startDate: start,
                reminderType: .date,
                dueDate: stub.dueDateISO,
                isCompleted: stub.completedAtMillis != nil,
                completedAt: stub.completedAtMillis,
                createdAt: stub.updatedAtMillis,
                updatedAt: stub.updatedAtMillis
            )
        }
        let notes = stub.notes?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let archive: MaintenanceArchiveEntry?
        if stub.cost != nil || !notes.isEmpty {
            archive = MaintenanceArchiveEntry(
                id: "legacy-\(stub.id)",
                serviceName: "",
                serviceDate: start,
                description: notes.isEmpty ? stub.title : notes,
                amount: MoneyCents.fromDollars(stub.cost ?? 0),
                createdAt: stub.updatedAtMillis
            )
        } else {
            archive = nil
        }
        return Imported(task: task, archive: archive)
    }
}
