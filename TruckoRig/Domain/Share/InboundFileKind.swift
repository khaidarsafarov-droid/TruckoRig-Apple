import Foundation

/// Where a shared or opened file is stored after the driver picks a type.
public enum InboundFileSection: String, Codable, Equatable, Sendable {
    case loads
    case diesel
    case paycheck
    case expenses
    case maintenance
    case gallery
}

/// Document types the journal can file.
///
/// Order is the Android type-choice keyboard, then the other places a file can land.
/// There is no open MyFinance pull request that replaces this list (checked 2026-12-05;
/// open pulls are dependency bumps). Sources, in order, on `truckerload/` `main`:
///
/// 1–4 `TelegramReceiptKeyboard.inline` — load, diesel, DEF, paycheck
///     (`sync/telegram/TelegramReceiptKeyboard.kt`).
/// 5 Rate confirmation — the add-load document (`AddLoadDocumentSection`, string
///     `add_load_input_label`). It is a load document with its own label.
/// 6 Other expenses — drawer entry `MISC_EXPENSES` (`AppDrawer.kt`).
/// 7 Maintenance — drawer section `drawer_section_maintenance`. Shop receipts are filed
///     on the maintenance screen (`MaintenanceReceiptHint`).
/// 8–9 Truck and Other — `ScanDocumentCategory` after the kinds already listed.
public enum InboundFileKind: String, Codable, CaseIterable, Equatable, Sendable {
    case load
    case diesel
    case def
    case paycheck
    case rateConfirmation
    case expenses
    case maintenance
    case truck
    case other

    /// Shown top to bottom. Do not sort alphabetically.
    public static let pickerOrder: [InboundFileKind] = [
        .load,
        .diesel,
        .def,
        .paycheck,
        .rateConfirmation,
        .expenses,
        .maintenance,
        .truck,
        .other,
    ]

    public var section: InboundFileSection {
        switch self {
        case .load, .rateConfirmation:
            return .loads
        case .diesel, .def:
            return .diesel
        case .paycheck:
            return .paycheck
        case .expenses:
            return .expenses
        case .maintenance:
            return .maintenance
        case .truck, .other:
            return .gallery
        }
    }

    /// Gallery folder. Fuel, pay, and expenses have their own journals, so they stay nil.
    public var scanCategory: ScanDocumentCategory? {
        switch self {
        case .load, .rateConfirmation:
            return .load
        case .truck:
            return .truck
        case .other:
            return .other
        case .diesel, .def, .paycheck, .expenses, .maintenance:
            return nil
        }
    }

    /// Android `TelegramReceiptWriter` stores DEF in the diesel journal with this marker.
    public var marksDEF: Bool { self == .def }

    public var titleKey: String {
        switch self {
        case .load: return "share.kind.load"
        case .diesel: return "share.kind.diesel"
        case .def: return "share.kind.def"
        case .paycheck: return "share.kind.paycheck"
        case .rateConfirmation: return "share.kind.rateConfirmation"
        case .expenses: return "share.kind.expenses"
        case .maintenance: return "share.kind.maintenance"
        case .truck: return "share.kind.truck"
        case .other: return "share.kind.other"
        }
    }
}

/// How one chosen type is filed. Spreadsheets of fuel go through the diesel workbook.
public struct InboundFileRoute: Equatable, Sendable {
    public var kind: InboundFileKind
    public var section: InboundFileSection
    public var scanCategory: ScanDocumentCategory?
    public var marksDEF: Bool
    public var importSpreadsheet: Bool

    public init(
        kind: InboundFileKind,
        section: InboundFileSection,
        scanCategory: ScanDocumentCategory?,
        marksDEF: Bool,
        importSpreadsheet: Bool
    ) {
        self.kind = kind
        self.section = section
        self.scanCategory = scanCategory
        self.marksDEF = marksDEF
        self.importSpreadsheet = importSpreadsheet
    }
}

public enum InboundFileRouter {
    public static func route(kind: InboundFileKind, fileName: String?) -> InboundFileRoute {
        let ext = (fileName as NSString?)?.pathExtension.lowercased() ?? ""
        let sheet = ["xlsx", "xls", "csv"].contains(ext)
        let fuel = kind == .diesel || kind == .def
        return InboundFileRoute(
            kind: kind,
            section: kind.section,
            scanCategory: kind.scanCategory,
            marksDEF: kind.marksDEF,
            importSpreadsheet: sheet && fuel
        )
    }
}

/// What the share sheet or an Open In hand-off does with one file.
public enum InboundFileDecision: Equatable, Sendable {
    case importLoads([ShareLoadFields])
    case chooseType
    case unreadable
}

/// A file that is not a load asks for a type. It never uses the retired “not a load” refusal.
public enum InboundFileGate {
    /// Copy that used to be shown and must not come back. English, Russian, Spanish, French,
    /// including the Android share-sheet wording and the previous iOS share wording.
    public static let retiredNotALoadPhrases: [String] = [
        "This doesn't look like a load, so nothing was added.",
        "This doesn't look like a load. Nothing was added.",
        "Это не груз. Ничего не добавлено.",
        "Похоже, это не груз. Ничего не добавлено.",
        "Esto no parece un viaje, así que no se añadió nada.",
        "Esto no parece una carga. No se añadió nada.",
        "Cela ne ressemble pas à un voyage, donc rien n'a été ajouté.",
        "Ça ne ressemble pas à un chargement. Rien n'a été ajouté.",
    ]

    public static let openExtensions: Set<String> = ["pdf", "xlsx", "xls", "csv"]

    public static func acceptsOpen(pathExtension: String) -> Bool {
        openExtensions.contains(pathExtension.lowercased())
    }

    public static func decide(
        text: String,
        fileName: String? = nil,
        hasFile: Bool,
        reference: Date = Date()
    ) -> InboundFileDecision {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return hasFile ? .chooseType : .unreadable
        }
        switch ShareLoadClassifier.classify(text: trimmed, fileName: fileName, reference: reference) {
        case .accepted(let loads) where !loads.isEmpty:
            return .importLoads(loads)
        case .accepted, .rejected:
            return .chooseType
        }
    }

    /// True only when the UI would show one of `retiredNotALoadPhrases`. The gate never does.
    public static func usesNotALoadRefusal(_ decision: InboundFileDecision) -> Bool {
        switch decision {
        case .importLoads, .chooseType, .unreadable:
            return false
        }
    }

    public static func refusalCopy(for decision: InboundFileDecision) -> String? {
        usesNotALoadRefusal(decision) ? retiredNotALoadPhrases[0] : nil
    }
}
