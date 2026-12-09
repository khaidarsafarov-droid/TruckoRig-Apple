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
    /// StoreKit has not returned a number. The screen uses the no-price disclosure.
    case trialNoPrice
    case paidNoPrice
}

public enum TelegramOnboardingFlow {

    public static func step(premiumUnlocked: Bool, tokenSaved: Bool) -> TelegramOnboardingStep {
        if tokenSaved { return .pair }
        return premiumUnlocked ? .token : .premium
    }

    /// Price line under the Premium note. The free days are the store introductory offer and are
    /// named only when that offer is eligible. A missing store price stays numberless.
    public static func priceNote(
        displayPrice: String?,
        includesFreeTrial: Bool,
        trialDays: Int
    ) -> TelegramOnboardingPriceNote {
        let trimmed = displayPrice?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else {
            return includesFreeTrial ? .trialNoPrice : .paidNoPrice
        }
        guard includesFreeTrial else { return .price(trimmed) }
        return .trial(days: max(trialDays, 1), price: trimmed)
    }
}
