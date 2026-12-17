import SwiftUI

/// Opens a paid screen while a store subscription is active, including its introductory free trial.
///
/// Without one, screens built from the driver's own numbers (`blurred`) stay visible under a
/// blur with «Посчитано по вашим N грузам — открыть в Premium»; tools without numbers show the
/// locked pane. Android wraps the same screens in `PremiumGate`. The journal itself stays free.
struct PremiumGateModifier: ViewModifier {
    @Environment(AppState.self) private var appState
    let message: LocalizedStringKey
    var entry: PaywallEntry = .general
    var teaser: String?
    var blurred = false

    func body(content: Content) -> some View {
        // A paying driver offline opens the screen from the cached entitlement right away instead
        // of waiting on a spinner for the App Store to answer (GB-138 6.1).
        if appState.premium.isActive {
            content
        } else if !appState.premium.didRefresh {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .forestBackground()
        } else if blurred, appState.catalog.loads.contains(where: { !$0.isCancelled }) {
            PremiumBlurredTeaser(entry: entry) { content }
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

/// The real screen under a blur, not tappable, with one calm card on top.
struct PremiumBlurredTeaser<Content: View>: View {
    @Environment(AppState.self) private var appState
    let entry: PaywallEntry
    @ViewBuilder var content: Content
    @State private var showPaywall = false

    var body: some View {
        let count = appState.catalog.loads.filter { !$0.isCancelled }.count
        ZStack {
            content
                .blur(radius: 9)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            // Scrim so the lock text reads over bright blurred numbers (GB-138 6.11).
            Color.forestBackground.opacity(0.35)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            VStack(spacing: Spacing.tight) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(Color.brandGoldInk)
                    .accessibilityHidden(true)
                Text(String(localized: "premium.teaser.counted \(count)"))
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("premium.locked.open") { showPaywall = true }
                    .buttonStyle(GoldButtonStyle())
                    .accessibilityIdentifier("truckorig.premium.teaser.open")
                Text("premium.locked.freeNote")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Spacing.standard)
            .background(Color.forestCard, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                    .stroke(Color.brandGold.opacity(0.6), lineWidth: 1)
            )
            .padding(Spacing.section)
        }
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
        teaser: String? = nil,
        blurred: Bool = false
    ) -> some View {
        modifier(PremiumGateModifier(message: message, entry: entry, teaser: teaser, blurred: blurred))
    }
}
