import Foundation

/// One-tap Class 8 reminders. The driver can change every number before saving.
public struct MaintenancePreset: Equatable, Sendable, Identifiable {
    public var id: String
    public var titleEN: String
    public var titleRU: String
    public var titleES: String
    public var titleFR: String
    public var reminderType: MaintenanceReminderType
    public var intervalMiles: Double?
    public var repeatIntervalDays: Int?
    public var categoryID: String

    public init(
        id: String,
        titleEN: String,
        titleRU: String,
        titleES: String,
        titleFR: String,
        reminderType: MaintenanceReminderType,
        intervalMiles: Double? = nil,
        repeatIntervalDays: Int? = nil,
        categoryID: String
    ) {
        self.id = id
        self.titleEN = titleEN
        self.titleRU = titleRU
        self.titleES = titleES
        self.titleFR = titleFR
        self.reminderType = reminderType
        self.intervalMiles = intervalMiles
        self.repeatIntervalDays = repeatIntervalDays
        self.categoryID = categoryID
    }

    public func title(languageCode: String) -> String {
        switch languageCode {
        case "ru": return titleRU
        case "es": return titleES
        case "fr": return titleFR
        default: return titleEN
        }
    }
}

public enum MaintenancePresets {
    public static let all: [MaintenancePreset] = [
        MaintenancePreset(
            id: "oil",
            titleEN: "Oil change",
            titleRU: "Замена масла",
            titleES: "Cambio de aceite",
            titleFR: "Vidange",
            reminderType: .miles,
            intervalMiles: 15_000,
            categoryID: "oil"
        ),
        MaintenancePreset(
            id: "pm",
            titleEN: "PM service",
            titleRU: "Плановое ТО",
            titleES: "Servicio PM",
            titleFR: "Entretien PM",
            reminderType: .milesOrDate,
            intervalMiles: 35_000,
            repeatIntervalDays: 180,
            categoryID: "pm"
        ),
        MaintenancePreset(
            id: "tires",
            titleEN: "Tires",
            titleRU: "Шины",
            titleES: "Llantas",
            titleFR: "Pneus",
            reminderType: .miles,
            intervalMiles: 50_000,
            categoryID: "tires"
        ),
        MaintenancePreset(
            id: "airDryer",
            titleEN: "Air dryer",
            titleRU: "Осушитель воздуха",
            titleES: "Secador de aire",
            titleFR: "Dessiccateur d'air",
            reminderType: .date,
            repeatIntervalDays: 365,
            categoryID: "airDryer"
        ),
        MaintenancePreset(
            id: "dot",
            titleEN: "DOT inspection",
            titleRU: "Осмотр DOT",
            titleES: "Inspección DOT",
            titleFR: "Inspection DOT",
            reminderType: .date,
            repeatIntervalDays: 365,
            categoryID: "dot"
        ),
        MaintenancePreset(
            id: "dpf",
            titleEN: "DPF",
            titleRU: "Сажевый фильтр",
            titleES: "Filtro DPF",
            titleFR: "Filtre DPF",
            reminderType: .miles,
            intervalMiles: 300_000,
            categoryID: "dpf"
        ),
    ]
}
