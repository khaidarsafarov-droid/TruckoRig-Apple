import SwiftUI
import UIKit
import XCTest
@testable import TruckoRig

/// Light Midnight & Gold shots of the main screens, for a later look without a phone.
///
/// The macOS workflow copies `Documents/qa-screens` and uploads the `qa-screens` artifact.
@MainActor
final class ScreenCatalogScreenshotTests: XCTestCase {
    private let shotDirectoryName = "qa-screens"
    private let size = CGSize(width: 393, height: 852)

    func testCaptureJournalGoalProfileAndSettings() async throws {
        let appState = try await makeState()
        try await shoot("01-journal", JournalView(), appState)
        try await shoot("02-goal", WeeklyGoalView(), appState)
        try await shoot("03-profile", ProfileView(), appState)
        try await shoot("04-settings", SettingsView(), appState)
    }

    func testCaptureMoneyAndMaintenanceScreens() async throws {
        let appState = try await makeState()
        try await shoot("05-analytics", AnalyticsView(showsBackButton: false), appState)
        try await shoot("06-paychecks", PaycheckListView(), appState)
        try await shoot("07-diesel", DieselListView(), appState)
        try await shoot("08-expenses", MiscExpenseListView(), appState)
        try await shoot("09-tax", TaxTrackerView(), appState)
        try await shoot("10-maintenance", MaintenanceListView(), appState)
    }

    func testCaptureMapGalleryAndForms() async throws {
        let appState = try await makeState()
        try await shoot("11-gallery", GalleryView(), appState)
        try await shoot("12-map", MapScreen(), appState)
        try await shoot("13-privacy", PrivacyView(), appState)
        try await shoot("14-about", AboutView(), appState)
        try await shoot("15-feedback", ImprovementFeedbackView(), appState)
        try await shoot("16-onboarding", OnboardingView(), appState)
        try await shoot("17-add-load", AddLoadView(), appState)
        try await shoot(
            "18-paywall",
            PaywallView(
                priceText: "$4.99",
                includesFreeMonth: true,
                isLoading: false,
                annualPriceText: "$49.99",
                annualIncludesFreeMonth: true,
                annualSavingsPercent: 17,
                onSubscribe: {},
                onRestore: {},
                onClose: {}
            ),
            appState
        )
    }

    func testCaptureEditors() async throws {
        let appState = try await makeState()
        let database = try AppDatabase.ephemeral()
        let scope = AccountScope.user("qashots-load")
        try LoadRepository(database: database).create(
            LoadDraft(tripId: "QA-SHOT", date: Date(), totalRate: 900, totalMiles: 300)
        )
        let defaults = try isolatedDefaults("com.truckorig.qashots.load")
        let settings = AppSettings(scope: scope, defaults: defaults, widgetDefaults: defaults)
        settings.language = .english
        settings.themeMode = .light
        settings.onboardingComplete = true
        let loaded = AppState(
            persistence: PersistenceController(database: database, scope: scope),
            settings: settings,
            premium: appState.premium,
            loadsCatalog: true
        )
        if let load = loaded.catalog.loads.first {
            try await shoot("19-load", LoadDetailView(load: load), loaded)
        }
        try await shoot("20-paycheck-editor", PaycheckEditorView(paycheck: nil), appState)
        try await shoot("21-diesel-editor", DieselEditorView(fill: nil), appState)
        try await shoot("22-expense-editor", MiscExpenseEditor(expense: nil), appState)
        try await shoot("23-maintenance-editor", MaintenanceTaskEditor(
                draft: MaintenanceTaskDraft(startDate: "2026-10-20", dueDate: "2026-11-20"),
                editing: nil
            ) { _ in }, appState)
        try await shoot("24-widget-settings", WidgetSettingsView(), appState)
        try await shoot("25-goal-editor", GoalEditorShot(), appState)
    }

    private func makeState() async throws -> AppState {
        let database = try AppDatabase.ephemeral()
        let scope = AccountScope.user("qashots")
        let defaults = try isolatedDefaults("com.truckorig.qashots")
        let settings = AppSettings(scope: scope, defaults: defaults, widgetDefaults: defaults)
        settings.language = .english
        settings.themeMode = .light
        settings.onboardingComplete = true
        settings.weeklyGoal = 10_000
        let persistence = PersistenceController(database: database, scope: scope)
        let premiumDefaults = try isolatedDefaults("com.truckorig.qashots.premium")
        let premium = PremiumController(inactiveStore: PremiumLocalStore(defaults: premiumDefaults))
        let appState = AppState(
            persistence: persistence,
            settings: settings,
            premium: premium,
            loadsCatalog: true
        )
        let catalog = PremiumCatalog(displayPrice: "$4.99", includesFreeMonth: true)
        await premium.apply(entitlement: nil, catalog: catalog, now: Date())
        return appState
    }

    private func shoot<V: View>(_ name: String, _ view: V, _ appState: AppState) async throws {
        let root = NavigationStack { view }
            .environment(appState)
            .environment(\.locale, Locale(identifier: "en"))
            .modifier(AppCabinTheme(mode: .light, oledDark: false, reduceMotion: true))
        let host = UIHostingController(rootView: root.frame(width: size.width, height: size.height))
        host.safeAreaRegions = []
        host.overrideUserInterfaceStyle = .light
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        UIView.setAnimationsEnabled(false)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 400_000_000)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true

        let data = try XCTUnwrap(image.pngData())
        XCTAssertGreaterThan(data.count, 1_000, "\(name) rendered an empty image")
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(shotDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent("\(name).png"), options: .atomic)
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func isolatedDefaults(_ name: String) throws -> UserDefaults {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}

private struct GoalEditorShot: View {
    @State private var draft = "8000"
    @State private var errorKey: String?
    @State private var costs = ""

    var body: some View {
        GoalEditorView(
            draft: $draft,
            errorKey: $errorKey,
            suggestions: [5_000, 8_000, 10_000],
            fixedCostsDraft: $costs,
            fixedCostsLocked: true,
            onUnlockFixedCosts: {},
            onSave: { _, _ in }
        )
    }
}
