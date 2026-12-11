import Foundation

/// ТО mileage from journal loads. Port of `MaintenanceMileageUseCase` and
/// `MaintenanceProgressCalculator`.
///
/// Formulas (all whole-mile arithmetic):
/// - targetOdometer = baseOdometer + targetInterval
/// - milesSinceService = Σ load.miles over loads that were **completed after the service moment**
///   (see `countsAfterService`)
/// - currentOdometer = baseOdometer + milesSinceService
/// - remainingMiles = targetOdometer - currentOdometer
///
/// The base odometer is the reading at the service moment. A load already finished before the
/// service, even on the same calendar day, is inside that reading and is not counted again. A load
/// that is not finished yet (tomorrow's pickup, a trip still on the road) has not been driven.
public enum MaintenanceMileage {

    /// Ignore single-load outliers (corrupt / non-mile values).
    public static let maxPlausibleLoadMiles: Int64 = 15_000

    /// The instant a service happened, with the bounds of its calendar day.
    public struct ServiceMoment: Equatable, Sendable {
        public var atMillis: Int64
        public var dayIso: String
        public var dayEndMillis: Int64
    }

    public static func millis(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
    }

    /// The service moment of a task. The task keeps the exact time it was added (or last marked
    /// done) in `createdAt`; `startDate` is the day the driver picked.
    /// - startDate is the local day of createdAt: the exact createdAt time.
    /// - any other day (back-dated, future-dated, or an old date-only record): the **end** of that
    ///   day. The safe fallback: only loads finished on a later day count.
    public static func serviceMoment(startDate: String, createdAtMillis: Int64, calendar: Calendar) -> ServiceMoment {
        let created = Date(timeIntervalSince1970: Double(createdAtMillis) / 1000)
        let createdDay = isoDay(created, calendar: calendar)
        let dayIso = parseDay(String(startDate.trimmingCharacters(in: .whitespaces).prefix(10)), calendar: calendar)
            .map { isoDay($0, calendar: calendar) } ?? createdDay
        let dayStart = parseDay(dayIso, calendar: calendar) ?? calendar.startOfDay(for: created)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let dayEndMillis = millis(dayEnd)
        let at = dayIso == createdDay ? createdAtMillis : dayEndMillis - 1
        return ServiceMoment(atMillis: at, dayIso: dayIso, dayEndMillis: dayEndMillis)
    }

    public static func serviceMoment(task: MaintenanceTask, calendar: Calendar) -> ServiceMoment {
        serviceMoment(startDate: task.startDate, createdAtMillis: task.createdAt, calendar: calendar)
    }

    public struct LoadInput: Equatable, Sendable {
        public var tripId: String
        public var id: String
        public var miles: Double
        public var date: String
        public var actualFinishDate: String?
        public var lastDeliveryAt: Date?

        public init(
            tripId: String,
            id: String,
            miles: Double,
            date: String,
            actualFinishDate: String? = nil,
            lastDeliveryAt: Date? = nil
        ) {
            self.tripId = tripId
            self.id = id
            self.miles = miles
            self.date = date
            self.actualFinishDate = actualFinishDate
            self.lastDeliveryAt = lastDeliveryAt
        }
    }

    public struct MileageSnapshot: Equatable, Sendable {
        public var targetOdometer: Int64
        public var totalDrivenMiles: Int64
        public var currentOdometer: Int64
        public var remainingMiles: Int64
        public var milesSinceService: Int64
        public var loadCount: Int
        public var isUrgent: Bool
        public var progressFraction: Double
    }

    public static func milesAsLong(_ raw: Double) -> Int64 {
        guard raw.isFinite, raw > 0 else { return 0 }
        return min(Int64(raw.rounded(.toNearestOrAwayFromZero)), maxPlausibleLoadMiles)
    }

    /// True when `load` was **completed after** `service` and already by `now`.
    /// - Finish day typed by the driver (`actualFinishDate`): counts when that day is after the
    ///   service day and not after today. On the service day itself it counts only when the last
    ///   delivery time is known and lies after the service moment on that same day.
    /// - Otherwise the last delivery instant: counts when `service < lastDelivery <= now`.
    /// - Otherwise only the filing date: counts when it is after the service day and not after today.
    /// A load still in progress, or one that has not started, never counts.
    public static func countsAfterService(
        _ load: LoadInput,
        service: ServiceMoment,
        now: Date,
        calendar: Calendar
    ) -> Bool {
        let nowMillis = millis(now)
        let todayIso = isoDay(now, calendar: calendar)
        let lastDel = load.lastDeliveryAt.map(millis).flatMap { $0 > 0 ? $0 : nil }
        if let finish = load.actualFinishDate?.trimmingCharacters(in: .whitespacesAndNewlines), finish.count >= 10 {
            let finishDay = String(finish.prefix(10))
            if finishDay > service.dayIso { return finishDay <= todayIso }
            guard finishDay == service.dayIso, let del = lastDel else { return false }
            return del > service.atMillis && del < service.dayEndMillis
        }
        if let del = lastDel { return del > service.atMillis && del <= nowMillis }
        guard load.date.count >= 10 else { return false }
        let day = String(load.date.prefix(10))
        return day > service.dayIso && day <= todayIso
    }

