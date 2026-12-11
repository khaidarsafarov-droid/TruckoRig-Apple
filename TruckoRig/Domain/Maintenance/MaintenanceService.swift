import Foundation

/// How a reminder card is drawn.
public enum MaintenanceDueState: String, Equatable, Sendable {
    case normal
    /// At most `MaintenanceStatus.soonMiles` miles or `soonDays` days left.
    case dueSoon
    /// The mile target or the due day is reached.
    case overdue
}

/// Due-soon / overdue rules shared by the list, the summary card and the tests.
public enum MaintenanceStatus {
    public static let soonMiles: Double = 1_000
    public static let soonDays: Int64 = 14

    public static func state(_ progress: MaintenanceProgress) -> MaintenanceDueState {
        if progress.task.isCompleted { return .normal }
        if progress.isDue { return .overdue }
        if MaintenanceMileage.hasMilesPart(progress.task),
           let miles = progress.signedMilesRemaining ?? progress.milesRemaining,
           miles <= soonMiles {
            return .dueSoon
        }
        if let days = progress.daysRemaining, days <= soonDays { return .dueSoon }
        return .normal
    }

    /// Miles past the target, or `nil` when the mile side is not reached.
    public static func overdueMiles(_ progress: MaintenanceProgress) -> Int64? {
        guard MaintenanceMileage.hasMilesPart(progress.task),
              let signed = progress.signedMilesRemaining, signed <= 0 else { return nil }
        return Int64((-signed).rounded(.toNearestOrAwayFromZero))
    }

    /// Days past the due date (0 on the due day), or `nil` when the date side is not reached.
    public static func overdueDays(_ progress: MaintenanceProgress) -> Int64? {
        guard let days = progress.daysRemaining, days <= 0 else { return nil }
        return -days
    }

    private static func rank(_ state: MaintenanceDueState) -> Int {
        switch state {
        case .normal: return 0
        case .dueSoon: return 1
        case .overdue: return 2
        }
    }

    /// Android's order: overdue first, then due soon, then the one furthest along its interval.
    public static func isMoreUrgent(_ lhs: MaintenanceProgress, than rhs: MaintenanceProgress) -> Bool {
        let left = rank(state(lhs))
        let right = rank(state(rhs))
        if left != right { return left > right }
        if lhs.progressFraction != rhs.progressFraction { return lhs.progressFraction > rhs.progressFraction }
        return lhs.task.createdAt < rhs.task.createdAt
    }

    /// The reminder for the "Next service due" card.
    public static func mostUrgent(_ items: [MaintenanceProgress]) -> MaintenanceProgress? {
        items.filter { !$0.task.isCompleted }.min { isMoreUrgent($0, than: $1) }
    }
}

/// Best guess of the truck's odometer now.
///
/// The newest known reading wins: the driver's calibration ("Update odometer"), a reminder's
/// odometer at its service, or a visit's odometer. Miles of loads finished after that reading are
/// added on top, with the same finished-load rules as the reminders.
public enum MaintenanceOdometer {
    public struct Anchor: Equatable, Sendable {
        public var value: Int64
        public var moment: MaintenanceMileage.ServiceMoment
    }

    /// Every real reading, in Android's order: calibration, then visits, then reminders.
    /// On a tie of moments the earlier one in this order wins.
    public static func anchors(
        calibration: OdometerCalibration?,
        tasks: [MaintenanceTask],
        entries: [MaintenanceArchiveEntry],
        calendar: Calendar
    ) -> [Anchor] {
        var result: [Anchor] = []
        if let calibration, calibration.value > 0 {
            result.append(Anchor(
                value: calibration.value,
                moment: MaintenanceMileage.moment(atMillis: calibration.at, calendar: calendar)
            ))
        }
        var seenVisits = Set<Int64>()
        for entry in entries {
            guard let odometer = entry.odometer, odometer > 0, seenVisits.insert(entry.createdAt).inserted else {
                continue
            }
            result.append(Anchor(
                value: Int64(odometer),
                moment: MaintenanceMileage.serviceMoment(
                    startDate: entry.serviceDate,
                    createdAtMillis: entry.createdAt,
                    calendar: calendar
                )
            ))
        }
        for task in tasks {
            guard let odometer = task.odometerAtStart, odometer.isFinite, odometer > 0 else { continue }
            result.append(Anchor(
                value: Int64(odometer.rounded(.toNearestOrAwayFromZero)),
                moment: MaintenanceMileage.serviceMoment(task: task, calendar: calendar)
            ))
        }
        return result
    }

