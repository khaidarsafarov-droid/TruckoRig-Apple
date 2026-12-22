import Foundation

/// Keeps tokens and keys out of the text a backup file carries.
enum BackupTextRedaction {
    /// Masks Telegram bot tokens, Google API keys, and JWTs inside recognized scan text.
    static func redact(_ raw: String) -> String {
        var text = TelegramRedactor.redact(raw)
        text = replace(text, #"\d{5,16}:[A-Za-z0-9_-]{20,}"#, "***")
        text = replace(text, #"AIza[0-9A-Za-z_\-]{20,}"#, "***")
        text = replace(text, #"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#, "***")
        return text
    }

    private static func replace(_ text: String, _ pattern: String, _ template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }
}
