import Foundation

/// How sure the classifier is. High and Medium show a category pill on Auto-fill.
public enum SmartFileConfidence: String, Codable, Equatable, Sendable {
    case high
    case medium
    case low
}

/// One weighted guess for an opened or shared file.
public struct SmartFileVerdict: Equatable, Sendable {
    public var kind: InboundFileKind?
    public var confidence: SmartFileConfidence
    public var scores: [String: Int]
    public var vetoedLoad: Bool

    public init(
        kind: InboundFileKind?,
        confidence: SmartFileConfidence,
        scores: [String: Int] = [:],
        vetoedLoad: Bool = false
    ) {
        self.kind = kind
        self.confidence = confidence
        self.scores = scores
        self.vetoedLoad = vetoedLoad
    }

    /// High and Medium guesses can skip the type picker.
    public var showsCategoryPill: Bool {
        guard kind != nil else { return false }
        switch confidence {
        case .high, .medium:
            return true
        case .low:
            return false
        }
    }
}

/// Multi-stage classifier for Open In and the share sheet.
///
/// Stages: spreadsheet structure, header lines, filename clues, multilingual keywords,
/// then a parser sanity check. Hard vetoes run last so a settlement with trip lines
/// cannot become a Load.
public enum SmartFileClassifier {
    public static let highScore = 70
    public static let mediumScore = 40

    public static func classify(
        text: String,
        fileName: String? = nil,
        format: InboundFileFormat = .text,
        spreadsheetParsed: Bool = false,
        reference: Date = Date()
    ) -> SmartFileVerdict {
        let haystack = haystack(text: text, fileName: fileName)
        var scores = blankScores()

        if spreadsheetParsed {
            scores[.diesel, default: 0] += 80
        }
        scoreSpreadsheet(text, into: &scores)
        scoreHeaders(text, into: &scores)
        scoreFilename(fileName, into: &scores)
        scoreKeywords(haystack, into: &scores)
        scoreParsers(text: text, fileName: fileName, reference: reference, into: &scores)

        let settlement = isSettlement(haystack)
        let dieselAndDEF = hasDiesel(haystack) && hasDEF(haystack)
        let podWithoutRate = isSignedPOD(haystack) && !hasRateOrLinehaul(haystack)

        if settlement {
            scores[.paycheck, default: 0] += 90
            scores[.load] = 0
            scores[.rateConfirmation] = 0
        }
        if dieselAndDEF {
            scores[.diesel, default: 0] += 80
            scores[.def] = min(scores[.def] ?? 0, 20)
        }
        if podWithoutRate {
            scores[.other, default: 0] += 70
            scores[.load] = 0
            scores[.rateConfirmation] = 0
        }

        let ranked = scores.max { lhs, rhs in
            if lhs.value == rhs.value {
                return tieBreak(lhs.key) > tieBreak(rhs.key)
            }
            return lhs.value < rhs.value
        }
        let bestKind = ranked?.key
        let bestScore = ranked?.value ?? 0
        let kind: InboundFileKind?
        if let bestKind, bestScore >= mediumScore, InboundFileCatalog.accepts(bestKind, format) {
            kind = bestKind
        } else if let bestKind, bestScore >= mediumScore {
            kind = fallbackKind(bestKind, format: format)
        } else {
            kind = nil
        }

        let confidence: SmartFileConfidence
        if kind == nil || bestScore < mediumScore {
            confidence = .low
        } else if bestScore >= highScore {
            confidence = .high
        } else {
            confidence = .medium
        }

        return SmartFileVerdict(
            kind: kind,
            confidence: confidence,
            scores: Dictionary(uniqueKeysWithValues: scores.map { ($0.key.rawValue, $0.value) }),
            vetoedLoad: settlement || podWithoutRate
        )
    }

    // MARK: - Stages

