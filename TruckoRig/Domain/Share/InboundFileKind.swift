import Foundation

/// Picker rows in the same order as Android `ShareImportType` (MyFinance PR #590).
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

    public static let pickerOrder: [InboundFileKind] = [
        .load, .diesel, .def, .paycheck, .rateConfirmation, .expenses, .maintenance, .truck, .other,
    ]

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

/// File shape after the name and header are read together. Port of `SharedFileFormat`.
public enum InboundFileFormat: String, Codable, Equatable, Sendable {
    case xlsx
    case xls
    case csv
    case pdf
    case image
    case text
    case other
}

/// Screen the existing journal already uses. Port of `ShareImportDestination`.
public enum InboundFileDestination: String, Equatable, Sendable {
    case addLoad
    case dieselSpreadsheet
    case dieselReceipt
    case dieselDEF
    case addPaycheck
    case expenses
    case maintenance
    case galleryTruck
    case galleryOther
}

public struct InboundPickerRow: Equatable, Sendable {
    public var kind: InboundFileKind
    public var enabled: Bool

    public init(kind: InboundFileKind, enabled: Bool) {
        self.kind = kind
        self.enabled = enabled
    }
}

/// Which formats each journal can take, and which screen opens. Port of `ShareImportCatalog`.
public enum InboundFileCatalog {
    public static func accepts(_ kind: InboundFileKind, _ format: InboundFileFormat) -> Bool {
        formats(kind).contains(format)
    }

    public static func destination(
        _ kind: InboundFileKind,
        _ format: InboundFileFormat
    ) -> InboundFileDestination? {
        guard accepts(kind, format) else { return nil }
        switch kind {
        case .load, .rateConfirmation:
            return .addLoad
        case .diesel:
            return format == .xlsx ? .dieselSpreadsheet : .dieselReceipt
        case .def:
            return .dieselDEF
        case .paycheck:
            return .addPaycheck
        case .expenses:
            return .expenses
        case .maintenance:
            return .maintenance
        case .truck:
            return .galleryTruck
        case .other:
            return .galleryOther
        }
    }

    public static func rows(for format: InboundFileFormat) -> [InboundPickerRow] {
        rows(for: [format])
    }

    /// A row is enabled when any file in the share can use it.
    public static func rows(for formats: [InboundFileFormat]) -> [InboundPickerRow] {
        InboundFileKind.pickerOrder.map { kind in
            InboundPickerRow(kind: kind, enabled: formats.contains { accepts(kind, $0) })
        }
    }

    /// The guess is kept only when that row can take one of the files.
    public static func selection(
        _ rows: [InboundPickerRow],
        preselect: InboundFileKind?
    ) -> InboundFileKind? {
        guard let preselect else { return nil }
        let enabled = rows.contains { $0.kind == preselect && $0.enabled }
        return enabled ? preselect : nil
    }

    /// Files that open the same screen as the first file this journal accepts.
    public static func kept(
        _ kind: InboundFileKind,
        formats: [InboundFileFormat]
    ) -> (destination: InboundFileDestination, indexes: [Int])? {
        let matching = formats.enumerated().filter { accepts(kind, $0.element) }
        guard let first = matching.first else { return nil }
        guard let destination = destination(kind, first.element) else { return nil }
        let indexes = matching.compactMap { item -> Int? in
            self.destination(kind, item.element) == destination ? item.offset : nil
        }
        return (destination, indexes)
    }

    /// Classic Excel. Every row stays disabled and the sheet asks for `.xlsx`.
    public static func showsXlsHint(_ format: InboundFileFormat) -> Bool {
        showsXlsHint([format])
    }

    /// The hint is shown only when every file in the share is classic `.xls`.
    public static func showsXlsHint(_ formats: [InboundFileFormat]) -> Bool {
        !formats.isEmpty && formats.allSatisfy { $0 == .xls }
    }

    /// Zip, exe, and anything else the journals do not read.
    public static func isUnsupported(_ format: InboundFileFormat) -> Bool {
        format == .other
    }

