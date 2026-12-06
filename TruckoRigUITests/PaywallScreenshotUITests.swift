import UIKit
import XCTest

/// Captures the Premium paywall on a 6.7-inch simulator for the App Store review screenshot.
///
/// Skipped unless the paywall-screenshot workflow sets `TRUCKORIG_CAPTURE_PAYWALL`.
/// The launch argument is the only app change: it opens this screen, in English, dark.
final class PaywallScreenshotUITests: XCTestCase {
    private var didSaveShot = false

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        let capture = ProcessInfo.processInfo.environment["TRUCKORIG_CAPTURE_PAYWALL"] == "1"
        if capture && !didSaveShot {
            saveShot()
        }
        try super.tearDownWithError()
    }

    func testPaywallYearlyScreenshot() throws {
        let capture = ProcessInfo.processInfo.environment["TRUCKORIG_CAPTURE_PAYWALL"] == "1"
        try XCTSkipUnless(capture, "Paywall store screenshot runs from the paywall-screenshot workflow")

        let app = XCUIApplication()
        app.launchArguments = [
            UITestLaunch.paywallScreenshotArgument, "YES",
            "-AppleLanguages", "(en)",
            "-AppleLocale", "en_US"
        ]
        app.launchEnvironment = [UITestLaunch.environmentKey: "1"]
        addUIInterruptionMonitor(withDescription: "System dialog") { alert in
            for label in ["Don’t Allow", "Don't Allow", "Cancel", "Close", "Not Now", "OK"] {
                let button = alert.buttons[label]
                if button.exists {
                    button.tap()
                    return true
                }
            }
            return false
        }
        app.launch()

        let annual = app.descendants(matching: .any)["paywall.plan.annual"]
        let monthly = app.descendants(matching: .any)["paywall.plan.monthly"]
        let subscribe = app.descendants(matching: .any)["paywall.subscribe"]
        let showed = shown(annual, monthly: monthly, subscribe: subscribe)
        XCTAssertEqual(
            XCTWaiter().wait(for: [expectation(for: showed, evaluatedWith: nil)], timeout: 40),
            .completed,
            app.debugDescription
        )
        if !annual.isHittable {
            reveal(annual, in: app)
        }
        XCTAssertTrue(annual.isHittable, app.debugDescription)
        XCTAssertTrue(annual.isSelected, annual.label)
        XCTAssertTrue(annual.label.contains("Yearly"), annual.label)
        XCTAssertTrue(annual.label.contains("24.99"), annual.label)
        XCTAssertTrue(monthly.label.contains("Monthly"), monthly.label)
        XCTAssertTrue(monthly.label.contains("2.99"), monthly.label)
        XCTAssertTrue(subscribe.label.contains("24.99"), subscribe.label)
        XCTAssertTrue(subscribe.label.lowercased().contains("year"), subscribe.label)
        XCTAssertFalse(subscribe.label.contains("/month"), subscribe.label)

        let visible = labels(in: app)
        XCTAssertFalse(visible.localizedCaseInsensitiveContains("Google Play"), visible)
        XCTAssertFalse(visible.localizedCaseInsensitiveContains("Android"), visible)
        XCTAssertTrue(visible.contains("TruckoRig Premium"), visible)
        XCTAssertTrue(visible.contains("Yearly"), visible)

        // One beat so the plan scroller finishes before the framebuffer is read.
        _ = XCTWaiter().wait(for: [expectation(for: NSPredicate(value: false), evaluatedWith: nil)], timeout: 1.2)

        let data = saveShot()
        guard let image = UIImage(data: data), let cgImage = image.cgImage else {
            XCTFail("Screenshot PNG did not decode")
            return
        }
        XCTAssertEqual(cgImage.width, 1290, "width \(cgImage.width)")
        XCTAssertEqual(cgImage.height, 2796, "height \(cgImage.height)")
    }

    @discardableResult
    private func saveShot() -> Data {
        let screenshot = XCUIScreen.main.screenshot()
        let data = screenshot.pngRepresentation
        let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("paywall_yearly_1290x2796.png")
        try? data.write(to: url, options: .atomic)
        print("PAYWALL_SHOT \(url.path)")
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "paywall_yearly_1290x2796"
        attachment.lifetime = .keepAlways
        add(attachment)
        didSaveShot = true
        return data
    }

    private func shown(
        _ annual: XCUIElement,
        monthly: XCUIElement,
        subscribe: XCUIElement
    ) -> NSPredicate {
        NSPredicate { _, _ in
            annual.exists && annual.isHittable && annual.label.contains("24.99")
                && monthly.exists && monthly.label.contains("2.99")
                && subscribe.exists && subscribe.label.contains("24.99")
        }
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        var tries = 0
        while element.exists && !element.isHittable && tries < 8 {
            app.swipeUp(velocity: .slow)
            tries += 1
        }
    }

    private func labels(in app: XCUIApplication) -> String {
        let texts = app.staticTexts.allElementsBoundByIndex.map(\.label)
        let buttons = app.buttons.allElementsBoundByIndex.map(\.label)
        return (texts + buttons).joined(separator: "\n")
    }
}
