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
}

public enum TelegramOnboardingFlow {

    public static func step(premiumUnlocked: Bool, tokenSaved: Bool) -> TelegramOnboardingStep {
        if tokenSaved { return .pair }
        return premiumUnlocked ? .token : .premium
    }

    /// Price line under the Premium note. The free trial is named only when the store offer
    /// really starts with one. Nil while the store has not returned a price.
    public static func priceNote(displayPrice: String?, includesFreeTrial: Bool) -> TelegramOnboardingPriceNote? {
        guard let price = displayPrice?.trimmingCharacters(in: .whitespaces), !price.isEmpty else { return nil }
        return includesFreeTrial ? .trial(price: price) : .price(price)
    }
}
