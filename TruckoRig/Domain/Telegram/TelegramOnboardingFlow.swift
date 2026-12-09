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
    case trial(price: String)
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

    /// Price line under the Premium note. The free trial is named only when the store offer
    /// really starts with one. A missing store price stays numberless.
    public static func priceNote(displayPrice: String?, includesFreeTrial: Bool) -> TelegramOnboardingPriceNote {
        let trimmed = displayPrice?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else {
            return includesFreeTrial ? .trialNoPrice : .paidNoPrice
        }
        return includesFreeTrial ? .trial(price: trimmed) : .price(trimmed)
    }
}