    private static func formats(_ kind: InboundFileKind) -> Set<InboundFileFormat> {
        switch kind {
        case .load, .paycheck, .diesel:
            return documentFormats
        case .def:
            return receiptFormats
        case .rateConfirmation:
            return rateFormats
        case .expenses, .maintenance:
            return photoFormats
        case .truck, .other:
            return galleryFormats
        }
    }

    private static let documentFormats: Set<InboundFileFormat> = [.xlsx, .csv, .pdf, .image, .text]
    private static let rateFormats: Set<InboundFileFormat> = [.pdf, .image, .text]
    private static let photoFormats: Set<InboundFileFormat> = [.image]
    private static let receiptFormats: Set<InboundFileFormat> = [.csv, .pdf, .image, .text]
    private static let galleryFormats: Set<InboundFileFormat> = [.pdf, .image]
}

/// Name plus header. Port of `ShareFileFormats.detect` for the extensions iOS receives.
public enum InboundFileFormats {
    public static func detect(fileName: String?, header: Data = Data()) -> InboundFileFormat {
        let ext = (fileName as NSString?)?.pathExtension.lowercased() ?? ""
        if ext == "pdf" || header.starts(with: Data("%PDF".utf8)) { return .pdf }
        if imageExtensions.contains(ext) || isJPEG(header) || isPNG(header) { return .image }
        if ext == "xlsx" || (isZip(header) && (ext == "xls" || ext == "xlsx")) { return .xlsx }
        if ext == "xls", !isZip(header) { return .xls }
        if ext == "csv" { return .csv }
        if ext == "txt" || ext == "text" { return .text }
        return .other
    }

    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif"]

    private static func isZip(_ header: Data) -> Bool {
        header.starts(with: Data([0x50, 0x4B]))
    }

    private static func isJPEG(_ header: Data) -> Bool {
        header.starts(with: Data([0xFF, 0xD8, 0xFF]))
    }

    private static func isPNG(_ header: Data) -> Bool {
        header.count >= 2 && header.starts(with: Data([0x89, 0x50]))
    }
}

/// DEF is not its own column. The diesel location is prefixed, as `TelegramReceiptWriter` does.
public enum InboundFuelLocation {
    public static func text(marksDEF: Bool, location: String?, vendor: String?) -> String {
        let parts = [marksDEF ? "DEF" : nil, location, vendor]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }
}

/// One delivery is imported once across a repeated open, a relaunch, and a second share.
public enum InboundOnceLedger {
    public static let limit = 40

    public static func contains(_ key: String, ledger: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return keys(in: ledger).contains(trimmed)
    }

    public static func remembering(_ key: String, ledger: String) -> String {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ledger }
        let next = (keys(in: ledger).filter { $0 != trimmed } + [trimmed]).suffix(limit)
        return next.joined(separator: "\n")
    }

    private static func keys(in ledger: String) -> [String] {
        ledger.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }
}

/// A file that is not a load asks for a type. It never uses the retired “not a load” refusal.
public enum InboundFileDecision: Equatable, Sendable {
    case importLoads([ShareLoadFields])
    case chooseType
    case unreadable
}

public enum InboundFileGate {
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

    public static let openExtensions: Set<String> = [
        "pdf", "xlsx", "xls", "csv", "txt", "text", "jpg", "jpeg", "png", "heic",
    ]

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

/// Reads and writes the ledger beside the share inbox so the extension and the app agree.
public enum InboundOnceStore {
    public static func isDone(_ key: String, root: URL) -> Bool {
        contains(key, root: root)
    }

    public static func mark(_ key: String, root: URL) {
        let current = (try? String(contentsOf: file(root), encoding: .utf8)) ?? ""
        let next = InboundOnceLedger.remembering(key, ledger: current)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? next.write(to: file(root), atomically: true, encoding: .utf8)
    }

    private static func contains(_ key: String, root: URL) -> Bool {
        let current = (try? String(contentsOf: file(root), encoding: .utf8)) ?? ""
        return InboundOnceLedger.contains(key, ledger: current)
    }

