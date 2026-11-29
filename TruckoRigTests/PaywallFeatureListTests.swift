import UIKit
import SwiftUI
import XCTest
@testable import TruckoRig

/// Records the paywall row identifiers reported during layout.
final class PaywallRowProbe {
    var ids: [String] = []
}

/// The paywall lists each paid tool, then the free-forever chips.
/// Copy is checked in en, ru, es, and fr. The hosted screen is the same scrollable paywall.
@MainActor
final class PaywallFeatureListTests: XCTestCase {
    func testFeatureOrderSymbolsAndCopy() {
        XCTAssertEqual(
            PaywallFeature.allCases.map(\.rawValue),
            ["automation", "insights", "tax", "exports"]
        )
        XCTAssertEqual(
            PaywallFeature.allCases.map(\.symbol),
            ["paperplane.fill", "chart.line.uptrend.xyaxis", "receipt", "square.and.arrow.down"]
        )
        XCTAssertEqual(
            PaywallFreeTool.allCases.map(\.rawValue),
            ["loads", "diesel", "pay", "photos", "goal", "weekSummary", "backup"]
        )
        // The entry point's outcome comes first; general keeps the usual order.
        XCTAssertEqual(PaywallFeature.ordered(for: .general), PaywallFeature.allCases)
        XCTAssertEqual(PaywallFeature.ordered(for: .map).first, .insights)
        XCTAssertEqual(PaywallFeature.ordered(for: .tax).first, .tax)
        XCTAssertEqual(PaywallFeature.ordered(for: .export).first, .exports)
        XCTAssertEqual(PaywallFeature.ordered(for: .telegram).first, .automation)
        XCTAssertEqual(PaywallFeature.ordered(for: .goal).count, 4)
        let general = PaywallHeadline.keyName(for: .general)
        XCTAssertEqual(Self.text(general, locale: "ru"), "Окупается за один звонок брокеру")
        XCTAssertEqual(Self.text(general, locale: "en"), "Pays for itself on one broker call")
        for entry in PaywallEntry.allCases {
            let headline = Self.text(PaywallHeadline.keyName(for: entry), locale: "ru")
            XCTAssertFalse(headline.hasPrefix("MISSING"), entry.rawValue)
        }

        for (feature, copy) in zip(PaywallFeature.allCases, Self.features) {
            for (locale, title, benefit) in copy {
                XCTAssertEqual(Self.text(feature.titleKeyName, locale: locale), title, locale)
                XCTAssertEqual(Self.text(feature.benefitKeyName, locale: locale), benefit, locale)
                let combined = title + " " + benefit
                XCTAssertFalse(combined.localizedCaseInsensitiveContains("Google Drive"), combined)
                XCTAssertFalse(combined.localizedCaseInsensitiveContains("Drive folder"), combined)
            }
        }
        for (tool, copy) in zip(PaywallFreeTool.allCases, Self.freeTools) {
            for (locale, title) in copy {
                XCTAssertEqual(Self.text(tool.titleKeyName, locale: locale), title, locale)
            }
        }
        for (locale, title) in Self.includedTitle {
            XCTAssertEqual(Self.text("premium.included.title", locale: locale), title, locale)
        }
        for (locale, title) in Self.freeTitle {
            XCTAssertEqual(Self.text("premium.free.title", locale: locale), title, locale)
        }
        for (locale, body) in Self.body {
            let resolved = Self.text("premium.body", locale: locale)
            XCTAssertEqual(resolved, body, locale)
            XCTAssertFalse(resolved.contains("Telegram"), resolved)
            XCTAssertFalse(resolved.localizedCaseInsensitiveContains("scanner"), resolved)
            XCTAssertFalse(resolved.localizedCaseInsensitiveContains("Google"), resolved)
        }
    }

