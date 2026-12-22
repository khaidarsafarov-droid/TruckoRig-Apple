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

/// Premium paywall. Full (after onboarding and from Settings) leads with the trial.
/// Short (a locked tool) leads with four verified outcomes. Prices come from StoreKit.
struct PaywallView: View {
    /// StoreKit monthly price. `nil` shows the button without a number.
    var priceText: String?
    var includesFreeMonth: Bool
    var isLoading: Bool
    /// True while purchase or restore is already talking to the App Store.
    var isPurchasing: Bool = false
    var entry: PaywallEntry = .general
    /// StoreKit yearly price. `nil` hides the plan choice.
    var annualPriceText: String? = nil
    var annualIncludesFreeMonth: Bool = false
    var annualSavingsPercent: Int? = nil
    /// Yearly price ÷ 12, formatted with the product's price style.
    var annualPerMonthText: String? = nil
    /// "$9.89" saved a year against monthly, from StoreKit. Nil shows the percent only.
    var annualSavingsText: String? = nil
    /// StoreKit trial lengths; `nil` uses the 14-day fallback on both plans.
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
    /// GB-138 6.8: StoreKit sent no price (error or 15 s timeout). The main button becomes Retry.
    var priceFailed: Bool = false
    var onRetryPrice: (() -> Void)? = nil
    /// Plan picked before the sheet opened (onboarding plan cards). Nil uses the default.
    var initialPlan: PremiumPlan? = nil

    @State private var observedKeyboard: CGFloat = 0
    @State private var chosenPlan: PremiumPlan?

    private var keyboard: CGFloat {
        keyboardHeight > 0 ? keyboardHeight : observedKeyboard
    }

    private var offersAnnual: Bool { annualPriceText != nil }

    /// The year is preselected when the App Store offers it, otherwise the month.
    private var plan: PremiumPlan {
        if let picked = chosenPlan ?? initialPlan, picked == .monthly || offersAnnual { return picked }
        return offersAnnual ? .annual : .monthly
    }

    private var presentation: PaywallPresentation {
        PaywallPresentation.forEntry(entry)
    }

    private var planPrice: String? { plan == .annual ? annualPriceText : priceText }
    private var planFreeMonth: Bool { plan == .annual ? annualIncludesFreeMonth : includesFreeMonth }

    /// Neutral while the App Store price loads, so the header never promises a trial (or a paid
    /// headline) that flips once StoreKit answers (GB-138 6.5).
    private var headlineKey: LocalizedStringKey {
        if isLoading && priceText == nil { return "premium.title" }
        return planFreeMonth ? PaywallHeadline.key(for: entry) : "premium.short.headline"
    }
    private var planTrialLength: StoreTrialLength? { plan == .annual ? annualTrialLength : trialLength }

    private var resolvedTrial: StoreTrialLength {
        StoreTrialLength.resolved(planTrialLength, plan: plan)
    }

    private var timeline: PaywallTimelineDays {
        PaywallPitch.timeline(trialDays: resolvedTrial.days)
    }

