import SwiftUI
import UIKit

/// Bottom obstruction for the paywall. The larger of the safe area and the keyboard, never the sum.
enum PaywallInsets {
    static func bottom(safeArea: CGFloat, keyboard: CGFloat) -> CGFloat {
        max(safeArea, keyboard)
    }
}

struct PaywallButtonFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.height > 0 { value = next }
    }
}

struct PaywallContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Records where the subscribe button landed so the layout test can measure it.
final class PaywallLayoutProbe {
    var subscribeFrame: CGRect = .zero
    var contentHeight: CGFloat = 0
}

/// Contextual paywall (Gemini review, Midnight & Gold): compact hero with the offer pill and a
/// headline for the tool the driver came from, that tool's outcome first, four outcomes instead of
/// a long checklist, a plan choice when the App Store returns the yearly plan, and a sticky footer
/// so the subscribe button is always above the taller of the safe area and the keyboard.
struct PaywallView: View {
    /// StoreKit monthly price. `nil` shows the button without a number.
    var priceText: String?
    var includesFreeMonth: Bool
    var isLoading: Bool
    var entry: PaywallEntry = .general
    /// StoreKit yearly price. `nil` hides the plan choice.
    var annualPriceText: String? = nil
    var annualIncludesFreeMonth: Bool = false
    var annualSavingsPercent: Int? = nil
    /// StoreKit trial lengths; `nil` uses the fallback (7 days month, 14 days year).
    var trialLength: StoreTrialLength? = nil
    var annualTrialLength: StoreTrialLength? = nil
    /// Home-indicator (or test) inset. `nil` reads the safe area.
    var safeAreaBottom: CGFloat?
    var keyboardHeight: CGFloat = 0
    var layoutProbe: PaywallLayoutProbe?
    var onSubscribe: () -> Void
    var onRestore: () -> Void
    var onClose: () -> Void
    /// Receives the chosen plan. Falls back to `onSubscribe` (monthly) when not set.
    var onSubscribePlan: ((PremiumPlan) -> Void)? = nil
    /// Scrolls the yearly/monthly choice into view once StoreKit (or the screenshot fallback) has it.
    var scrollPlanIntoView: Bool = false

    @State private var observedKeyboard: CGFloat = 0
    @State private var chosenPlan: PremiumPlan?

    private var keyboard: CGFloat {
        keyboardHeight > 0 ? keyboardHeight : observedKeyboard
    }

    private var offersAnnual: Bool { annualPriceText != nil }