    func testFeatureRowsRenderOnSEAtAccessibilitySize() async {
        let width: CGFloat = 320
        let height: CGFloat = 568
        let rows = PaywallRowProbe()
        let layout = PaywallLayoutProbe()
        let host = UIHostingController(
            rootView: PaywallView(
                priceText: "$2.99",
                includesFreeMonth: true,
                isLoading: false,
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

        let expected = ["paywall.included"]
            + PaywallFeature.allCases.map(\.accessibilityID)
            + ["paywall.free.title"]
            + PaywallFreeTool.allCases.map(\.accessibilityID)
        XCTAssertEqual(rows.ids, expected, "laid-out paywall rows \(rows.ids)")
        XCTAssertGreaterThan(
            layout.contentHeight,
            height - 48,
            "Feature list should make the paywall scroll on a 320×568 SE at accessibility Dynamic Type"
        )
        XCTAssertFalse(rows.ids.contains { $0.localizedCaseInsensitiveContains("drive") })
        window.isHidden = true
    }

    func testSubscriptionLegalCopyAndLinks() {
        XCTAssertEqual(
            LegalDocuments.privacyPolicy.absoluteString,
            "https://khaidarsafarov-droid.github.io/truckorig-legal/privacy/"
        )
        XCTAssertEqual(
            LegalDocuments.termsOfUse.absoluteString,
            "https://khaidarsafarov-droid.github.io/truckorig-legal/terms/"
        )
        let privacy = [
            ("en", "Privacy Policy"),
            ("ru", "Политика конфиденциальности"),
            ("es", "Política de privacidad"),
            ("fr", "Politique de confidentialité"),
        ]
        let terms = [
            ("en", "Terms of Use (EULA)"),
            ("ru", "Условия использования (EULA)"),
            ("es", "Condiciones de uso (EULA)"),
            ("fr", "Conditions d'utilisation (CLUF)"),
        ]
        for (locale, title) in privacy {
            XCTAssertEqual(Self.text("premium.legal.privacy", locale: locale), title, locale)
        }
        for (locale, title) in terms {
            XCTAssertEqual(Self.text("premium.legal.terms", locale: locale), title, locale)
        }
        let trial = Self.text("premium.legal.trial %@ %@", locale: "en")
        // Trial length and price both come from StoreKit: two placeholders.
        XCTAssertEqual(trial.components(separatedBy: "%@").count - 1, 2)
        XCTAssertTrue(trial.localizedCaseInsensitiveContains("month"))
        XCTAssertTrue(trial.localizedCaseInsensitiveContains("free"))
        XCTAssertTrue(trial.localizedCaseInsensitiveContains("Settings"))
        let paid = Self.text("premium.legal.paid %@", locale: "en")
        XCTAssertTrue(paid.contains("%@"))
        XCTAssertTrue(paid.localizedCaseInsensitiveContains("month"))
        XCTAssertTrue(paid.localizedCaseInsensitiveContains("Settings"))
        for locale in ["ru", "es", "fr"] {
            XCTAssertNotEqual(Self.text("premium.legal.trial %@ %@", locale: locale), trial, locale)
            XCTAssertEqual(
                Self.text("premium.legal.trial %@ %@", locale: locale).components(separatedBy: "%@").count - 1,
                2,
                locale
            )
            XCTAssertTrue(Self.text("premium.legal.paid %@", locale: locale).contains("%@"), locale)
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

    private static let includedTitle: [(String, String)] = [
        ("en", "What's included in Premium"),
        ("ru", "Что входит в Premium"),
        ("es", "Qué incluye Premium"),
        ("fr", "Ce qui est inclus dans Premium"),
    ]

    private static let freeTitle: [(String, String)] = [
        ("en", "Free forever"),
        ("ru", "Бесплатно навсегда"),
        ("es", "Gratis para siempre"),
        ("fr", "Gratuit pour toujours"),
    ]

    private static let body: [(String, String)] = [
        ("en", "The App Store charges the price shown on the button for your country."),
        ("ru", "App Store списывает цену с кнопки — она зависит от вашей страны."),
        ("es", "El App Store cobra el precio del botón para tu país."),
        ("fr", "L'App Store facture le prix indiqué sur le bouton pour votre pays."),
    ]

    /// locale, title, benefit. Order matches `PaywallFeature.allCases`.
    private static let features: [[(String, String, String)]] = [
        [
            ("en",
             "Telegram import and Pro scanner",
             "Forward rate cons and receipts to your bot, or scan crisp multi-page PDF BOLs one-handed in the cab."),
            ("ru",
             "Автозанос из Telegram и Pro-сканер",
             "Пересылайте рейт-коны и чеки боту или делайте чёткие PDF-сканы BOL одной рукой в кабине."),
            ("es",
             "Importación de Telegram y escáner Pro",
             "Reenvía rate cons y recibos a tu bot o escanea BOL en PDF de varias páginas con una mano en la cabina."),
            ("fr",
             "Import Telegram et numériseur Pro",
             "Transférez les rate cons et les reçus à votre bot, ou numérisez des BOL PDF multipages "
                + "d'une main dans la cabine."),
        ],
        [
            ("en",
             "State rate map and analytics",
             "Your real rate per mile by state and by week, so you negotiate with brokers on facts."),
            ("ru",
             "Карта ставок и аналитика",
             "Ваш реальный RPM по штатам и неделям, чтобы торговаться с брокером по фактам."),
            ("es",
             "Mapa de tarifas por estado y análisis",
             "Tu tarifa real por milla por estado y por semana, para negociar con brókers con datos."),
            ("fr",
             "Carte des tarifs par État et analyses",
             "Votre vrai tarif au mille par État et par semaine, pour négocier avec les courtiers sur des faits."),
        ],
        [
            ("en",
             "Quarterly taxes and per diem",
             "Income, diesel and deductions gathered for the quarter — no IRS surprises."),
            ("ru",
             "Квартальные налоги и Per Diem",
             "Доход, дизель и вычеты собраны к концу квартала — без сюрпризов от IRS."),
            ("es",
             "Impuestos trimestrales y per diem",
             "Ingresos, diésel y deducciones reunidos para el trimestre, sin sorpresas del IRS."),
            ("fr",
             "Impôts trimestriels et per diem",
             "Revenus, diesel et déductions réunis pour le trimestre — sans surprise de l'IRS."),
        ],
        [
            ("en",
             "Accountant exports and goal pacing",
             "CSV and PDF reports in two taps, plus how much you still need each day, after diesel."),
            ("ru",
             "Отчёты бухгалтеру и темп цели",
             "CSV и PDF-отчёт за пару касаний и сколько нужно закрыть в день — уже после дизеля."),
            ("es",
             "Exportaciones para el contador y ritmo de la meta",
             "Informes CSV y PDF en dos toques, y cuánto te falta cada día, después del diésel."),
            ("fr",
             "Exports pour le comptable et rythme de l'objectif",
             "Rapports CSV et PDF en deux touches, et ce qu'il reste à faire chaque jour, après le diesel."),
        ],
    ]

    private static let freeTools: [[(String, String)]] = [
        [("en", "Loads"), ("ru", "Грузы"), ("es", "Cargas"), ("fr", "Chargements")],
        [("en", "Diesel"), ("ru", "Дизель"), ("es", "Diésel"), ("fr", "Diesel")],
        [("en", "Paychecks"), ("ru", "Зарплаты"), ("es", "Pagos"), ("fr", "Chèques de paie")],
        [("en", "Load photos"), ("ru", "Фото груза"), ("es", "Fotos de carga"), ("fr", "Photos de chargement")],
        [("en", "Weekly goal"), ("ru", "Цель недели"), ("es", "Meta semanal"), ("fr", "Objectif de la semaine")],
        [
            ("en", "Text week summary"), ("ru", "Текстовая сводка недели"),
            ("es", "Resumen semanal en texto"), ("fr", "Résumé texte de la semaine"),
        ],
        [
            ("en", "Backup file"), ("ru", "Резервная копия"),
            ("es", "Copia de seguridad"), ("fr", "Fichier de sauvegarde"),
        ],
    ]
}
