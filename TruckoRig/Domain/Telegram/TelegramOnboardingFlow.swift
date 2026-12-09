import Foundation

/// Which part of the first-run bot wizard is on screen (mirrors Android `TelegramOnboardingFlow`).
public enum TelegramOnboardingStep: Equatable, Sendable {
    /// Telegram import is Premium; say so before asking for a BotFather key.
    case premium
    /// Premium is on: create the bot and paste its key.
    case token
    /// Key saved: the chat still has to be linked with Start before loads arrive.
    case pair
}

public enum TelegramOnboardingPriceNote: Equatable, Sendable {
    /// Store introductory trial: `days` free, then `price` per month, only after the driver subscribes.
    case trial(days: Int, price: String)
    case price(String)
}

public enum TelegramOnboardingFlow {

    public static func step(premiumUnlocked: Bool, tokenSaved: Bool) -> TelegramOnboardingStep {
        if tokenSaved { return .pair }
        return premiumUnlocked ? .token : .premium
    }

    /// List prices shown until StoreKit returns the live offer. Always include the period.
    public static let monthlyFallback = "$4.99"
    public static let yearlyFallback = "$49.99"

    /// Price line under the Premium note. The free days are the store introductory offer and are
    /// named only when that offer is eligible. A missing store price falls back to the monthly list price.
    public static func priceNote(
        displayPrice: String?,
        includesFreeTrial: Bool,
        trialDays: Int
    ) -> TelegramOnboardingPriceNote {
        let trimmed = displayPrice?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let price = trimmed.isEmpty ? monthlyFallback : trimmed
        guard includesFreeTrial else { return .price(price) }
        return .trial(days: max(trialDays, 1), price: price)
    }
}