    public static func calculate(
        baseOdometer: Int64,
        targetInterval: Int64,
        service: ServiceMoment,
        loads: [LoadInput],
        now: Date,
        calendar: Calendar
    ) -> MileageSnapshot {
        var seen = Set<String>()
        var totalDriven: Int64 = 0
        var loadCount = 0

        for load in loads {
            let miles = milesAsLong(load.miles)
            if miles <= 0 { continue }
            if !countsAfterService(load, service: service, now: now, calendar: calendar) { continue }
            let key = load.tripId.isEmpty ? load.id : load.tripId
            if !seen.insert(key).inserted { continue }
            totalDriven += miles
            loadCount += 1
        }
        return snapshot(
            baseOdometer: baseOdometer,
            targetInterval: targetInterval,
            miles: totalDriven,
            loadCount: loadCount
        )
    }

    public static func snapshot(
        baseOdometer: Int64,
        targetInterval: Int64,
        miles: Int64,
        loadCount: Int
    ) -> MileageSnapshot {
        let totalDriven = max(0, miles)
        let safeBase = max(0, baseOdometer)
        let safeInterval = max(0, targetInterval)
        let target = safeBase + safeInterval
        let current = safeBase + totalDriven
        let remaining = target - current
        let urgent = safeInterval > 0 && remaining <= 0
        let fraction: Double
        if safeInterval > 0 {
            fraction = min(1, max(0, Double(totalDriven) / Double(safeInterval)))
        } else {
            fraction = 0
        }
        return MileageSnapshot(
            targetOdometer: target,
            totalDrivenMiles: totalDriven,
            currentOdometer: current,
            remainingMiles: remaining,
            milesSinceService: totalDriven,
            loadCount: loadCount,
            isUrgent: urgent,
            progressFraction: fraction
        )
    }

    public static func progress(
        task: MaintenanceTask,
        loads: [LoadInput],
        today: Date,
        week: TruckingWeek,
        calibration: OdometerCalibration? = nil
    ) -> MaintenanceProgress {
        let calendar = week.calendar
        var milesSnap: MileageSnapshot?
        if hasMilesPart(task) {
            let base = max(0, Int64((task.odometerAtStart ?? 0).rounded(.toNearestOrAwayFromZero)))
            let interval = max(0, Int64((task.intervalMiles ?? 0).rounded(.toNearestOrAwayFromZero)))
            let service = serviceMoment(task: task, calendar: calendar)
            if let calibration, calibration.at > service.atMillis {
                // A real reading entered after the service replaces the estimate up to that moment.
                let after = calculate(
                    baseOdometer: calibration.value,
                    targetInterval: 0,
                    service: moment(atMillis: calibration.at, calendar: calendar),
                    loads: loads,
                    now: today,
                    calendar: calendar
                )
                milesSnap = snapshot(
                    baseOdometer: base,
                    targetInterval: interval,
                    miles: max(0, after.currentOdometer - base),
                    loadCount: after.loadCount
                )
            } else {
                milesSnap = calculate(
                    baseOdometer: base,
                    targetInterval: interval,
                    service: service,
                    loads: loads,
                    now: today,
                    calendar: calendar
                )
            }
        }
        let date = dateProgress(task: task, today: today, week: week)
        guard let snap = milesSnap else { return date }
        var result = progress(task: task, snapshot: snap)
        if task.dueDate != nil {
            result.daysRemaining = date.daysRemaining
            result.isDue = result.isDue || date.isDue
            result.progressFraction = max(result.progressFraction, date.progressFraction)
        }
        return result
    }

    /// True when the reminder tracks miles: an interval over zero and a miles or legacy base.
    public static func hasMilesPart(_ task: MaintenanceTask) -> Bool {
        if task.reminderType == .miles { return true }
        guard let interval = task.intervalMiles, interval > 0 else { return false }
        return task.odometerAtStart != nil
    }