    private static func scoreSpreadsheet(_ text: String, into scores: inout [InboundFileKind: Int]) {
        let header = headerLines(text)
        if matches(header, dieselSheetHeaders) {
            scores[.diesel, default: 0] += 35
        }
        if matches(header, paycheckSheetHeaders) {
            scores[.paycheck, default: 0] += 30
        }
    }

    private static func scoreHeaders(_ text: String, into scores: inout [InboundFileKind: Int]) {
        let header = headerLines(text)
        if matches(header, settlementMarkers) {
            scores[.paycheck, default: 0] += 40
        }
        if matches(header, rateMarkers) {
            scores[.rateConfirmation, default: 0] += 35
            scores[.load, default: 0] += 20
        }
        if matches(header, dieselMarkers) {
            scores[.diesel, default: 0] += 25
        }
        if matches(header, maintenanceMarkers) {
            scores[.maintenance, default: 0] += 30
        }
        if matches(header, expenseMarkers) {
            scores[.expenses, default: 0] += 28
        }
    }

    private static func scoreFilename(_ fileName: String?, into scores: inout [InboundFileKind: Int]) {
        guard let fileName, !fileName.isEmpty else { return }
        let name = fileName.replacingOccurrences(of: "-", with: " ")
        if matches(name, settlementMarkers) || matches(name, settlementFileNames) {
            scores[.paycheck, default: 0] += 45
        }
        if matches(name, rateMarkers) {
            scores[.rateConfirmation, default: 0] += 40
        }
        if matches(name, dieselMarkers) {
            scores[.diesel, default: 0] += 30
        }
        if matches(name, maintenanceMarkers) {
            scores[.maintenance, default: 0] += 30
        }
        if matches(name, expenseMarkers) {
            scores[.expenses, default: 0] += 25
        }
        if matches(name, podMarkers) {
            scores[.other, default: 0] += 20
        }
    }

    private static func scoreKeywords(_ haystack: String, into scores: inout [InboundFileKind: Int]) {
        scores[.paycheck, default: 0] += keywordScore(haystack, settlementMarkers, cap: 40)
        scores[.rateConfirmation, default: 0] += keywordScore(haystack, rateMarkers, cap: 30)
        scores[.load, default: 0] += keywordScore(haystack, loadMarkers, cap: 30)
        scores[.diesel, default: 0] += keywordScore(haystack, dieselMarkers, cap: 30)
        scores[.def, default: 0] += keywordScore(haystack, defMarkers, cap: 25)
        scores[.maintenance, default: 0] += keywordScore(haystack, maintenanceMarkers, cap: 30)
        scores[.expenses, default: 0] += keywordScore(haystack, expenseMarkers, cap: 30)
        scores[.other, default: 0] += keywordScore(haystack, podMarkers, cap: 20)
        scores[.truck, default: 0] += keywordScore(haystack, truckMarkers, cap: 20)
    }

    private static func scoreParsers(
        text: String,
        fileName: String?,
        reference: Date,
        into scores: inout [InboundFileKind: Int]
    ) {
        if PaycheckTextParser.parse(text, fileName: fileName) != nil
            || PaycheckTextParser.looksLikePaycheck(text, fileName: fileName) {
            scores[.paycheck, default: 0] += 25
        }
        if DieselTextParser.parse(text) != nil {
            scores[.diesel, default: 0] += 25
        }
        switch ShareLoadClassifier.classify(text: text, fileName: fileName, reference: reference) {
        case .accepted(let loads) where !loads.isEmpty:
            scores[.load, default: 0] += 30
            if looksLikeRate(text, fileName) {
                scores[.rateConfirmation, default: 0] += 20
            }
        case .accepted, .rejected:
            break
        }
        let maintenance = MaintenanceScanSeed.from(text)
        if maintenance.totalCents != nil || maintenance.vendor != nil {
            scores[.maintenance, default: 0] += 15
        }
        let expense = ExpenseScanSeed.from(text)
        if expense.totalCents != nil {
            scores[.expenses, default: 0] += 12
        }
        switch ReceiptKindClassifier.classify(text, fileName: fileName) {
        case .paycheck:
            scores[.paycheck, default: 0] += 25
        case .diesel:
            scores[.diesel, default: 0] += 25
        case .def:
            scores[.def, default: 0] += 35
        case .load:
            scores[.load, default: 0] += 10
        case .unknown:
            break
        }
        if matches(haystack(text: text, fileName: fileName), maintenanceMarkers) {
            scores[.maintenance, default: 0] += 30
        }
        if matches(haystack(text: text, fileName: fileName), expenseMarkers) {
            scores[.expenses, default: 0] += 25
        }
    }

