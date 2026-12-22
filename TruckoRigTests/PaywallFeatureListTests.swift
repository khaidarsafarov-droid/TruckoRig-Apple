import UIKit
import SwiftUI
import XCTest
@testable import TruckoRig

/// Records the paywall row identifiers reported during layout.
final class PaywallRowProbe {
    var ids: [String] = []
}

/// Full and short paywall copy, in en, ru, es, and fr.
@MainActor
final class PaywallFeatureListTests: XCTestCase {
    func testHeadlinesBulletsAndTimelineCopy() {
        XCTAssertEqual(PaywallHeadline.keyName(for: .general), "premium.full.headline")
        XCTAssertEqual(PaywallHeadline.keyName(for: .goal), "premium.short.headline")
        XCTAssertEqual(PaywallHeadline.keyName(for: .export), "premium.short.headline")
        XCTAssertEqual(
            PaywallBullet.ordered(for: .goal).map(\.rawValue),
            ["week", "rate", "proof", "telegram", "tax", "export"]
        )
        XCTAssertEqual(PaywallHeadline.keyName(for: .telegram), "premium.short.headline.telegram")
        XCTAssertEqual(PaywallBullet.ordered(for: .export).first, .export)

        for (locale, headline) in Self.fullHeadline {
            XCTAssertEqual(Self.text("premium.full.headline", locale: locale), headline, locale)
        }
        for (locale, headline) in Self.shortHeadline {
            XCTAssertEqual(Self.text("premium.short.headline", locale: locale), headline, locale)
        }
        for locale in ["en", "ru", "es", "fr"] {
            XCTAssertEqual(Self.text("premium.title", locale: locale), "TruckoRig Premium", locale)
        }
        XCTAssertEqual(
            Self.text("premium.full.subhead.14", locale: "en"),
            "Test it on 2 full settlement weeks."
        )
        XCTAssertEqual(
            Self.text("premium.full.subhead.7", locale: "en"),
            "Test it on 1 full settlement week."
        )
        let remind = Self.text("premium.timeline.remind.body", locale: "en")
        XCTAssertTrue(remind.localizedCaseInsensitiveContains("remind"))
        let end = Self.text("premium.timeline.end.body", locale: "en")
        XCTAssertEqual(end, "Your plan starts, or cancel at no charge")
        XCTAssertFalse(end.contains("$"))
        XCTAssertEqual(
            Self.text("premium.timeline.end.body", locale: "ru"),
            "Начнётся подписка, или отмените без списания"
        )
        XCTAssertEqual(
            Self.text("premium.timeline.end.body", locale: "fr"),
            "Votre abonnement commence, ou annulez sans frais"
        )
        XCTAssertFalse(end.localizedCaseInsensitiveContains("pdf"))

        for bullet in PaywallBullet.allCases {
            for locale in ["en", "ru", "es", "fr"] {
                let line = Self.text(bullet.titleKeyName, locale: locale)
                XCTAssertFalse(line.hasPrefix("MISSING"), "\(bullet.rawValue) \(locale)")
                XCTAssertFalse(line.localizedCaseInsensitiveContains("drop a pdf"), line)
            }
        }
        let proof = Self.text("premium.bullet.proof", locale: "en")
        XCTAssertTrue(proof.localizedCaseInsensitiveContains("Scan rate cons and BOLs"))
        XCTAssertTrue(proof.localizedCaseInsensitiveContains("one place"))
        XCTAssertFalse(proof.localizedCaseInsensitiveContains("does not"))
        XCTAssertFalse(Self.text("premium.bullet.proof", locale: "ru").localizedCaseInsensitiveContains("не заполняет"))
        XCTAssertFalse(Self.text("premium.privacy.line", locale: "en").localizedCaseInsensitiveContains("cloud"))
    }

