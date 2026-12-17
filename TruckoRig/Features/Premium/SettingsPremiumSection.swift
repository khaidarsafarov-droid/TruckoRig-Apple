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
    /// The first App Store answer took longer than `PremiumPriceLine.loadingTimeout`.
    @State private var priceTimedOut = false
    @State private var retryingPrice = false
    /// Restore found the subscription: a short confirmation (GB-138 6.3).
    @State private var restoreSucceeded = false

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
                Text(premium.autoRenews ? "settings.premium.renews" : "settings.premium.lapses")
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
                priceLine(premium)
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
                    Task {
                        await premium.restore()
                        restoreSucceeded = premium.subscriptionActive
                    }
                } label: {
                    HStack(spacing: 8) {
                        if premium.isPurchasing {
                            ProgressView()
                                .tint(Color.heroText)
                        }
                        Text("premium.restore")
                            .font(.appBodyMedium)
                    }
                    .frame(maxWidth: .infinity)
                }
                .foregroundStyle(Color.heroText)
                .disabled(premium.isPurchasing)
                .accessibilityIdentifier("qa.settings.premium.restore")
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
        // Restore from Settings reports its result here; the paywall sheet shows its own (GB-138 6.3).
        .alert(
            "error.title",
            isPresented: Binding(
                get: { !showPaywall && premium.purchaseError != nil },
                set: { if !$0 { premium.clearPurchaseError() } }
            ),
            actions: { Button("action.ok") { premium.clearPurchaseError() } },
            message: { Text(premium.purchaseError ?? "") }
        )
        .alert("premium.restore.success", isPresented: $restoreSucceeded) {
            Button("action.ok") {}
        }
        .task {
            guard !premium.didRefresh, premium.displayPrice == nil else { return }
            try? await Task.sleep(nanoseconds: UInt64(PremiumPriceLine.loadingTimeout * 1_000_000_000))
            priceTimedOut = true
        }
    }

    /// Price state on the card: a short wait, the StoreKit price, or an error with Retry. Never an endless spinner.
    @ViewBuilder
    private func priceLine(_ premium: PremiumController) -> some View {
        let line = PremiumPriceLine.state(
            price: premium.displayPrice,
            didRefresh: premium.didRefresh,
            timedOut: priceTimedOut,
            retrying: retryingPrice
        )
        switch line {
        case .loading:
            HStack(spacing: 8) {
                ProgressView()
                    .tint(Color.heroText)
                Text("premium.price.loading")
                    .font(.appCaption)
                    .foregroundStyle(Color.heroTextMuted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("qa.settings.premium.priceLoading")
        case .ready:
            EmptyView()
        case .unavailable:
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text("settings.premium.priceError")
                        .font(.appCaption)
                        .foregroundStyle(Color.heroText)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "wifi.exclamationmark")
                        .foregroundStyle(Color.heroText)
                        .accessibilityHidden(true)
                }
                Button {
                    retryPrice(premium)
                } label: {
                    Label("settings.premium.retry", systemImage: "arrow.clockwise")
                        .font(.appBodyMedium)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .foregroundStyle(Color.heroText)
                .overlay(
                    RoundedRectangle(cornerRadius: Spacing.controlRadius, style: .continuous)
                        .strokeBorder(Color.heroText.opacity(0.6), lineWidth: 1)
                )
                .accessibilityIdentifier("qa.settings.premium.retry")
            }
        }
    }

    private func retryPrice(_ premium: PremiumController) {
        guard !retryingPrice else { return }
        retryingPrice = true
        Task {
            await premium.refresh()
            retryingPrice = false
            priceTimedOut = premium.displayPrice == nil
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
    var initialPlan: PremiumPlan?
    var onClose: () -> Void
    /// GB-138 6.8: same 15 s limit as Settings, then Retry instead of an endless spinner.
    @State private var priceTimedOut = false
    @State private var priceAttempt = 0

    var body: some View {
        let premium = appState.premium
        let noPrice = premium.displayPrice == nil
        PaywallView(
            priceText: premium.displayPrice,
            includesFreeMonth: premium.includesFreeMonth,
            isLoading: premium.isPurchasing || (noPrice && !premium.didRefresh && !priceTimedOut),
            isPurchasing: premium.isPurchasing,
            entry: entry,
            annualPriceText: premium.annualDisplayPrice,
            annualIncludesFreeMonth: premium.includesFreeMonth(for: .annual),
            annualSavingsPercent: premium.annualSavingsPercent,
            annualPerMonthText: premium.annualPerMonthDisplayPrice,
            annualSavingsText: premium.annualSavingsDisplayPrice,
            trialLength: premium.trialLength(for: .monthly),
            annualTrialLength: premium.trialLength(for: .annual),
            onSubscribe: { Task { await premium.purchase() } },
            onRestore: { Task { await premium.restore() } },
            onClose: onClose,
            onSubscribePlan: { plan in Task { await premium.purchase(plan: plan) } },
            priceFailed: noPrice && (premium.didRefresh || priceTimedOut),
            onRetryPrice: {
                priceTimedOut = false
                priceAttempt += 1
                Task { await premium.refresh() }
            },
            initialPlan: initialPlan
        )
        .task(id: priceAttempt) {
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled, appState.premium.displayPrice == nil { priceTimedOut = true }
        }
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
