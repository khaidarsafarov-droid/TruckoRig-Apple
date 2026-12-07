import SwiftUI

/// Privacy Policy and Terms of Use shown on every subscription purchase surface.
enum LegalDocuments {
    static let privacyPolicy = document(
        "https://khaidarsafarov-droid.github.io/truckorig-legal/privacy/"
    )
    /// Apple's standard Licensed Application End User License Agreement.
    static let termsOfUse = document(
        "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"
    )

    private static func document(_ string: String) -> URL {
        guard let url = URL(string: string) else {
            preconditionFailure("Legal document URL is not valid")
        }
        return url
    }
}

/// Functional links. The same destinations are used on the paywall, in Settings, and in About.
struct LegalDocumentLinks: View {
    var tint: Color = .forestPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            documentLink(LegalDocuments.privacyPolicy, "premium.legal.privacy", id: "legal.privacy")
            documentLink(LegalDocuments.termsOfUse, "premium.legal.terms", id: "legal.terms")
        }
    }

    private func documentLink(_ url: URL, _ title: LocalizedStringKey, id: String) -> some View {
        Link(destination: url) {
            Text(title)
                .font(.appBodyMedium)
                .underline()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(tint)
        .accessibilityIdentifier(id)
    }
}

/// Price, period, free trial, and how to cancel. Guideline 3.1.2.
struct SubscriptionLegalNotice: View {
    /// StoreKit price. `nil` (not loaded) keeps the terms without a number.
    var priceText: String?
    /// The plan has a free introductory offer (StoreKit). Name kept from the free-month era.
    var includesFreeMonth: Bool
    var plan: PremiumPlan = .monthly
    var textColor: Color = .forestTextSecondary
    var linkColor: Color = .forestPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(disclosure)
                .font(.appCaption)
                .foregroundStyle(textColor)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("paywall.legal")
            LegalDocumentLinks(tint: linkColor)
        }
    }

    private var periodWord: String {
        let key: String.LocalizationValue
        switch plan {
        case .annual:
            key = "premium.period.year"
        case .monthly:
            key = "premium.period.month"
        }
        return String(localized: key)
    }

    private var disclosure: LocalizedStringKey {
        let period = periodWord
        guard let priceText else {
            return includesFreeMonth ? "premium.disclosure.trial.noPrice" : "premium.disclosure.paid.noPrice"
        }
        if includesFreeMonth {
            return "premium.disclosure.trial \(priceText) \(period)"
        }
        return "premium.disclosure.paid \(priceText) \(period)"
    }
}
