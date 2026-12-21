import Foundation

/// Full paywall (first show and Settings) or the short one opened from a locked tool.
public enum PaywallPresentation: Equatable, Sendable {
    case full
    case short

    public static func forEntry(_ entry: PaywallEntry) -> PaywallPresentation {
        switch entry {
        case .general:
            return .full
        case .telegram, .map, .analytics, .tax, .scanner, .camera, .export, .goal, .smartFileImport:
            return .short
        }
    }
}

/// Subhead under the full-paywall headline. 14 days is two settlement weeks; 7 days is one.
public enum PaywallSubhead: Equatable, Sendable {
    case twoSettlementWeeks
    case oneSettlementWeek
    case days(Int)
}

/// Day numbers on the trial timeline. The reminder is two days before the offer ends.
public struct PaywallTimelineDays: Equatable, Sendable {
    public var reminderDay: Int
    public var endDay: Int

    public init(reminderDay: Int, endDay: Int) {
        self.reminderDay = reminderDay
        self.endDay = endDay
    }
}

/// Bullets on both paywalls. The tool the driver tapped moves first (GB-138 6.7: Telegram and taxes too,
/// same six lines as Android).
public enum PaywallBullet: String, CaseIterable, Sendable {
    case rate
    case week
    case proof
    case telegram
    case tax
    case export

    public static func lead(for entry: PaywallEntry) -> PaywallBullet {
        switch entry {
        case .export: return .export
        case .goal: return .week
        case .telegram: return .telegram
        case .tax: return .tax
        case .scanner, .camera: return .proof
        case .general, .map, .analytics, .smartFileImport: return .rate
        }
    }

    public static func ordered(for entry: PaywallEntry) -> [PaywallBullet] {
        let first = lead(for: entry)
        return [first] + allCases.filter { $0 != first }
    }
}

/// Copy decisions that depend on the introductory offer StoreKit reported.
public enum PaywallPitch {
    public static func subhead(trialDays: Int) -> PaywallSubhead {
        switch trialDays {
        case 14:
            return .twoSettlementWeeks
        case 7:
            return .oneSettlementWeek
        default:
            return .days(max(trialDays, 1))
        }
    }

    /// 14 → reminder 12, end 14. 7 → reminder 5, end 7.
    public static func timeline(trialDays: Int) -> PaywallTimelineDays {
        let end = max(trialDays, 1)
        return PaywallTimelineDays(reminderDay: max(end - 2, 1), endDay: end)
    }
}

/// Price math for the plan cards. Screens format the result with StoreKit's `priceFormatStyle`.
public enum PaywallPriceMath {
    /// Annual price divided by 12. Currency rounding happens in the formatter, not here.
    public static func monthlyEquivalent(ofAnnual annual: Decimal) -> Decimal {
        annual / 12
    }

    /// Same currency style StoreKit exposes as `Product.priceFormatStyle`.
    public static func format(_ amount: Decimal, currencyCode: String, locale: Locale) -> String {
        amount.formatted(Decimal.FormatStyle.Currency(code: currencyCode).locale(locale))
    }
}
