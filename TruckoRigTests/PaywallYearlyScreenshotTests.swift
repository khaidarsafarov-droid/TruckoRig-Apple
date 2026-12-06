import SwiftUI
import UIKit
import XCTest
@testable import TruckoRig

/// Renders the production paywall at iPhone 15 Pro Max size (430×932 pt @3x = 1290×2796).
///
/// The macOS workflow copies `Documents/paywall_yearly_1290x2796.png`. StoreKit's prices are
/// used when they are the US yearly and monthly amounts; otherwise the Premium.storekit
/// US prices ($24.99 / $2.99) are shown. The yearly plan is the default selection.
@MainActor
final class PaywallYearlyScreenshotTests: XCTestCase {

    private let shotName = "paywall_yearly_1290x2796.png"
    private let pointSize = CGSize(width: 430, height: 932)

    override func tearDown() {
        AppLocale.apply(.system)
        super.tearDown()
    }

    func testRenderYearlyPaywallAtAppStoreSize() async throws {
        AppLocale.apply(.english)
        let catalog = try await catalogForScreenshot()
        XCTAssertTrue(catalog.annualDisplayPrice?.contains("24.99") == true, "\(catalog)")
        XCTAssertTrue(catalog.displayPrice?.contains("2.99") == true, "\(catalog)")

        let paywall = PaywallView(
            priceText: catalog.displayPrice,
            includesFreeMonth: catalog.includesFreeMonth,
            isLoading: false,
            annualPriceText: catalog.annualDisplayPrice,
            annualIncludesFreeMonth: catalog.annualIncludesFreeMonth,
            annualSavingsPercent: catalog.annualSavingsPercent,
            trialLength: catalog.monthlyTrial,
            annualTrialLength: catalog.annualTrial,
            safeAreaBottom: 34,
            onSubscribe: {},
            onRestore: {},
            onClose: {},
            scrollPlanIntoView: true
        )
        .environment(\.locale, Locale(identifier: "en"))
        .modifier(AppCabinTheme(mode: .dark, oledDark: false, reduceMotion: true))

        let data = try await render(paywall)
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = folder.appendingPathComponent(shotName)
        try data.write(to: url, options: Data.WritingOptions.atomic)
        print("PAYWALL_SHOT \(url.path)")

        guard let image = UIImage(data: data), let cgImage = image.cgImage else {
            XCTFail("Rendered PNG did not decode")
            return
        }
        XCTAssertEqual(cgImage.width, 1290, "width \(cgImage.width)")
        XCTAssertEqual(cgImage.height, 2796, "height \(cgImage.height)")
        XCTAssertGreaterThan(data.count, 10_000, "paywall render looks empty")
    }

    private func catalogForScreenshot() async throws -> PremiumCatalog {
        let empty = PremiumCatalog(displayPrice: nil, includesFreeMonth: true)
        let store = await storeCatalog()
        let yearly = store.annualDisplayPrice ?? ""
        let monthly = store.displayPrice ?? ""
        if yearly.contains("24.99") && monthly.contains("2.99") {
            return store
        }
        return PaywallScreenshotCatalog.fallbackIfNeeded(empty, screenshot: true)
    }

    private func storeCatalog() async -> PremiumCatalog {
        await withTaskGroup(of: PremiumCatalog?.self) { group in
            group.addTask { @MainActor in
                try? await StoreKitPremiumGateway().loadCatalog()
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? PremiumCatalog(displayPrice: nil, includesFreeMonth: true)
        }
    }

    private func render<V: View>(_ view: V) async throws -> Data {
        let host = UIHostingController(rootView: view.frame(width: pointSize.width, height: pointSize.height))
        host.safeAreaRegions = []
        host.additionalSafeAreaInsets = UIEdgeInsets(top: 59, left: 0, bottom: 0, right: 0)
        host.overrideUserInterfaceStyle = .dark
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: .zero)
        window.overrideUserInterfaceStyle = .dark
        let bounds = CGRect(origin: .zero, size: pointSize)
        window.frame = bounds
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = bounds
        UIView.setAnimationsEnabled(false)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 1_200_000_000)
        window.frame = bounds
        host.view.frame = bounds
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        // The sticky footer covers the bottom of the scroll view. Leave that
        // height free so the yearly terms sit above the subscribe button.
        scrollToBottom(host.view, reserve: 150)
        host.view.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        let image = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            host.view.drawHierarchy(in: bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        guard let data = image.pngData() else {
            XCTFail("PNG encoding failed")
            return Data()
        }
        return data
    }

    private func scrollToBottom(_ view: UIView, reserve: CGFloat) {
        if let scroll = view as? UIScrollView, scroll.contentSize.height > scroll.bounds.height + 1 {
            let y = max(0, scroll.contentSize.height - scroll.bounds.height - reserve)
            scroll.setContentOffset(CGPoint(x: 0, y: y), animated: false)
        }
        for subview in view.subviews {
            scrollToBottom(subview, reserve: reserve)
        }
    }
}