    /// The truck's odometer now: the newest reading and the miles of loads finished after it.
    public struct TruckEstimate: Equatable, Sendable {
        public var value: Int64
        /// When the newest reading was taken.
        public var anchorAtMillis: Int64
        public var loadsCounted: Int
    }

    public static func truckEstimate(
        calibration: OdometerCalibration?,
        tasks: [MaintenanceTask],
        entries: [MaintenanceArchiveEntry],
        loads: [MaintenanceMileage.LoadInput],
        now: Date,
        calendar: Calendar
    ) -> TruckEstimate? {
        var latest: Anchor?
        for anchor in anchors(calibration: calibration, tasks: tasks, entries: entries, calendar: calendar) {
            if latest == nil || anchor.moment.atMillis > (latest?.moment.atMillis ?? 0) { latest = anchor }
        }
        guard let latest else { return nil }
        let snapshot = MaintenanceMileage.calculate(
            baseOdometer: latest.value,
            targetInterval: 0,
            service: latest.moment,
            loads: loads,
            now: now,
            calendar: calendar
        )
        return TruckEstimate(
            value: snapshot.currentOdometer,
            anchorAtMillis: latest.moment.atMillis,
            loadsCounted: snapshot.loadCount
        )
    }

    public static func estimate(
        calibration: OdometerCalibration?,
        tasks: [MaintenanceTask],
        entries: [MaintenanceArchiveEntry],
        loads: [MaintenanceMileage.LoadInput],
        now: Date,
        calendar: Calendar
    ) -> Int64? {
        truckEstimate(
            calibration: calibration,
            tasks: tasks,
            entries: entries,
            loads: loads,
            now: now,
            calendar: calendar
        )?.value
    }

    /// A calibration typed by the driver. `nil` for blank, negative or absurd values.
    public static func calibration(text: String, nowMillis: Int64) -> OdometerCalibration? {
        guard let value = DecimalInput.parse(text), value > 0, value < 100_000_000 else { return nil }
        return OdometerCalibration(value: Int64(value.rounded(.toNearestOrAwayFromZero)), at: nowMillis)
    }
}

/// Reminder rollover after "Done".
public enum MaintenanceRollover {
    /// True when the reminder repeats, so "Schedule next service" starts checked.
    public static func repeats(_ task: MaintenanceTask) -> Bool {
        (task.intervalMiles ?? 0) > 0 || (task.repeatIntervalDays ?? 0) > 0
    }

    /// The same reminder, restarted from the service the driver just logged.
    ///
    /// - next mile target = entered odometer + mile interval (the new cycle counts from the
    ///   entered reading, not from the estimate)
    /// - next due date = done date + day interval
    /// `createdAt` becomes the save moment, so only loads finished after it count.
    public static func next(
        after task: MaintenanceTask,
        doneDate: String,
        odometer: Double?,
        nowMillis: Int64,
        calendar: Calendar
    ) -> MaintenanceTask {
        var next = task
        next.startDate = doneDate
        if let odometer { next.odometerAtStart = odometer }
        if let days = task.repeatIntervalDays, days > 0 {
            next.dueDate = MaintenanceTaskDraft.defaultDueDate(
                startDate: doneDate,
                repeatDays: days,
                calendar: calendar
            )
        } else if (task.intervalMiles ?? 0) > 0 {
            // A one-time date does not carry over into the next mileage cycle.
            next.dueDate = nil
        }
        next.snoozeMiles = 0
        next.isCompleted = false
        next.completedAt = nil
        next.notifiedAt = nil
        next.createdAt = nowMillis
        next.updatedAt = nowMillis
        return next
    }

    /// Done without a next cycle: the reminder is closed. History keeps the visit.
    public static func completed(_ task: MaintenanceTask, nowMillis: Int64) -> MaintenanceTask {
        var done = task
        done.isCompleted = true
        done.completedAt = nowMillis
        done.updatedAt = nowMillis
        return done
    }
}

/// The short form "Done" opens: it files a service visit and restarts the reminder.
public struct MaintenanceDoneDraft: Equatable, Sendable {
    public var doneDate: String
    /// Storage miles typed by the driver, prefilled with the estimate.
    public var odometer: String
    public var cost: String
    public var shop: String
    /// Extra items besides the reminder's own line.
    public var lines: [MaintenanceArchiveLineDraft]
    public var photoPath: String?
    public var scheduleNext: Bool

    public static let maxEstimateGap: Double = 50_000

    public init(
        doneDate: String,
        odometer: String = "",
        cost: String = "",
        shop: String = "",
        lines: [MaintenanceArchiveLineDraft] = [],
        photoPath: String? = nil,
        scheduleNext: Bool = true
    ) {
        self.doneDate = doneDate
        self.odometer = odometer
        self.cost = cost
        self.shop = shop
        self.lines = lines
        self.photoPath = photoPath
        self.scheduleNext = scheduleNext
    }

