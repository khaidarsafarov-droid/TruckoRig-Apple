import Foundation

/// What the Settings Premium card shows on its price line. Never an endless "Loading…":
/// a slow or failed App Store answer turns into an error with a Retry button.
public enum PremiumPriceLine: Equatable, Sendable {
    /// The first App Store answer has not arrived yet and the wait is still short.
    case loading
    /// StoreKit returned a localized price.
    case ready(String)
    /// The App Store answered without a price, or did not answer in time. Offer Retry.
    case unavailable

    /// How long the card waits for the first answer before it offers Retry.
    public static let loadingTimeout: TimeInterval = 10

    public static func state(price: String?, didRefresh: Bool, timedOut: Bool, retrying: Bool = false) -> Self {
        if let price, !price.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .ready(price)
        }
        if retrying { return .loading }
        if didRefresh || timedOut { return .unavailable }
        return .loading
    }

    public var showsRetry: Bool { self == .unavailable }
}