    var body: some View {
        GeometryReader { proxy in
            let safe = safeAreaBottom ?? proxy.safeAreaInsets.bottom
            let inset = PaywallInsets.bottom(safeArea: safe, keyboard: keyboard)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    hero
                    VStack(alignment: .leading, spacing: 12) {
                        offerBody
                        if offersAnnual {
                            planPicker
                        }
                        LegalDocumentLinks()
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        Color.forestCard,
                        in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                    )
                }
                .padding(16)
                // Room under the legal links so they scroll clear of the pinned purchase bar (GB-195).
                .padding(.bottom, 12)
                .background {
                    GeometryReader { geo in
                        Color.clear.preference(key: PaywallContentHeightKey.self, value: geo.size.height)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                footer(inset: inset)
            }
            .ignoresSafeArea(edges: .bottom)
            .ignoresSafeArea(.keyboard, edges: .bottom)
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

    @ViewBuilder
    private var offerBody: some View {
        switch presentation {
        case .full:
            if planFreeMonth {
                PaywallTimelineView(reminderDay: timeline.reminderDay, endDay: timeline.endDay)
            }
            Text("premium.privacy.line")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("paywall.privacy")
                .preference(key: PaywallRowIDKey.self, value: ["paywall.privacy"])
            // What Premium gives, visible at once even offline (GB-138 6.6).
            PaywallBulletList(entry: entry)
        case .short:
            PaywallBulletList(entry: entry)
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text("premium.title")
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.heroTextMuted)
                    .accessibilityIdentifier("paywall.product")
                if let pill = pricePill {
                    Text(pill)
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.goldOnGold)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(Color.brandGold, in: Capsule())
                        .accessibilityIdentifier("paywall.pricePill")
                }
                Spacer(minLength: 0)
                // Close at the top, always reachable at large text sizes (GB-138 6.9).
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.heroText)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("premium.back"))
                .accessibilityIdentifier("qa.paywall.close")
            }
            Text(headlineKey)
                .font(.appTitle)
                .foregroundStyle(Color.heroText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("paywall.headline")
            if presentation == .full, planFreeMonth {
                Text(subhead)
                    .font(.appCallout)
                    .foregroundStyle(Color.heroTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("paywall.subhead")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background {
            HeroGradient()
                .clipShape(RoundedRectangle(cornerRadius: Spacing.cardLargeRadius, style: .continuous))
        }
    }

    /// Store price of the chosen plan, with the trial when it has one. Never a hardcoded number.
    private var pricePill: LocalizedStringKey? {
        guard let price = planPrice else { return nil }
        if planFreeMonth { return "premium.pill.trial \(resolvedTrial.days)" }
        return plan == .annual ? "premium.plan.perYear \(price)" : "premium.plan.perMonth \(price)"
    }

    private var subhead: LocalizedStringKey {
        switch PaywallPitch.subhead(trialDays: resolvedTrial.days) {
        case .twoSettlementWeeks:
            return "premium.full.subhead.14"
        case .oneSettlementWeek:
            return "premium.full.subhead.7"
        case .days(let count):
            return "premium.full.subhead.days \(count)"
        }
    }

    private var planPicker: some View {
        ViewThatFits(in: .horizontal) {
            // Both plans share the taller card's height, top-aligned (GB-195).
            HStack(alignment: .top, spacing: 8) { planCards(fillsHeight: true) }
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) { planCards(fillsHeight: false) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("premium.plan.choose")
    }

    @ViewBuilder
    private func planCards(fillsHeight: Bool) -> some View {
        PaywallPlanCard(
            title: "premium.plan.annual",
            price: annualPriceText.map { "premium.plan.perYear \($0)" },
            equivalent: annualPerMonthText.map { "premium.plan.perMonth \($0)" },
            badge: annualBadge,
            trial: cardTrial(.annual, free: annualIncludesFreeMonth, length: annualTrialLength),
            selected: plan == .annual,
            fillsHeight: fillsHeight,
            identifier: "paywall.plan.annual"
        ) { chosenPlan = .annual }
        PaywallPlanCard(
            title: "premium.plan.monthly",
            price: priceText.map { "premium.plan.perMonth \($0)" },
            equivalent: nil,
            badge: nil,
            trial: cardTrial(.monthly, free: includesFreeMonth, length: trialLength),
            selected: plan == .monthly,
            fillsHeight: fillsHeight,
            identifier: "paywall.plan.monthly"
        ) { chosenPlan = .monthly }
    }

    private func cardTrial(_ plan: PremiumPlan, free: Bool, length: StoreTrialLength?) -> LocalizedStringKey? {
        guard free else { return nil }
        return "premium.pill.trial \(StoreTrialLength.resolved(length, plan: plan).days)"
    }

    /// "Save 16% · $9.89" when StoreKit gave both numbers (GB-138 6.14).
    private var annualBadge: LocalizedStringKey? {
        guard let percent = annualSavingsPercent else { return nil }
        if let amount = annualSavingsText { return "premium.plan.saveAmount \(percent) \(amount)" }
        return "premium.plan.save \(percent)"
    }

    private func footer(inset: CGFloat) -> some View {
        VStack(spacing: 4) {
            if priceFailed, let onRetryPrice {
                Text("settings.premium.priceError")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestError)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                Button(action: onRetryPrice) {
                    Text("settings.premium.retry")
                }
                .buttonStyle(GoldButtonStyle())
                .accessibilityIdentifier("paywall.retryPrice")
            }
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
            .disabled(isLoading || isPurchasing || (priceFailed && onRetryPrice != nil))
            .opacity(priceFailed && onRetryPrice != nil ? 0 : 1)
            .frame(height: priceFailed && onRetryPrice != nil ? 0 : nil)
            .accessibilityIdentifier("paywall.subscribe")
            .background {
                GeometryReader { geo in
                    Color.clear.preference(
                        key: PaywallButtonFrameKey.self,
                        value: geo.frame(in: .global)
                    )
                }
            }
            Text(disclosure)
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("paywall.legal")
            Button(action: onRestore) {
                Text("premium.restore")
                    .font(.appBodyMedium)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .disabled(isPurchasing)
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
        guard planFreeMonth else { return "premium.cta.continue" }
        return "premium.cta.trial \(resolvedTrial.days)"
    }

    private var periodWord: String {
        let key: String.LocalizationValue
        switch plan {
        case .annual:
            key = "premium.period.year"
        case .monthly:
            key = "premium.period.month"
        }
        return String(localized: key)
    }

    private var disclosure: LocalizedStringKey {
        let period = periodWord
        guard let price = planPrice else {
            return planFreeMonth ? "premium.disclosure.trial.noPrice" : "premium.disclosure.paid.noPrice"
        }
        if planFreeMonth {
            return "premium.disclosure.trial \(price) \(period)"
        }
        return "premium.disclosure.paid \(price) \(period)"
    }

    static let subscribeID = "paywall.subscribe"
}

/// One plan in the picker. Gold edge when selected. Yearly also shows the per-month equivalent.
struct PaywallPlanCard: View {
    var title: LocalizedStringKey
    var price: LocalizedStringKey?
    var equivalent: LocalizedStringKey?
    var badge: LocalizedStringKey?
    /// "14 days free" inside the card when this plan has the store trial.
    var trial: LocalizedStringKey? = nil
    var selected: Bool
    /// Side-by-side picker: stretch to the row height so both cards match.
    var fillsHeight: Bool = false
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
                if let equivalent {
                    Text(equivalent)
                        .font(.appCallout)
                        .foregroundStyle(Color.forestTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let trial {
                    Text(trial)
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.brandGold)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let badge {
                    Text(badge)
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.goldOnGold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.brandGold, in: Capsule())
                        .modifier(PaywallSavingsBadgeMotion())
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
            .frame(maxHeight: fillsHeight ? .infinity : nil, alignment: .topLeading)
            .background(
                Color.forestSurfaceMuted,
                in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                    .stroke(selected ? Color.brandGold : Color.forestSeparator, lineWidth: selected ? 2 : 1)
            )
        }
        .buttonStyle(.cabinPress)
        .frame(maxHeight: fillsHeight ? .infinity : nil)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
        .modifier(PaywallAnnualChrome(elevated: identifier == "paywall.plan.annual", selected: selected))
    }
}

/// One settle of the savings badge. It does not loop.
private struct PaywallSavingsBadgeMotion: ViewModifier {
    @Environment(\.cabinReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown || reduceMotion ? 1 : 0.86)
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear {
                if reduceMotion {
                    shown = true
                } else {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.68)) { shown = true }
                }
            }
    }
}

/// Annual plan sits forward: gold edge, a quiet outer glow, and a one-shot badge settle.
private struct PaywallAnnualChrome: ViewModifier {
    var elevated: Bool
    var selected: Bool
    @Environment(\.cabinReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var settled = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if elevated {
                    RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [Color.goldStart, Color.brandGold],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            lineWidth: selected ? 2 : 1.5
                        )
                }
            }
            .shadow(
                color: elevated ? Color.brandGold.opacity(colorScheme == .dark ? 0.38 : 0.22) : .clear,
                radius: elevated ? 10 : 0,
                y: elevated ? 2 : 0
            )
            .scaleEffect(elevated && !settled && !reduceMotion ? 0.98 : 1)
            .onAppear {
                guard elevated else {
                    settled = true
                    return
                }
                if reduceMotion {
                    settled = true
                } else {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.7)) { settled = true }
                }
            }
    }
}