    /// Today, the estimate, and "Schedule next" on when the reminder repeats.
    public init(task: MaintenanceTask, today: String, estimate: Int64?) {
        self.init(
            doneDate: today,
            odometer: estimate.map { String($0) } ?? "",
            scheduleNext: MaintenanceRollover.repeats(task)
        )
    }

    public enum Warning: String, Equatable, Sendable {
        /// Lower than the odometer of this reminder's previous service.
        case belowPrevious
        /// More than 50,000 mi away from the estimate.
        case farFromEstimate
    }

    public enum Failure: String, Equatable, Sendable {
        case invalidOdometer
        case missingOdometer
        case invalidAmount
        case emptyDescription
    }

    public func parsedOdometer() -> Double? {
        guard let value = DecimalInput.parse(odometer), value >= 0, value < 100_000_000 else { return nil }
        return value.rounded(.toNearestOrAwayFromZero)
    }

    /// Soft checks. Saving is still allowed.
    public func warnings(task: MaintenanceTask, estimate: Int64?) -> [Warning] {
        guard let entered = parsedOdometer() else { return [] }
        var result: [Warning] = []
        if let previous = task.odometerAtStart, previous > 0, entered < previous {
            result.append(.belowPrevious)
        }
        if let estimate, estimate > 0, abs(entered - Double(estimate)) > Self.maxEstimateGap {
            result.append(.farFromEstimate)
        }
        return result
    }

    public func validationError(task: MaintenanceTask) -> Failure? {
        let typed = !odometer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if typed && parsedOdometer() == nil { return .invalidOdometer }
        if !typed && scheduleNext && (task.intervalMiles ?? 0) > 0 { return .missingOdometer }
        if !cost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let amount = DecimalInput.parse(cost), amount >= 0 else { return .invalidAmount }
        }
        let extra = MaintenanceArchiveDraft(serviceDate: doneDate, lines: lines)
        for line in extra.filledLines() {
            if line.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .emptyDescription }
            guard let amount = line.parsedAmount(), amount >= 0 else { return .invalidAmount }
        }
        return nil
    }

    public struct Outcome: Equatable, Sendable {
        public var entries: [MaintenanceArchiveEntry]
        public var task: MaintenanceTask
    }

    /// The visit lines (reminder title + cost first, then the extra items) and the updated reminder.
    public func apply(to task: MaintenanceTask, nowMillis: Int64, calendar: Calendar) -> Outcome? {
        guard validationError(task: task) == nil else { return nil }
        let reading = parsedOdometer()
        let shopName = shop.trimmingCharacters(in: .whitespacesAndNewlines)
        let category = MaintenanceCategory.infer(fromTitle: task.title).rawValue
        let mainAmount = DecimalInput.parse(cost) ?? 0
        func entry(_ description: String, _ amount: Double) -> MaintenanceArchiveEntry {
            MaintenanceArchiveEntry(
                serviceName: shopName,
                serviceDate: doneDate,
                description: description,
                amount: MoneyCents.fromDollars(max(0, amount)),
                photoPath: photoPath,
                createdAt: nowMillis,
                odometer: reading.map { Int($0) },
                category: category
            )
        }
        // Same as Android: the "title — cost" row comes first. With items it is written only when a
        // cost was typed, so a blank cost does not add a 0-amount row.
        let extra = MaintenanceArchiveDraft(serviceDate: doneDate, lines: lines)
        let hasItems = !extra.filledLines().isEmpty
        let costTyped = !cost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var entries = hasItems && !costTyped ? [] : [entry(task.title, mainAmount)]
        for line in extra.filledLines() {
            entries.append(entry(
                line.description.trimmingCharacters(in: .whitespacesAndNewlines),
                line.parsedAmount() ?? 0
            ))
        }
        let updated: MaintenanceTask
        if scheduleNext && MaintenanceRollover.repeats(task) {
            updated = MaintenanceRollover.next(
                after: task,
                doneDate: doneDate,
                odometer: reading,
                nowMillis: nowMillis,
                calendar: calendar
            )
        } else {
            updated = MaintenanceRollover.completed(task, nowMillis: nowMillis)
        }
        return Outcome(entries: entries, task: updated)
    }

    /// Running total shown in the form.
    public func totalCents() -> MoneyCents {
        let main = DecimalInput.parse(cost).map { MoneyCents.fromDollars(max(0, $0)) } ?? .zero
        return main + MaintenanceArchiveDraft(serviceDate: doneDate, lines: lines).totalCents()
    }
}

