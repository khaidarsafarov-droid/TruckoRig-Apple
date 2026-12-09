import SwiftUI

/// Dismissable note on the settings Premium block, two days before the store trial ends.
struct TrialEndReminderBanner: View {
    var text: String
    var onDismiss: () -> Void
    var onManage: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 4) {
                Text(text)
                    .font(.appBody)
                    .foregroundStyle(Color.heroText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.heroText)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("premium.close"))
            }
            Button(action: onManage) {
                Text("settings.premium.manage")
            }
            .buttonStyle(GoldButtonStyle())
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: Spacing.cardLargeRadius, style: .continuous))
    }
}

/// Premium block on Settings: status, the trial banner, and subscription management.
struct SettingsPremiumSection: View {
    @Environment(AppState.self) private var appState
    @State private var showPaywall = false

    var body: some View {
        let premium = appState.premium
        VStack(alignment: .leading, spacing: 12) {
            Text("premium.title")
                .font(.appHeadline)
                .foregroundStyle(Color.heroText)
            if premium.subscriptionActive {
                Text("premium.active")
                    .font(.appBody)
                    .foregroundStyle(Color.heroText)
                #if !SIDELOAD
                Text("settings.premium.renews")
                    .font(.appCaption)
                    .foregroundStyle(Color.heroTextMuted)
                if premium.shouldShowBanner {
                    TrialEndReminderBanner(
                        text: premium.reminderText,
                        onDismiss: { premium.dismissBanner() },
                        onManage: { Task { await premium.manage() } }
                    )
                }
                Button {
                    Task { await premium.manage() }
                } label: {
                    Text("settings.premium.manage")
                }
                .buttonStyle(GoldButtonStyle())
                #endif
            } else {
                Text("premium.free")
                    .font(.appBody)
                    .foregroundStyle(Color.heroText)
                    .fixedSize(horizontal: false, vertical: true)
                if let offer = storeTrialOffer(premium) {
                    Text(offer)
                        .font(.appCaption)
                        .foregroundStyle(Color.heroTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                SubscriptionLegalNotice(
                    priceText: premium.displayPrice,
                    includesFreeMonth: premium.includesFreeMonth,
                    textColor: Color.heroTextMuted,
                    linkColor: Color.heroText
                )
                Button {
                    showPaywall = true
                } label: {
                    Text("premium.subscribe")
                }
                .buttonStyle(GoldButtonStyle())
                Button {
                    Task { await premium.restore() }
                } label: {
                    Text("premium.restore")
                        .font(.appBodyMedium)
                        .frame(maxWidth: .infinity)
                }
                .foregroundStyle(Color.heroText)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            HeroGradient()
                .clipShape(RoundedRectangle(cornerRadius: Spacing.cardLargeRadius, style: .continuous))
        }
        .sheet(isPresented: $showPaywall) {
            PremiumPaywallSheet(onClose: { showPaywall = false })
                .environment(appState)
        }
    }

    /// Store introductory offer. Shown only with a live StoreKit price, never a hardcoded one.
    private func storeTrialOffer(_ premium: PremiumController) -> String? {
        guard premium.includesFreeMonth, let price = premium.displayPrice else { return nil }
        let days = premium.trialLength(for: .monthly).days
        return String(localized: "premium.free.storeTrial \(days) \(price)")
    }
}

struct PremiumPaywallSheet: View {
    @Environment(AppState.self) private var appState
    var entry: PaywallEntry = .general
    var onClose: () -> Void

    var body: some View {
        let premium = appState.premium
        PaywallView(
            priceText: premium.displayPrice ?? TelegramOnboardingFlow.monthlyFallback,
            includesFreeMonth: premium.includesFreeMonth,
            isLoading: false,
            isPurchasing: premium.isPurchasing,
            entry: entry,
            annualPriceText: premium.annualDisplayPrice ?? TelegramOnboardingFlow.yearlyFallback,
            annualIncludesFreeMonth: premium.includesFreeMonth(for: .annual),
            annualSavingsPercent: premium.annualSavingsPercent,
            annualPerMonthText: premium.annualPerMonthDisplayPrice,
            trialLength: premium.trialLength(for: .monthly),
            annualTrialLength: premium.trialLength(for: .annual),
            onSubscribe: { Task { await premium.purchase() } },
            onRestore: { Task { await premium.restore() } },
            onClose: onClose,
            onSubscribePlan: { plan in Task { await premium.purchase(plan: plan) } }
        )
        .onChange(of: premium.subscriptionActive) { _, active in
            if active { onClose() }
        }
        .alert(
            "error.title",
            isPresented: Binding(
                get: { premium.purchaseError != nil },
                set: { if !$0 { premium.clearPurchaseError() } }
            ),
            actions: { Button("action.ok") { premium.clearPurchaseError() } },
            message: { Text(premium.purchaseError ?? "") }
        )
    }
}