    /// The exact instant `atMillis`, with the bounds of its local day.
    public static func moment(atMillis: Int64, calendar: Calendar) -> ServiceMoment {
        let date = Date(timeIntervalSince1970: Double(atMillis) / 1000)
        let dayStart = calendar.startOfDay(for: date)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        return ServiceMoment(atMillis: atMillis, dayIso: isoDay(date, calendar: calendar), dayEndMillis: millis(dayEnd))
    }

    private static func progress(task: MaintenanceTask, snapshot snap: MileageSnapshot) -> MaintenanceProgress {
        MaintenanceProgress(
            task: task,
            milesDrivenSinceStart: Double(snap.milesSinceService),
            estimatedOdometer: Double(snap.currentOdometer),
            targetOdometer: Double(snap.targetOdometer),
            milesRemaining: Double(max(0, snap.remainingMiles)),
            daysRemaining: nil,
            isDue: snap.isUrgent,
            loadsCounted: snap.loadCount,
            progressFraction: snap.progressFraction,
            signedMilesRemaining: Double(snap.remainingMiles)
        )
    }

    private static func dateProgress(task: MaintenanceTask, today: Date, week: TruckingWeek) -> MaintenanceProgress {
        let calendar = week.calendar
        let due = task.dueDate.flatMap { parseDay(String($0.prefix(10)), calendar: calendar) }
        let todayDay = calendar.startOfDay(for: today)
        let daysLeft = due.map { Int64(dayDistance(from: todayDay, to: $0, calendar: calendar)) }
        let isDue = due.map { todayDay >= $0 } ?? false
        var fraction = 0.0
        if let due, let start = parseDay(String(task.startDate.prefix(10)), calendar: calendar) {
            let span = dayDistance(from: start, to: due, calendar: calendar)
            let elapsed = dayDistance(from: start, to: todayDay, calendar: calendar)
            fraction = span > 0 ? min(1, max(0, Double(elapsed) / Double(span))) : (isDue ? 1 : 0)
        }
        return MaintenanceProgress(
            task: task,
            milesDrivenSinceStart: 0,
            estimatedOdometer: task.odometerAtStart,
            targetOdometer: nil,
            milesRemaining: nil,
            daysRemaining: daysLeft,
            isDue: isDue,
            loadsCounted: 0,
            progressFraction: fraction
        )
    }

    /// Legacy path used by callers that already summed the miles since the service.
    public static func progress(
        task: MaintenanceTask,
        milesDrivenSinceStart: Double,
        today: Date,
        week: TruckingWeek,
        loadsCounted: Int = 0
    ) -> MaintenanceProgress {
        switch task.reminderType {
        case .miles:
            let base = max(0, Int64((task.odometerAtStart ?? 0).rounded(.toNearestOrAwayFromZero)))
            let interval = max(0, Int64((task.intervalMiles ?? 0).rounded(.toNearestOrAwayFromZero)))
            let snap = snapshot(
                baseOdometer: base,
                targetInterval: interval,
                miles: milesAsLong(milesDrivenSinceStart),
                loadCount: loadsCounted
            )
            return progress(task: task, snapshot: snap)
        case .date:
            return dateProgress(task: task, today: today, week: week)
        }
    }

    public static func shouldNotify(_ progress: MaintenanceProgress) -> Bool {
        if progress.task.isCompleted { return false }
        if progress.task.notifiedAt != nil { return false }
        return progress.isDue
    }

    public static func isoDay(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static func parseDay(_ iso: String, calendar: Calendar) -> Date? {
        let parts = iso.split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else {
            return nil
        }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        return calendar.date(from: components).map { calendar.startOfDay(for: $0) }
    }

    private static func dayDistance(from start: Date, to end: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }
}

public enum MaintenanceVisits {
    public static func group(_ entries: [MaintenanceArchiveEntry]) -> [MaintenanceVisit] {
        let grouped = Dictionary(grouping: entries) { entry in
            VisitKey(date: entry.serviceDate, createdAt: entry.createdAt)
        }
        return grouped.map { key, lines in
            let ordered = lines.sorted { $0.id < $1.id }
            return MaintenanceVisit(
                shopName: ordered.first { !$0.serviceName.trimmingCharacters(in: .whitespaces).isEmpty }?.serviceName ?? "",
                serviceDate: key.date,
                photoPaths: ordered.lazy.map { MaintenancePhotoPaths.split($0.photoPath) }
                    .first { !$0.isEmpty } ?? [],
                createdAt: key.createdAt,
                lines: ordered
            )
        }
        .sorted { lhs, rhs in
            if lhs.serviceDate != rhs.serviceDate { return lhs.serviceDate > rhs.serviceDate }
            return lhs.createdAt > rhs.createdAt
        }
    }

    private struct VisitKey: Hashable {
        var date: String
        var createdAt: Int64
    }
}
