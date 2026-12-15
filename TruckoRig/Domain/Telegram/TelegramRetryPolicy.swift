import Foundation

/// Retry rules for outgoing bot calls and poison updates (Gemini review P0).
public enum TelegramRetryPolicy {
    /// Extra send attempts after the first one.
    public static let maxSendRetries = 3
    /// Backoff before send retries 1, 2 and 3 when Telegram gives no `retry_after`.
    public static let sendBackoffSeconds: [Int64] = [1, 3, 9]
    /// Longest `retry_after` the bot waits inside one call.
    public static let maxRetryAfterSeconds: Int64 = 60

    /// `parameters.retry_after` of a 429 response, in seconds.
    public static func retryAfter(status: Int, body: String) -> Int64? {
        guard status == 429 || body.contains("retry_after") else { return nil }
        guard let json = TelegramJSON.object(body),
              let parameters = json["parameters"] as? [String: Any] else {
            return status == 429 ? 1 : nil
        }
        let value = TelegramJSON.int64(parameters["retry_after"])
        guard value > 0 else {
            return status == 429 ? 1 : nil
        }
        return value
    }

    /// Seconds to wait before the next send attempt (`attempt` starts at 0), or nil to give up.
    public static func sendRetryDelay(attempt: Int, status: Int?, retryAfter: Int64?) -> Int64? {
        guard attempt < maxSendRetries else { return nil }
        if let status, status == 401 || status == 403 || status == 400 { return nil }
        if let retryAfter, retryAfter > 0 { return min(retryAfter, maxRetryAfterSeconds) }
        return sendBackoffSeconds[min(attempt, sendBackoffSeconds.count - 1)]
    }

    /// Pause before retrying a failed update: 5 s after the first failure, 15 s after the second.
    public static func poisonRetryDelaySeconds(failures: Int) -> Int64 {
        failures <= 1 ? 5 : 15
    }
}