    func testFeatureRowsRenderOnSEAtAccessibilitySize() async {
        let width: CGFloat = 320
        let height: CGFloat = 568
        let rows = PaywallRowProbe()
        let layout = PaywallLayoutProbe()
        let host = UIHostingController(
            rootView: PaywallView(
                priceText: "$4.99",
                includesFreeMonth: true,
                isLoading: false,
                annualPriceText: "$49.99",
                annualIncludesFreeMonth: true,
                annualSavingsPercent: 16,
                annualPerMonthText: "$4.17",
                safeAreaBottom: 48,
                keyboardHeight: 0,
                layoutProbe: layout,
                onSubscribe: {},
                onRestore: {},
                onClose: {}
            )
            .onPreferenceChange(PaywallRowIDKey.self) { rows.ids = $0 }
            .environment(\.dynamicTypeSize, .accessibility5)
            .environment(\.locale, Locale(identifier: "en"))
        )
        host.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge

        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: .zero)
        window.frame = CGRect(x: 0, y: 0, width: width, height: height)
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        UIView.setAnimationsEnabled(false)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 700_000_000)
        window.frame = CGRect(x: 0, y: 0, width: width, height: height)
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        let expected = [
            "paywall.timeline.today",
            "paywall.timeline.remind",
            "paywall.timeline.end",
            "paywall.privacy",
            // GB-138 6.6: the full paywall lists what Premium gives too.
            "paywall.bullet.rate",
            "paywall.bullet.week",
            "paywall.bullet.proof",
            "paywall.bullet.telegram",
            "paywall.bullet.tax",
            "paywall.bullet.export",
        ]
        XCTAssertEqual(rows.ids, expected, "laid-out paywall rows \(rows.ids)")
        XCTAssertGreaterThan(
            layout.contentHeight,
            height - 48,
            "The full paywall should scroll on a 320×568 SE at accessibility Dynamic Type"
        )
        window.isHidden = true
    }

    func testShortPaywallListsBulletsWithoutTheTimeline() async {
        let rows = PaywallRowProbe()
        let host = UIHostingController(
            rootView: PaywallView(
                priceText: "$4.99",
                includesFreeMonth: false,
                isLoading: false,
                entry: .goal,
                annualPriceText: "$49.99",
                annualIncludesFreeMonth: false,
                annualPerMonthText: "$4.17",
                safeAreaBottom: 20,
                onSubscribe: {},
                onRestore: {},
                onClose: {}
            )
            .onPreferenceChange(PaywallRowIDKey.self) { rows.ids = $0 }
            .environment(\.locale, Locale(identifier: "en"))
        )
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        try? await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(
            rows.ids,
            [
                "paywall.bullet.week", "paywall.bullet.rate", "paywall.bullet.proof",
                "paywall.bullet.telegram", "paywall.bullet.tax", "paywall.bullet.export",
            ]
        )
        XCTAssertFalse(rows.ids.contains("paywall.timeline.today"))
        window.isHidden = true
    }

    func testSubscriptionLegalCopyAndLinks() {
        XCTAssertEqual(
            LegalDocuments.privacyPolicy.absoluteString,
            "https://khaidarsafarov-droid.github.io/truckorig-legal/privacy/"
        )
        XCTAssertEqual(
            LegalDocuments.termsOfUse.absoluteString,
            "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/"
        )
        let privacy = [
            ("en", "Privacy Policy"),
            ("ru", "Политика конфиденциальности"),
            ("es", "Política de privacidad"),
            ("fr", "Politique de confidentialité"),
        ]
        let terms = [
            ("en", "Terms of Use (Apple standard EULA)"),
            ("ru", "Условия использования (стандартное EULA Apple)"),
            ("es", "Condiciones de uso (EULA estándar de Apple)"),
            ("fr", "Conditions d'utilisation (CLUF standard d'Apple)"),
        ]
        for (locale, title) in privacy {
            XCTAssertEqual(Self.text("premium.legal.privacy", locale: locale), title, locale)
        }
        for (locale, title) in terms {
            XCTAssertEqual(Self.text("premium.legal.terms", locale: locale), title, locale)
        }
        let trial = Self.text("premium.disclosure.trial %@ %@", locale: "en")
        XCTAssertEqual(trial.components(separatedBy: "%@").count - 1, 2)
        XCTAssertTrue(trial.localizedCaseInsensitiveContains("No payment due now"))
        XCTAssertTrue(trial.localizedCaseInsensitiveContains("App Store"))
        XCTAssertFalse(trial.contains("$"))
        let paid = Self.text("premium.disclosure.paid %@ %@", locale: "en")
        XCTAssertEqual(paid.components(separatedBy: "%@").count - 1, 2)
        XCTAssertTrue(paid.localizedCaseInsensitiveContains("App Store"))
        let cta = Self.text("premium.cta.trial %lld", locale: "en")
        XCTAssertTrue(cta.contains("%lld"))
        XCTAssertEqual(Self.text("premium.cta.continue", locale: "en"), "Continue")
        for locale in ["ru", "es", "fr"] {
            XCTAssertNotEqual(Self.text("premium.disclosure.trial %@ %@", locale: locale), trial, locale)
            XCTAssertEqual(
                Self.text("premium.disclosure.trial %@ %@", locale: locale).components(separatedBy: "%@").count - 1,
                2,
                locale
            )
        }
    }

    /// String Catalog lookup by `locale:` stays on English in the test host. Read the compiled
    /// language bundle instead, which is what the app ships for ru, es, and fr.
    private static func text(_ key: String, locale: String) -> String {
        let app = Bundle(for: PaywallLayoutProbe.self)
        guard let path = app.path(forResource: locale, ofType: "lproj"),
              let bundle = Bundle(path: path) else {
            if locale == "en" {
                return String(localized: String.LocalizationValue(key), bundle: app)
            }
            return "MISSING \(locale).lproj in \(app.localizations)"
        }
        return bundle.localizedString(forKey: key, value: "MISSING", table: nil)
    }

    private static let fullHeadline: [(String, String)] = [
        ("en", "Try TruckoRig Premium free"),
        ("ru", "Попробуйте TruckoRig Premium бесплатно"),
        ("es", "Prueba TruckoRig Premium gratis"),
        ("fr", "Essayez TruckoRig Premium gratuitement"),
    ]

    private static let shortHeadline: [(String, String)] = [
        ("en", "Know every dollar you keep."),
        ("ru", "Знайте каждый доллар, который остаётся вам."),
        ("es", "Conoce cada dólar que te queda."),
        ("fr", "Sachez exactement ce qui vous reste."),
    ]
}