    private func revealPlans(_ available: Bool, using scroller: ScrollViewProxy) {
        guard scrollPlanIntoView, available else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                scroller.scrollTo("paywall.plans", anchor: .center)
            }
        }
    }

    /// The year is preselected when the App Store offers it (anchor price), otherwise the month.
    private var plan: PremiumPlan {
        if let chosenPlan, chosenPlan == .monthly || offersAnnual { return chosenPlan }
        return offersAnnual ? .annual : .monthly
    }

    private var planPrice: String? { plan == .annual ? annualPriceText : priceText }
    private var planFreeMonth: Bool { plan == .annual ? annualIncludesFreeMonth : includesFreeMonth }
    private var planTrialLength: StoreTrialLength? { plan == .annual ? annualTrialLength : trialLength }
    /// «7 дней» / «14 дней», from StoreKit or the fallback.
    private var trialPhrase: String {
        StoreTrialText.phrase(StoreTrialLength.resolved(planTrialLength, plan: plan))
    }

    var body: some View {
        GeometryReader { proxy in
            let safe = safeAreaBottom ?? proxy.safeAreaInsets.bottom
            let inset = PaywallInsets.bottom(safeArea: safe, keyboard: keyboard)
            ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    hero
                    VStack(alignment: .leading, spacing: 12) {
                        Text(planFreeMonth ? "premium.body.trial \(trialPhrase)" : "premium.body")
                            .font(.appBody)
                            .foregroundStyle(Color.forestText)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("paywall.body")
                        PaywallIncludedSection(entry: entry)
                        if offersAnnual {
                            planPicker
                                .id("paywall.plans")
                        }
                        SubscriptionLegalNotice(
                            priceText: planPrice,
                            includesFreeMonth: planFreeMonth,
                            plan: plan,
                            trialLength: planTrialLength
                        )
                        Button(action: onClose) {
                            Text("premium.back")
                                .font(.appBody)
                                .frame(maxWidth: .infinity)
                        }
                        .foregroundStyle(Color.forestTextSecondary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        Color.forestCard,
                        in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                    )
                    if scrollPlanIntoView {
                        // Keeps the auto-renew terms above the sticky footer in the review shot.
                        Color.clear.frame(height: 160)
                    }
                }
                .padding(16)
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(key: PaywallContentHeightKey.self, value: geo.size.height)
                    }
                }
            }
            .onChange(of: offersAnnual, initial: true) { _, available in
                revealPlans(available, using: scroller)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                footer(inset: inset)
            }
            .ignoresSafeArea(edges: .bottom)
            .ignoresSafeArea(.keyboard, edges: .bottom)
            }
        }
        .background(Color.forestBackground.ignoresSafeArea())
        .onPreferenceChange(PaywallButtonFrameKey.self) { frame in
            layoutProbe?.subscribeFrame = frame
        }
        .onPreferenceChange(PaywallContentHeightKey.self) { height in
            layoutProbe?.contentHeight = height
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let screenMaxY = UIScreen.main.bounds.maxY
            observedKeyboard = max(0, screenMaxY - frame.minY)
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            if planFreeMonth {
                Text("premium.pill.trial \(trialPhrase)")
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.goldOnGold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.brandGold, in: Capsule())
                    .accessibilityIdentifier("paywall.pill")
            }
            Text("premium.title")
                .font(.appCaptionMedium)
                .foregroundStyle(Color.heroTextMuted)
            Text(PaywallHeadline.key(for: entry))
                .font(.appTitle)
                .foregroundStyle(Color.heroText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("paywall.headline")
            Text("premium.subheadline")
                .font(.appCallout)
                .foregroundStyle(Color.heroTextMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background {
            HeroGradient()
                .clipShape(RoundedRectangle(cornerRadius: Spacing.cardLargeRadius, style: .continuous))
        }
    }

    private var planPicker: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { planCards }
            VStack(spacing: 8) { planCards }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("premium.plan.choose")
    }

    @ViewBuilder
    private var planCards: some View {
        PaywallPlanCard(
            title: "premium.plan.annual",
            price: annualPriceText.map { "premium.plan.perYear \($0)" },
            badge: annualSavingsPercent.map { "premium.plan.save \($0)" },
            selected: plan == .annual,
            identifier: "paywall.plan.annual"
        ) { chosenPlan = .annual }
        PaywallPlanCard(
            title: "premium.plan.monthly",
            price: priceText.map { "premium.plan.perMonth \($0)" },
            badge: nil,
            selected: plan == .monthly,
            identifier: "paywall.plan.monthly"
        ) { chosenPlan = .monthly }
    }

    private func footer(inset: CGFloat) -> some View {
        VStack(spacing: 4) {
            Button {
                if let onSubscribePlan {
                    onSubscribePlan(plan)
                } else {
                    onSubscribe()
                }
            } label: {
                Text(subscribeLabel)
            }
            .buttonStyle(GoldButtonStyle())
            .disabled(isLoading)
            .accessibilityIdentifier("paywall.subscribe")
            .background {
                GeometryReader { geo in
                    Color.clear.preference(
                        key: PaywallButtonFrameKey.self,
                        value: geo.frame(in: .global)
                    )
                }
            }
            Button(action: onRestore) {
                Text("premium.restore")
                    .font(.appBodyMedium)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("paywall.restore")
            Color.clear.frame(height: inset)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .background(Color.forestBackground.ignoresSafeArea())
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.forestSeparator)
                .frame(height: 1)
                .accessibilityHidden(true)
        }
    }

    private var subscribeLabel: LocalizedStringKey {
        if isLoading { return "premium.price.loading" }
        guard let price = planPrice else {
            return planFreeMonth ? "premium.subscribe.trial \(trialPhrase)" : "premium.subscribe.plain"
        }
        switch (plan, planFreeMonth) {
        case (.monthly, true): return "premium.subscribe.price \(trialPhrase) \(price)"
        case (.monthly, false): return "premium.subscribe.paid \(price)"
        case (.annual, true): return "premium.subscribe.annual.price \(trialPhrase) \(price)"
        case (.annual, false): return "premium.subscribe.annual.paid \(price)"
        }
    }

    static let subscribeID = "paywall.subscribe"
}

/// One plan in the picker. Gold edge when selected.
private struct PaywallPlanCard: View {
    var title: LocalizedStringKey
    var price: LocalizedStringKey?
    var badge: LocalizedStringKey?
    var selected: Bool
    var identifier: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.appHeadline)
                        .foregroundStyle(Color.forestText)
                    Spacer(minLength: 4)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.brandGold : Color.forestTextSecondary)
                        .accessibilityHidden(true)
                }
                if let price {
                    Text(price)
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let badge {
                    Text(badge)
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.goldOnGold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.brandGold, in: Capsule())
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                Color.forestSurfaceMuted,
                in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                    .stroke(selected ? Color.brandGold : Color.forestSeparator, lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}