/// "Snooze" in a reminder's ⋯ menu. Same rule as Android:
/// - a due date moves to max(due date, today) + 7 days;
/// - a mileage target moves to max(target, current odometer) + 500 mi. The added miles are kept in
///   `snoozeMiles` (the base odometer does not change) until the next Done.
public enum MaintenanceSnooze {
    public static let days = 7
    public static let miles: Int64 = 500

    public static func apply(
        to task: MaintenanceTask,
        currentOdometer: Int64?,
        today: Date,
        nowMillis: Int64,
        calendar: Calendar
    ) -> MaintenanceTask {
        var next = task
        if let interval = task.intervalMiles, interval > 0 {
            let base = Int64((task.odometerAtStart ?? 0).rounded(.toNearestOrAwayFromZero))
            let plain = base + Int64(interval.rounded(.toNearestOrAwayFromZero))
            let target = plain + max(0, task.snoozeMiles)
            let pushed = max(target, currentOdometer ?? target) + miles
            next.snoozeMiles = pushed - plain
        }
        if let dueText = task.dueDate,
           let due = MaintenanceMileage.parseDay(String(dueText.prefix(10)), calendar: calendar) {
            let from = max(due, calendar.startOfDay(for: today))
            if let moved = calendar.date(byAdding: .day, value: days, to: from) {
                next.dueDate = MaintenanceMileage.isoDay(moved, calendar: calendar)
            }
        }
        next.notifiedAt = nil
        next.updatedAt = nowMillis
        return next
    }
}

/// History filter chips.
public enum MaintenanceHistoryFilter: String, CaseIterable, Sendable {
    case all
    case oil
    case tires
    case inspection
    case repair

    public func matches(_ visit: MaintenanceVisit) -> Bool {
        switch self {
        case .all: return true
        case .oil: return visit.category == .oil
        case .tires: return visit.category == .tires
        case .inspection: return visit.category == .inspection
        case .repair: return visit.category == .repair
        }
    }
}

/// Totals for the summary cards and the detail view.
public enum MaintenanceSummary {
    public struct Spend: Equatable, Sendable {
        public var total: MoneyCents
        public var visits: Int
    }

    /// Visits whose service date falls in `year`.
    public static func spend(in year: Int, visits: [MaintenanceVisit]) -> Spend {
        let prefix = String(format: "%04d-", year)
        let inYear = visits.filter { $0.serviceDate.hasPrefix(prefix) }
        return Spend(
            total: inYear.reduce(MoneyCents.zero) { $0 + $1.totalCents },
            visits: inYear.count
        )
    }

    /// Miles between this visit and the closest earlier visit that has an odometer.
    public static func milesSincePrevious(_ visit: MaintenanceVisit, in visits: [MaintenanceVisit]) -> Int? {
        guard let odometer = visit.odometer else { return nil }
        let earlier = visits.filter { other in
            guard other.ids != visit.ids, other.odometer != nil else { return false }
            if other.serviceDate != visit.serviceDate { return other.serviceDate < visit.serviceDate }
            return other.createdAt < visit.createdAt
        }
        guard let previous = earlier.max(by: { lhs, rhs in
            if lhs.serviceDate != rhs.serviceDate { return lhs.serviceDate < rhs.serviceDate }
            return lhs.createdAt < rhs.createdAt
        }), let before = previous.odometer, odometer >= before else { return nil }
        return odometer - before
    }
}

/// Quick-add chips on the empty reminders card.
public struct MaintenancePreset: Equatable, Sendable, Identifiable {
    public var id: String
    public var intervalMiles: Int?
    public var repeatDays: Int?

    public static let all: [MaintenancePreset] = [
        MaintenancePreset(id: "oil", intervalMiles: 15_000, repeatDays: nil),
        MaintenancePreset(id: "dot", intervalMiles: nil, repeatDays: 365),
        MaintenancePreset(id: "tires", intervalMiles: nil, repeatDays: nil),
    ]
}

/// One-time move from "repeat = span between start and due" to the explicit day interval.
public enum MaintenanceIntervalMigration {
    /// The span old iOS builds repeated a date reminder by, or `nil` when it did not repeat.
    public static func derivedRepeatDays(_ task: MaintenanceTask, calendar: Calendar) -> Int? {
        guard task.repeatIntervalDays == nil,
              task.reminderType == .date,
              let dueText = task.dueDate,
              let start = MaintenanceMileage.parseDay(String(task.startDate.prefix(10)), calendar: calendar),
              let due = MaintenanceMileage.parseDay(String(dueText.prefix(10)), calendar: calendar)
        else { return nil }
        let span = calendar.dateComponents([.day], from: start, to: due).day ?? 0
        return span > 0 ? span : nil
    }
}
