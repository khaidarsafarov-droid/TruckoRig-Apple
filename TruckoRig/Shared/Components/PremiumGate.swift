import SwiftUI

/// Hides a paid screen until StoreKit says the subscription is active.
///
/// Android wraps the same screens in `PremiumGate`. The journal itself stays free.
struct PremiumGateModifier: ViewModifier {
    @Environment(AppState.self) private var appState
    let message: LocalizedStringKey
    var entry: PaywallEntry = .general
    var teaser: String?

    func body(content: Content) -> some View {
        if !appState.premium.didRefresh {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .forestBackground()
        } else if appState.premium.isActive {
            content
        } else {
            PremiumLockedPane(message: message, entry: entry, teaser: teaser)
        }
    }
}

/// Soft lock: the tool's own headline and what stays free, then the contextual paywall.
struct PremiumLockedPane: View {
    @Environment(AppState.self) private var appState
    let message: LocalizedStringKey
    var entry: PaywallEntry = .general
    /// One line on the driver's own numbers, e.g. diesel already on file.
    var teaser: String?
    @State private var showPaywall = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.standard) {
            Text(PaywallHeadline.key(for: entry))
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .font(.appBody)
                .foregroundStyle(Color.forestTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let teaser {
                Text(teaser)
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.brandGoldInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("truckorig.premium.teaser")
            }
            Button("premium.locked.open") { showPaywall = true }
                .buttonStyle(GoldButtonStyle())
            Text("premium.locked.freeNote")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.standard)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .forestBackground()
        .sheet(isPresented: $showPaywall) {
            PremiumPaywallSheet(entry: entry, onClose: { showPaywall = false })
                .environment(appState)
        }
    }
}

extension View {
    func premiumGated(
        _ message: LocalizedStringKey,
        entry: PaywallEntry = .general,
        teaser: String? = nil
    ) -> some View {
        modifier(PremiumGateModifier(message: message, entry: entry, teaser: teaser))
    }
}