    private static func file(_ root: URL) -> URL {
        root.appendingPathComponent("once.txt")
    }
}

/// Which picker row to highlight. Nil means nothing is preselected.
/// A load `ShareLoadClassifier` already accepts never reaches this.
public enum InboundTypeDetection {
    public static func preselect(
        text: String,
        fileName: String?,
        format: InboundFileFormat,
        spreadsheetParsed: Bool = false
    ) -> InboundFileKind? {
        let guessed = guess(text: text, fileName: fileName, spreadsheetParsed: spreadsheetParsed)
        guard let guessed, InboundFileCatalog.accepts(guessed, format) else { return nil }
        return guessed
    }

    /// True when the workbook has fuel columns the diesel importer can read.
    public static func spreadsheetParsed(_ data: Data, fileName: String) -> Bool {
        guard data.count <= spreadsheetByteLimit else { return false }
        guard let rows = XlsxTableReader.primaryTable(data: data), !rows.isEmpty else { return false }
        let parsed = try? DieselSpreadsheetParser.parse(
            rows: rows,
            fileName: fileName,
            week: TruckingWeek(),
            metricFallback: false
        )
        return parsed != nil
    }

    private static let spreadsheetByteLimit = 16 * 1024 * 1024

    private static func guess(
        text: String,
        fileName: String?,
        spreadsheetParsed: Bool
    ) -> InboundFileKind? {
        if spreadsheetParsed { return .diesel }
        if maintenanceMatches(text, fileName) { return .maintenance }
        if let kind = fromKind(text, fileName) { return kind }
        if let kind = fromLooksLike(text, fileName) { return kind }
        let inferred = ScanDocumentFinder.infer(loadId: nil, fileName: fileName ?? "", ocrText: text)
        return inferred == .truck ? .truck : nil
    }

    private static func fromKind(_ text: String, _ fileName: String?) -> InboundFileKind? {
        switch ReceiptKindClassifier.classify(text, fileName: fileName) {
        case .def:
            return .def
        case .diesel:
            return .diesel
        case .paycheck:
            return .paycheck
        case .load:
            return looksLikeRate(text, fileName) ? .rateConfirmation : .load
        case .unknown:
            return nil
        }
    }

    private static func fromLooksLike(_ text: String, _ fileName: String?) -> InboundFileKind? {
        if looksLikeRate(text, fileName) { return .rateConfirmation }
        if PaycheckTextParser.looksLikePaycheck(text, fileName: fileName) { return .paycheck }
        if DieselTextParser.looksLikeDiesel(text) { return .diesel }
        return nil
    }

    private static func looksLikeRate(_ text: String, _ fileName: String?) -> Bool {
        let source = [fileName?.replacingOccurrences(of: "-", with: " "), text]
            .compactMap { $0 }
            .joined(separator: "\n")
        guard let rateMarkers else { return false }
        let range = NSRange(source.startIndex..., in: source)
        return rateMarkers.firstMatch(in: source, range: range) != nil
    }

    private static func maintenanceMatches(_ text: String, _ fileName: String?) -> Bool {
        let haystack = "\(fileName ?? "") \(text)".lowercased()
        let trimmed = haystack.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return maintenanceTokens.contains { haystack.contains($0) }
    }

    private static let rateMarkers: NSRegularExpression? = {
        let pattern = [
            #"rate[\s\-]*confirmation|load[\s\-]*confirmation|carrier[\s\-]*rate|"#,
            #"load\s*information|estimated\s*rate|IEL\s*PO|pick\s*ups\b|"#,
            #"shipper.{0,80}consignee|bill\s*of\s*lading|rate\s*con\b"#,
        ].joined()
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    private static let maintenanceTokens = [
        "oil change",
        "preventive maintenance",
        "pm service",
        "pm inspection",
        "shop invoice",
        "work order",
        "lube service",
        "техобслуж",
        "техосмотр",
        "замена масла",
        "сервисный чек",
        "чек то",
        "factura de taller",
        "cambio de aceite",
        "facture d'entretien",
        "vidange",
    ]
}
