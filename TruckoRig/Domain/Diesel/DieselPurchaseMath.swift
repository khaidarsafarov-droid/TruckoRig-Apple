import Foundation

/// Pure diesel fill math: paid total and discount savings from gallons plus prices.
///
/// Example: 500 gal @ $5.10 list / $4.09 discount → paid $2,045, saved $505.
public enum DieselPurchaseMath {

    /// Printed receipt total minus gallons x price, in cents (Android `DieselReceiptScan.deltaCents`).
    /// Nil when either side is missing. The printed total is what is saved; this only explains the gap.
    public static func printedDeltaCents(printed: Double, calculated: Double?) -> Int? {
        guard printed > 0, let calculated, calculated > 0 else { return nil }
        return Int((printed * 100).rounded()) - Int((calculated * 100).rounded())
    }

    /// Gallons times the price actually paid. Discount wins when it is present and positive.
    public static func paidTotal(gallons: Double?, pricePerGallon: Double?, discountPricePerGallon: Double?) -> Double? {
        guard let gallons, gallons > 0 else { return nil }
        let paidPrice: Double
        if let discountPricePerGallon, discountPricePerGallon > 0 {
            paidPrice = discountPricePerGallon
        } else if let pricePerGallon, pricePerGallon > 0 {
            paidPrice = pricePerGallon
        } else {
            return nil
        }
        return paidPrice * gallons
    }

    /// Dollars saved versus list price. Zero when the discount is not actually lower.
    public static func savings(gallons: Double?, pricePerGallon: Double?, discountPricePerGallon: Double?) -> Double? {
        guard let gallons, gallons > 0,
              let list = pricePerGallon, list > 0,
              let discount = discountPricePerGallon, discount > 0
        else { return nil }
        let gap = list - discount
        if gap <= 0 { return 0 }
        return gap * gallons
    }

    /// What the diesel editor writes. A blank pump price is filled from gallons and the receipt
    /// total. A typed total is kept even when it is not exactly gallons times the pump price.
    public static func commit(
        gallons: Double,
        pricePerGallon: Double,
        discountPricePerGallon: Double,
        totalCost: Double
    ) -> Result<DieselFillDraft, DieselFormError> {
        let price = pricePerGallon > 0
            ? pricePerGallon
            : (gallons > 0 && totalCost > 0 ? totalCost / gallons : 0)
        let discountText = discountPricePerGallon > 0
            ? DieselReceiptExtractor.formatField(discountPricePerGallon)
            : ""
        let priceText = price > 0 ? DieselReceiptExtractor.formatField(price) : ""
        let gallonsText = gallons > 0 ? DieselReceiptExtractor.formatField(gallons) : ""
        if let failure = DieselFormValidation.validate(
            gallonsText: gallonsText,
            priceText: priceText,
            discountText: discountText
        ) {
            return .failure(failure)
        }
        let discount = discountPricePerGallon > 0 ? discountPricePerGallon : nil
        let paid: Double
        if totalCost > 0 {
            paid = totalCost
        } else if let computed = paidTotal(
            gallons: gallons,
            pricePerGallon: price,
            discountPricePerGallon: discount
        ) {
            paid = computed
        } else {
            return .failure(.amount)
        }
        return .success(
            DieselFillDraft(
                gallons: gallons,
                pricePerGallon: price,
                discountPricePerGallon: discount,
                totalCost: paid
            )
        )
    }
}

/// Gallons, the price actually stored, and the receipt total for one fill.
public struct DieselFillDraft: Equatable, Sendable {
    public var gallons: Double
    public var pricePerGallon: Double
    public var discountPricePerGallon: Double?
    public var totalCost: Double

    public init(
        gallons: Double,
        pricePerGallon: Double,
        discountPricePerGallon: Double?,
        totalCost: Double
    ) {
        self.gallons = gallons
        self.pricePerGallon = pricePerGallon
        self.discountPricePerGallon = discountPricePerGallon
        self.totalCost = totalCost
    }
}

/// What the diesel form rejects before it writes a row. Strings live in the UI layer.
public enum DieselFormError: Error, Equatable, Sendable {
    case gallons
    case price
    case discountInvalid
    case discountAbovePrice
    case amount
}

public enum DieselFormValidation {

    public static func validate(
        gallonsText: String,
        priceText: String,
        discountText: String
    ) -> DieselFormError? {
        let gallons = DecimalInput.parse(gallonsText).flatMap { $0 > 0 ? $0 : nil }
        if gallons == nil { return .gallons }
        let price = DecimalInput.parse(priceText).flatMap { $0 > 0 ? $0 : nil }
        if price == nil { return .price }
        let discountRaw = discountText.trimmingCharacters(in: .whitespacesAndNewlines)
        let discount = DecimalInput.parse(discountRaw).flatMap { $0 > 0 ? $0 : nil }
        if !discountRaw.isEmpty && discount == nil { return .discountInvalid }
        if let discount, let price, discount > price { return .discountAbovePrice }
        if DieselPurchaseMath.paidTotal(gallons: gallons, pricePerGallon: price, discountPricePerGallon: discount) == nil {
            return .amount
        }
        return nil
    }
}
