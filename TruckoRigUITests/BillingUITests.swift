import StoreKitTest
import XCTest

/// Buys Premium through the local StoreKit configuration and checks the profile turns active.
///
/// `PremiumUITests.storekit` is copied into this bundle and selected on the scheme Test action.
/// Purchase dialogs are off in that file, so the macOS CI simulator can finish the purchase.
/// The same `TruckoRigUITests` target already runs from `.github/workflows/macos.yml`.
final class BillingUITests: XCTestCase {
    /// Kept alive for the test. Ending the session drops the StoreKit test environment.
    private var session: SKTestSession?

    override func setUpWithError() throws {
        continueAfterFailure = false
        session = try openStoreKitSession()
    }

    override func tearDownWithError() throws {
        session = nil
    }

    func testSubscribingTurnsPremiumOn() throws {
        let app = XCUIApplication()
        app.launchArguments = [UITestLaunch.argument, "YES"]
        app.launchEnvironment = [UITestLaunch.environmentKey: "1"]
        addUIInterruptionMonitor(withDescription: "System alert") { alert in
            let deny = alert.buttons["Don’t Allow"]
            if deny.exists {
                deny.tap()
                return true
            }
            let allow = alert.buttons["Allow"]
            if allow.exists {
                allow.tap()
                return true
            }
            return false
        }
        app.launch()

        let profile = tab(app, id: "qa.tab.profile", labels: ["Profile", "Профиль", "Perfil", "Profil"])
        XCTAssertTrue(profile.waitForExistence(timeout: 20), app.debugDescription)
        profile.tap()

        let inactive = any(app, "profile.premium.inactive")
        let active = any(app, "profile.premium.active")
        let row = NSPredicate { _, _ in inactive.exists || active.exists }
        wait(for: [XCTNSPredicateExpectation(predicate: row, object: nil)], timeout: 15)
        if !inactive.exists, !active.exists {
            app.swipeUp()
        }
        if active.exists {
            return
        }
        XCTAssertTrue(inactive.waitForExistence(timeout: 5), app.debugDescription)
        if !inactive.isHittable {
            app.swipeUp()
        }
        inactive.tap()

        let subscribe = any(app, "paywall.subscribe")
        XCTAssertTrue(subscribe.waitForExistence(timeout: 10), app.debugDescription)
        let monthly = any(app, "paywall.plan.monthly")
        if monthly.waitForExistence(timeout: 3) { monthly.tap() }
        let annual = any(app, "paywall.plan.annual")
        if annual.exists { annual.tap() }
        let restore = any(app, "paywall.restore")
        if restore.exists {
            restore.tap()
            let ok = app.buttons["OK"]
            if ok.waitForExistence(timeout: 3) { ok.tap() }
        }
        subscribe.tap()

        let deadline = Date().addingTimeInterval(30)
        var retried = false
        while Date() < deadline {
            if active.exists { break }
            if purchaseFailed(app) {
                let ok = app.buttons["OK"]
                if ok.exists { ok.tap() }
                if retried { break }
                retried = true
                subscribe.tap()
            }
            confirmStoreSheet(app)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTAssertFalse(purchaseFailed(app), app.debugDescription)
        XCTAssertTrue(active.exists, app.debugDescription)
    }

    /// Starts the shared StoreKit test session from this bundle's configuration.
    /// A session the scheme already started is left as it is; that file has dialogs off too.
    private func openStoreKitSession() throws -> SKTestSession? {
        let bundled = Bundle(for: BillingUITests.self)
        let url = try XCTUnwrap(
            bundled.url(forResource: "PremiumUITests", withExtension: "storekit"),
            "PremiumUITests.storekit is missing from the UI test bundle"
        )
        do {
            let session = try SKTestSession(configurationFileNamed: "PremiumUITests")
            session.disableDialogs = true
            session.clearTransactions()
            return session
        } catch {
            let session = try SKTestSession(contentsOf: url)
            session.disableDialogs = true
            session.clearTransactions()
            return session
        }
    }

    private func confirmStoreSheet(_ app: XCUIApplication) {
        let alert = app.alerts.firstMatch
        if alert.exists {
            let text = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
            if text.localizedCaseInsensitiveContains("App Store") { return }
            let ok = alert.buttons["OK"]
            if ok.exists {
                ok.tap()
            }
            return
        }
        let sheet = app.sheets.firstMatch
        guard sheet.exists else { return }
        for name in ["Subscribe", "Confirm", "Buy", "OK"] {
            let button = sheet.buttons[name]
            if button.exists, button.isHittable {
                button.tap()
                return
            }
        }
    }

    private func purchaseFailed(_ app: XCUIApplication) -> Bool {
        let alert = app.alerts.firstMatch
        guard alert.exists else { return false }
        let text = alert.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " ")
        return text.localizedCaseInsensitiveContains("App Store")
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    private func tab(_ app: XCUIApplication, id: String, labels: [String]) -> XCUIElement {
        let bar = app.tabBars.firstMatch
        let identified = bar.buttons[id]
        if identified.exists { return identified }
        let anywhere = app.descendants(matching: .any)[id]
        if anywhere.exists, anywhere.isHittable { return anywhere }
        for label in labels {
            let match = bar.buttons[label]
            if match.exists { return match }
        }
        return identified
    }
}