    // MARK: - Veto helpers

    private static func isSettlement(_ haystack: String) -> Bool {
        matches(haystack, settlementMarkers) || matches(haystack, settlementFileNames)
    }

    private static func hasDiesel(_ haystack: String) -> Bool {
        matches(haystack, dieselProduct)
    }

    private static func hasDEF(_ haystack: String) -> Bool {
        matches(haystack, defMarkers)
    }

    private static func isSignedPOD(_ haystack: String) -> Bool {
        matches(haystack, podMarkers)
    }

    private static func hasRateOrLinehaul(_ haystack: String) -> Bool {
        matches(haystack, rateOrLinehaul)
    }

    private static func looksLikeRate(_ text: String, _ fileName: String?) -> Bool {
        matches(haystack(text: text, fileName: fileName), rateMarkers)
    }

    // MARK: - Scoring helpers

    private static func haystack(text: String, fileName: String?) -> String {
        [fileName?.replacingOccurrences(of: "-", with: " "), text]
            .compactMap { $0 }
            .joined(separator: "\n")
    }

    private static func headerLines(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).prefix(12).joined(separator: "\n")
    }

    private static func blankScores() -> [InboundFileKind: Int] {
        Dictionary(uniqueKeysWithValues: InboundFileKind.allCases.map { ($0, 0) })
    }

    private static func keywordScore(_ text: String, _ markers: [Rx], cap: Int) -> Int {
        let hits = markers.reduce(0) { $0 + ($1.containsMatch(in: text) ? 8 : 0) }
        return min(hits, cap)
    }

    private static func matches(_ text: String, _ markers: [Rx]) -> Bool {
        markers.contains { $0.containsMatch(in: text) }
    }

    private static func fallbackKind(_ kind: InboundFileKind, format: InboundFileFormat) -> InboundFileKind? {
        if InboundFileCatalog.accepts(kind, format) { return kind }
        if kind == .rateConfirmation, InboundFileCatalog.accepts(.load, format) { return .load }
        if kind == .def, InboundFileCatalog.accepts(.diesel, format) { return .diesel }
        return nil
    }

    /// Lower number wins a tie so a settlement beats a load that shares trip words.
    private static func tieBreak(_ kind: InboundFileKind) -> Int {
        switch kind {
        case .paycheck: return 0
        case .diesel: return 1
        case .def: return 2
        case .maintenance: return 3
        case .expenses: return 4
        case .rateConfirmation: return 5
        case .load: return 6
        case .truck: return 7
        case .other: return 8
        }
    }

    // MARK: - Markers (EN / RU / ES / FR)

    private static let settlementMarkers: [Rx] = [
        Rx(#"net\s*pay|driver\s*settlement|pay\s*period|gross\s*pay|deductions?"#),
        Rx(#"\bytd\b|year[\s-]*to[\s-]*date|settlement\s*(?:summary|total|statement)?"#),
        Rx(#"pay\s*stub|paycheck|pay\s*statement|owner\s*operator\s*settlement"#),
        Rx(#"зарплат|расч[её]тн|нетто|к\s*выплате|расчетный\s*лист"#),
        Rx(#"liquidaci[oó]n|pago\s*neto|n[oó]mina|periodo\s*de\s*pago"#),
        Rx(#"r[eè]glement|salaire\s*net|bulletin\s*de\s*paie|p[eé]riode\s*de\s*paie"#),
    ]

    private static let settlementFileNames: [Rx] = [
        Rx(#"settlement\s*\d{1,2}[./-]\d{1,2}"#),
        Rx(#"settlement"#),
    ]

    private static let rateMarkers: [Rx] = [
        Rx(#"rate[\s\-]*confirmation|load[\s\-]*confirmation|carrier[\s\-]*rate|rate\s*con\b"#),
        Rx(#"load\s*information|estimated\s*rate|IEL\s*PO|line[\s\-]*haul"#),
        Rx(#"подтверждени[ея]\s*ставки|confirmaci[oó]n\s*de\s*tarifa|confirmation\s*de\s*tarif"#),
    ]

    private static let loadMarkers: [Rx] = [
        Rx(#"load\s*(?:#|no\.?|number|id)|trip\s*id|pro\s*#"#),
        Rx(#"\bshipper\b|\bconsignee\b|pick\s*up|delivery"#),
        Rx(#"груз|viaje|chargement"#),
    ]

    private static let dieselMarkers: [Rx] = [
        Rx(#"\bdiesel\b|\bulsd\b|#\s*2\s*diesel|fuel\s*receipt|pump\s*total"#),
        Rx(#"gallons?|\bgal\b|price\s*per\s*gal"#),
        Rx(#"дизел|топлив|combustible|gasoil|carburant"#),
    ]

    private static let dieselProduct: [Rx] = [
        Rx(#"\bulsd\b|#\s*[12]\s*diesel|diesel\s*#\s*[12]|\bdiesel\b|\bДТ\b|дизел"#),
    ]

    private static let defMarkers: [Rx] = [
        Rx(#"\bDEF\b|diesel\s*exh(?:aust)?\.?\s*fl(?:ui)?d|\bad[\s\-]?blue\b|мочевин"#),
    ]

    private static let maintenanceMarkers: [Rx] = [
        Rx(#"oil\s*change|preventive\s*maintenance|pm\s*service|shop\s*invoice|work\s*order"#),
        Rx(#"lube\s*service|техобслуж|техосмотр|замена\s*масла|сервисный\s*чек|\bчек\s*то\b|\bТО\b"#),
        Rx(#"factura\s*de\s*taller|cambio\s*de\s*aceite|facture\s*d'entretien|vidange"#),
    ]

    private static let expenseMarkers: [Rx] = [
        Rx(#"\blumper\b|\btoll\b|\bscale\b|cat\s*scale|weigh\s*station"#),
        Rx(#"погрузк|платн\w*\s*дорог|весы|peaje|bascule|d[eé]chargement"#),
    ]

    private static let podMarkers: [Rx] = [
        Rx(#"proof\s*of\s*delivery|\bPOD\b|bill\s*of\s*lading|\bBOL\b"#),
        Rx(#"signed\s*by|receiver\s*signature|delivery\s*receipt"#),
        Rx(#"товарно.?транспорт|накладн|preuve\s*de\s*livraison|conocimiento\s*de\s*embarque"#),
    ]

    private static let rateOrLinehaul: [Rx] = [
        Rx(#"line[\s\-]*haul|total\s*rate|estimated\s*rate|rate\s*confirmation|carrier\s*rate"#),
        Rx(#"ставка|tarifa|tarif\s*total"#),
    ]

    private static let truckMarkers: [Rx] = [
        Rx(#"registration|cab\s*card|ifta|irp|insurance\s*card|truck\s*photo"#),
    ]

    private static let dieselSheetHeaders: [Rx] = [
        Rx(#"gallons|diesel|fuel|merchant|invoice"#),
    ]

    private static let paycheckSheetHeaders: [Rx] = [
        Rx(#"net\s*pay|gross\s*pay|settlement|deduction"#),
    ]
}
