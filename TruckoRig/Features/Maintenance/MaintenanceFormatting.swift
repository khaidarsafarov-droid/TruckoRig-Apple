import SwiftUI

/// Distance, date and money text shared by the ТО screens. Storage is always miles.
struct MaintenanceFormat {
    var system: MeasurementSystem
    var calendar: Calendar

    init(system: MeasurementSystem, calendar: Calendar) {
        self.system = system
        self.calendar = calendar
    }

    init(_ settings: AppSettings) {
        self.init(system: settings.measurementSystem, calendar: settings.truckingWeek.calendar)
    }

    /// "15,000 mi" or "24,140 km".
    func distance(_ miles: Double) -> String {
        let shown = USMoneyFormat.number(MeasurementUnits.displayDistance(miles, system: system))
        return "\(shown) \(unit)"
    }

    var unit: String {
        switch system {
        case .miles: return String(localized: "maintenance.unit.mi")
        case .kilometers: return String(localized: "maintenance.unit.km")
        }
    }

    /// Field text in the driver's unit for a stored mile value.
    func fieldText(_ miles: Double) -> String {
        String(Int64(MeasurementUnits.displayDistance(miles, system: system).rounded(.toNearestOrAwayFromZero)))
    }

    /// Typed text in the driver's unit, as storage miles text.
    func storageText(_ typed: String) -> String {
        UnitEntry.storageDistanceText(typed, system: system)
    }

    /// `yyyy-MM-dd` as a short local date ("Dec 11, 2026").
    func date(_ iso: String) -> String {
        guard let day = MaintenanceMileage.parseDay(String(iso.prefix(10)), calendar: calendar) else { return iso }
        return day.formatted(date: .abbreviated, time: .omitted)
    }

    func money(_ cents: MoneyCents) -> String {
        USMoneyFormat.currency(cents.dollars, fractionDigits: 2)
    }

    /// "Overdue by 1,200 mi" / "Due now" / "Overdue by 3 days" / "Due today" / "8,800 mi left" / "13 days left".
    func statusLine(_ item: MaintenanceProgress) -> String {
        if let miles = MaintenanceStatus.overdueMiles(item) {
            return miles > 0
                ? String(localized: "maintenance.overdue.distance \(distance(Double(miles)))")
                : String(localized: "maintenance.due.now")
        }
        if let days = MaintenanceStatus.overdueDays(item) {
            return days > 0
                ? String(localized: "maintenance.overdue \(days)")
                : String(localized: "maintenance.due.today")
        }
        var parts: [String] = []
        if MaintenanceMileage.hasMilesPart(item.task), let left = item.milesRemaining {
            parts.append(String(localized: "maintenance.left.distance \(distance(left))"))
        }
        if let days = item.daysRemaining {
            parts.append(String(localized: "maintenance.days.left \(days)"))
        }
        return parts.joined(separator: " · ")
    }

    /// "Every 15,000 mi · 180 days", or nil for a one-time reminder.
    func repeatLine(_ task: MaintenanceTask) -> String? {
        var parts: [String] = []
        if let miles = task.intervalMiles, miles > 0 { parts.append(distance(miles)) }
        if let days = task.repeatIntervalDays, days > 0 {
            parts.append(String(localized: "maintenance.repeat.days.value \(days)"))
        }
        guard !parts.isEmpty else { return nil }
        return String(localized: "maintenance.repeat.every \(parts.joined(separator: " · "))")
    }
}

extension MaintenanceCategory {
    var titleKey: LocalizedStringKey {
        switch self {
        case .oil: return "maintenance.category.oil"
        case .tires: return "maintenance.category.tires"
        case .inspection: return "maintenance.category.inspection"
        case .repair: return "maintenance.category.repair"
        case .other: return "maintenance.category.other"
        }
    }

    var systemImage: String {
        switch self {
        case .oil: return "drop.fill"
        case .tires: return "circle.circle"
        case .inspection: return "checklist"
        case .repair: return "wrench.and.screwdriver"
        case .other: return "gearshape"
        }
    }
}

extension MaintenanceHistoryFilter {
    var titleKey: LocalizedStringKey {
        switch self {
        case .all: return "maintenance.filter.all"
        case .oil: return "maintenance.filter.oil"
        case .tires: return "maintenance.filter.tires"
        case .inspection: return "maintenance.filter.inspection"
        case .repair: return "maintenance.filter.repair"
        }
    }
}

extension MaintenanceDueState {
    var accent: Color {
        switch self {
        case .normal: return Color.forestPrimary
        case .dueSoon: return Color.forestPrimary
        case .overdue: return Color.forestError
        }
    }
}

extension MaintenancePreset {
    var titleKey: LocalizedStringKey {
        switch id {
        case "oil": return "maintenance.preset.oil"
        case "dot": return "maintenance.preset.dot"
        default: return "maintenance.preset.tires"
        }
    }

    var title: String {
        switch id {
        case "oil": return String(localized: "maintenance.preset.oil.title")
        case "dot": return String(localized: "maintenance.preset.dot.title")
        default: return String(localized: "maintenance.preset.tires.title")
        }
    }
}

/// A capsule filter or quick-add chip.
struct MaintenanceChip: View {
    var title: LocalizedStringKey
    var selected = false
    var systemImage: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
            }
            .font(.appCaptionMedium)
            .foregroundStyle(selected ? Color.forestOnPrimary : Color.forestText)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                selected ? AnyShapeStyle(Color.forestPrimary) : AnyShapeStyle(Color.forestSurfaceMuted),
                in: Capsule()
            )
            .minimumHitTarget(36)
        }
        .buttonStyle(.plain)
    }
}

extension MaintenanceMileage {
    /// Journal loads as mileage input, with the app's week calendar.
    @MainActor
    static func loads(_ appState: AppState) -> [LoadInput] {
        MaintenanceAlertPoster.mileageLoads(appState, week: appState.settings.truckingWeek)
    }

    /// The truck's one odometer: newest reading (calibration, visit or reminder) + later loads.
    @MainActor
    static func truckEstimate(
        _ appState: AppState,
        loads: [LoadInput],
        now: Date = Date()
    ) -> MaintenanceOdometer.TruckEstimate? {
        MaintenanceOdometer.truckEstimate(
            calibration: appState.settings.odometerCalibration,
            tasks: appState.catalog.maintenance,
            entries: appState.catalog.maintenanceArchive,
            loads: loads,
            now: now,
            calendar: appState.settings.truckingWeek.calendar
        )
    }
}
