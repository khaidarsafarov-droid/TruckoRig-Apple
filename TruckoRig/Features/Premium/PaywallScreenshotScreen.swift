import SwiftUI
import UIKit

/// Full-screen Premium paywall for the App Store review screenshot.
///
/// Shown only when the process is launched with `-TruckoRigPaywallScreenshot`.
struct PaywallScreenshotScreen: View {
    var body: some View {
        PremiumPaywallSheet(entry: .general, scrollPlanIntoView: true, onClose: {})
            .onAppear { UIView.setAnimationsEnabled(false) }
    }
}
