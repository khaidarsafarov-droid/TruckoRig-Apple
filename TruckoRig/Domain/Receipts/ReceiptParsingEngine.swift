import Foundation

/// One reading of a document (`FieldConfidence` badges per field), in integers so both apps compare exactly: cents and thousandths of a gallon.
public struct ReceiptReading: Equatable, Sendable {
    public var kind: ReceiptKind
    public var fields: [String: String] = [:]
    public var confidence: [String: FieldConfidence] = [:]

    public subscript(_ key: String) -> String? { fields[key] }

    mutating func set(_ key: String, _ value: String?, _ level: FieldConfidence) {
        guard let value, !value.isEmpty else { return }
        fields[key] = value
        confidence[key] = level
    }
}

/// One entry point for every scan, shared with Android `ReceiptParsingEngine`. Both apps run the same JSON vectors
/// (`receipt_vectors.json`) against it, so a receipt reads the same on iPhone and Android.
///
/// Field keys: `date` (yyyy-MM-dd business date), `totalCents`, `gallonsMilli`, `ppgMilli`, `grossCents`, `netCents`,
/// `weekEndDate`, `pickupOnly` ("true" when a rate con had only a pickup date).
public enum ReceiptParsingEngine {
    public static func read(
        _ text: String,
        kind: ReceiptKind,
        reference: Date = Date(),
        timeZone: TimeZone = .current
    ) -> ReceiptReading {
        switch kind {
        case .diesel, .def: return diesel(text, kind: kind, reference: reference, timeZone: timeZone)
        case .load: return load(text, reference: reference, timeZone: timeZone)
        case .paycheck: return paycheck(text, reference: reference, timeZone: timeZone)
        case .unknown: return ReceiptReading(kind: .unknown)
        }
    }

    private static func year(_ reference: Date, _ timeZone: TimeZone) -> Int {
        ParserDay(reference, timeZone: timeZone).year
    }

    private static func diesel(
        _ text: String, kind: ReceiptKind, reference: Date, timeZone: TimeZone
    ) -> ReceiptReading {
        var reading = ReceiptReading(kind: kind)
        let text = foldDigitO(text)
        let labeled = DieselTextParser.parse(text, defaultYear: year(reference, timeZone))
        let loose = DieselReceiptExtractor.extract(text)
        if let labeled {
            reading.set("totalCents", cents(labeled.totalAmount), .high)
            reading.set("date", labeled.date.map { String($0.prefix(10)) }, .high)
        } else {
            reading.set("totalCents", loose.totalAmount.flatMap(cents), .medium)
        }
        reading.set("gallonsMilli", (labeled?.gallons ?? loose.gallons).flatMap(milli), .medium)
        reading.set("ppgMilli", (labeled?.pricePerGallon ?? loose.pricePerGallon).flatMap(milli), .medium)
        return reading
    }

    private static func load(_ text: String, reference: Date, timeZone: TimeZone) -> ReceiptReading {
        var reading = ReceiptReading(kind: .load)
        let prepared = StyledTextNormalizer.normalize(ParserInput.prepare(text))
        let today = ParserDay(reference, timeZone: timeZone)
        let pickup = PickupDateFinder.find(prepared, today: today)
        let draft = pickup?.date(timeZone: timeZone, hour: 12) ?? reference
        guard pickup != nil || DeliveryDateFinder.find(prepared, today: today) != nil else { return reading }
        let business = LoadBusinessDate.resolve(text: text, draftDate: draft, reference: reference, timeZone: timeZone)
        reading.set("date", ParserDay(business.date, timeZone: timeZone).iso, business.pickupOnly ? .medium : .high)
        if business.pickupOnly { reading.set("pickupOnly", "true", .medium) }
        return reading
    }

    private static func paycheck(_ text: String, reference: Date, timeZone: TimeZone) -> ReceiptReading {
        var reading = ReceiptReading(kind: .paycheck)
        let defaultYear = year(reference, timeZone)
        guard let parsed = PaycheckTextParser.parse(text, defaultYear: defaultYear) else { return reading }
        reading.set("netCents", cents(parsed.netAmount), .high)
        reading.set("grossCents", parsed.grossAmount.flatMap(cents), .high)
        reading.set("weekEndDate", parsed.weekEndDate.map { String($0.prefix(10)) }, .high)
        reading.set("date", parsed.weekEndDate.map { String($0.prefix(10)) }, .high)
        return reading
    }

    private static let letterOInNumber = Rx(#"(?<=\d)[Oo](?=\d|[.,]\d|\b)"#, options: [])

    /// OCR reads a zero as the letter O inside amounts (`1O0.000 GAL`, `$389.9O`). Same rule as Android.
    static func foldDigitO(_ text: String) -> String {
        letterOInNumber.replacing(in: text, with: "0")
    }

    static func cents(_ amount: Double) -> String? {
        amount > 0 ? String(Int((amount * 100).rounded())) : nil
    }

    static func milli(_ value: Double) -> String? {
        value > 0 ? String(Int((value * 1000).rounded())) : nil
    }
}
