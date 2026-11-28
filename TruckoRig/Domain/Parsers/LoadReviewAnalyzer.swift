import Foundation

/// How sure the parser is about one field: `.low` values are outlined for the driver to check.
public enum FieldConfidence: Sendable {
    case high, medium, low

    /// 0.95 = explicit label next to the value, 0.70 = value found in the text without a label, 0.50 = not backed.
    public var score: Double {
        switch self {
        case .high: return 0.95
        case .medium: return 0.70
        case .low: return 0.50
        }
    }
}

/// The fields a review can grade.
public enum ReviewField: String, Sendable, CaseIterable { case rate, miles, tripId, pickup, delivery, date }

/// Things worth a second look before saving, independent of missing fields.
public enum ReviewFlag: String, Sendable, CaseIterable {
    case rpmLow, rpmHigh, revised, pickupAfterDelivery, stopOrder
}

/// An appointment window as text: ISO date and "HH:mm" times.
public struct TimeWindowText: Equatable, Sendable {
    public let date: String?
    public let start: String?
    public let end: String?

    /// "2026-12-05 08:00–16:00", "08:00", or the date alone.
    public var summary: String? {
        let time = [start, end].compactMap { $0 }.joined(separator: "–")
        let parts = [date, time.isEmpty ? nil : time].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }
}

/// Review data for a parsed draft: per-field confidence, warnings, broker and appointment windows.
public struct LoadReview: Equatable, Sendable {
    public let confidence: [ReviewField: FieldConfidence]
    public let flags: Set<ReviewFlag>
    public let broker: String?
    public let pickupWindow: TimeWindowText?
    public let deliveryWindow: TimeWindowText?

    /// Filled fields the driver should double-check (blank ones are covered by completeness).
    public var lowConfidence: Set<ReviewField> { Set(confidence.filter { $0.value == .low }.map(\.key)) }
}

/// Port of Android `LoadReviewAnalyzer`.
public enum LoadReviewAnalyzer {

    static let minRPM = 0.5
    static let maxRPM = 12.0

    private static let revised = Rx(
        "\\b(?:revised|amended|re-?issued|corrected|updated\\s+rate)\\b|исправлен|обновл[её]н|revisad[oa]|corregid[oa]"
    )
    private static let rateLabel = Rx(
        "rate|total|pay|line\\s*haul|linehaul|amount|flat|\\$|" + LoadSynonyms.rate.joined(separator: "|")
    )
    private static let milesLabel = Rx("\\bmi(?:les?)?\\b|distance|millas|миль|км|\\bkm\\b")
    private static let idLabel = Rx("load|trip|order|pro\\b|po\\b|ref|confirmation|#|carga|рейс|груз|viaje")
    private static let digitComma = Rx("(?<=\\d),(?=\\d{3})")

    /// The broker named in the text, if it is one of the well-known ones.
    public static func broker(in text: String) -> String? { BrokerDetector.detect(text) }

    public static func analyze(_ text: String, fields: LoadFields, today: Date = Date()) -> LoadReview {
        let plain = digitComma.replacing(in: text, with: "")
        let windows = StopWindowParser.parse(text, referenceYear: ParserDay(today).year)
        let pickup = windows.first { $0.role == .pickup }
        let delivery = windows.last { $0.role == .delivery }
        return LoadReview(
            confidence: confidence(plain, fields, windows),
            flags: flags(text, fields, windows, pickup, delivery),
            broker: BrokerDetector.detect(text),
            pickupWindow: pickup.map(textOf),
            deliveryWindow: delivery.map(textOf)
        )
    }

    private static func textOf(_ window: StopWindowParser.StopWindow) -> TimeWindowText {
        TimeWindowText(date: window.date?.iso, start: window.start?.text, end: window.end?.text)
    }

    private static func confidence(
        _ plain: String,
        _ fields: LoadFields,
        _ windows: [StopWindowParser.StopWindow]
    ) -> [ReviewField: FieldConfidence] {
        [
            .rate: numberConfidence(plain, fields.rate > 0 ? fields.rate : nil, rateLabel),
            .miles: numberConfidence(plain, fields.miles > 0 ? fields.miles : nil, milesLabel),
            .tripId: labeledText(plain, fields.tripId, idLabel),
            .pickup: placeConfidence(plain, fields.pointA),
            .delivery: placeConfidence(plain, fields.pointB),
            .date: dateConfidence(fields.date, windows),
        ]
    }

    private static func grade(_ lines: [String], _ label: Rx) -> FieldConfidence {
        if lines.contains(where: { label.containsMatch(in: $0) }) { return .high }
        return lines.isEmpty ? .low : .medium
    }

    private static func numberConfidence(_ plain: String, _ value: Double?, _ label: Rx) -> FieldConfidence {
        guard let value else { return .low }
        let number: String
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            number = "\(Int(value))(?:\\.0+)?"
        } else {
            let cents = String(format: "%.2f", value)
            number = NSRegularExpression.escapedPattern(for: cents) + "|" +
                NSRegularExpression.escapedPattern(for: cents.hasSuffix("0") ? String(cents.dropLast()) : cents)
        }
        let regex = Rx("(?<![\\d.])(?:\(number))(?![\\d])")
        return grade(plain.components(separatedBy: "\n").filter { regex.containsMatch(in: $0) }, label)
    }

    private static func labeledText(_ plain: String, _ value: String, _ label: Rx) -> FieldConfidence {
        guard !value.isEmpty else { return .low }
        let lines = plain.components(separatedBy: "\n").filter { $0.range(of: value, options: .caseInsensitive) != nil }
        return grade(lines, label)
    }

    private static func placeConfidence(_ plain: String, _ value: String) -> FieldConfidence {
        guard !value.isEmpty else { return .low }
        let city = value.split(separator: ",", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        let inText = !city.isEmpty && plain.range(of: city, options: .caseInsensitive) != nil
        let place = LoadFields.isPlace(value)
        if place && inText { return .high }
        return place || inText ? .medium : .low
    }

    private static func dateConfidence(_ date: Date?, _ windows: [StopWindowParser.StopWindow]) -> FieldConfidence {
        guard let date else { return .low }
        let day = ParserDay(date)
        return windows.contains { $0.date == day } ? .high : .medium
    }

    private static func flags(
        _ text: String,
        _ fields: LoadFields,
        _ windows: [StopWindowParser.StopWindow],
        _ pickup: StopWindowParser.StopWindow?,
        _ delivery: StopWindowParser.StopWindow?
    ) -> Set<ReviewFlag> {
        var out: Set<ReviewFlag> = []
        if fields.rate > 0 && fields.miles > 0 {
            let rpm = fields.rate / fields.miles
            if rpm < minRPM { out.insert(.rpmLow) }
            if rpm > maxRPM { out.insert(.rpmHigh) }
        }
        if revised.containsMatch(in: text) { out.insert(.revised) }
        if let a = pickup?.startKey, let b = delivery?.startKey, a.lexicographicallyPrecedes(b) == false, a != b {
            out.insert(.pickupAfterDelivery)
        }
        let keys = windows.compactMap(\.startKey)
        if zip(keys, keys.dropFirst()).contains(where: { $1.lexicographicallyPrecedes($0) }) { out.insert(.stopOrder) }
        return out
    }
}
