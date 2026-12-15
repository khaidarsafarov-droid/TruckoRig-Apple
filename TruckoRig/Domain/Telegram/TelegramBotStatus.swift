import Foundation

/// Status line in Settings → Telegram bot, the same states as Android `TelegramBotStatus`.
public enum TelegramBotStatus: Equatable, Sendable {
    case premiumRequired
    case notConnected
    case keyRejected
    case offline
    case chatNotLinked
    case connected

    public static func resolve(
        premium: Bool, hasToken: Bool, keyRejected: Bool, online: Bool, paired: Bool
    ) -> TelegramBotStatus {
        if !premium { return .premiumRequired }
        if !hasToken { return .notConnected }
        if keyRejected { return .keyRejected }
        if !online { return .offline }
        if !paired { return .chatNotLinked }
        return .connected
    }

    public var titleKey: String {
        switch self {
        case .premiumRequired: return "settings.telegram.statePremium"
        case .notConnected: return "settings.telegram.stateNotConnected"
        case .keyRejected: return "settings.telegram.keyRejected"
        case .offline: return "settings.telegram.stateOffline"
        case .chatNotLinked: return "settings.telegram.stateChat"
        case .connected: return "settings.telegram.stateOnline"
        }
    }

    public var isProblem: Bool { self != .connected }
}
