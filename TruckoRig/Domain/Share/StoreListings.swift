import Foundation

/// Store listing URLs for "Share the app" (mirrors Android `StoreListings`).
///
/// The Google Play URL comes from the Android package. The App Store URL uses the
/// numeric App Store Connect app ID; a blank ID drops the iPhone line from the text.
public enum StoreListings {
    public static let androidPackage = "com.truckorig"

    /// Numeric App Store Connect app ID of TruckoRig.
    public static let appStoreID = "6839527734"

    public static func playStoreHTTPSURL(packageName: String = androidPackage) -> String {
        "https://play.google.com/store/apps/details?id=\(packageName)"
    }

    public static func appStoreHTTPSURL(appleID: String = appStoreID) -> String? {
        let digits = appleID.filter(\.isASCIIDigit)
        guard !digits.isEmpty else { return nil }
        return "https://apps.apple.com/app/id\(digits)"
    }

    public static func shareText(
        intro: String,
        androidLabel: String,
        iosLabel: String,
        playURL: String,
        appStoreURL: String?
    ) -> String {
        var lines: [String] = []
        let introLine = intro.trimmingCharacters(in: .whitespacesAndNewlines)
        if !introLine.isEmpty { lines.append(introLine) }
        if let appStoreURL {
            lines.append("\(iosLabel.trimmingCharacters(in: .whitespaces)) \(appStoreURL)")
        }
        lines.append("\(androidLabel.trimmingCharacters(in: .whitespaces)) \(playURL)")
        return lines.joined(separator: "\n")
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
