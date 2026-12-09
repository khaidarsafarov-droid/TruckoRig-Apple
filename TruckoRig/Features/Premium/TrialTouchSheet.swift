import SwiftUI

/// The three in-app touches of the 14-day trial. Texts: Gemini trial review §4, filled from the
/// driver's own journal. Prices only from StoreKit; a missing price hides that line.
struct TrialTouchSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let touch: TrialTouch
    @State private var plan: PremiumPlan = .annual

    var body: some View {
        let report = appState.trialValueReport()
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.standard) {
                Image(systemName: symbol)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Color.brandGoldInk)
                    .accessibilityHidden(true)
                switch touch {
                case .weekRecap: recap(report)
                case .valueReport: valueReport(report)
                case .ended: ended
                }
            }
            .padding(Spacing.standard)
            .padding(.top, Spacing.tight)
        }
        .forestBackground()
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear { appState.markTrialTouchShown(touch) }
        .onChange(of: appState.premium.subscriptionActive) { _, active in
            if active { dismiss() }
        }
        .accessibilityIdentifier("truckorig.trial.touch.\(touch.rawValue)")
    }

    private var symbol: String {
        switch touch {
        case .weekRecap: return "chart.bar.doc.horizontal"
        case .valueReport: return "hourglass"
        case .ended: return "checkmark.shield"
        }
    }

    // MARK: Touch 1, day 7

    @ViewBuilder
    private func recap(_ report: TrialValueReport) -> some View {
        title("premium.touch.recap.title")
        let loads = String(localized: "premium.touch.loads \(report.loads)")
        let gross = USMoneyFormat.currency(report.gross)
        let diesel = USMoneyFormat.currency(report.diesel)
        let net = USMoneyFormat.currency(report.netAfterDiesel)
        Text(String(localized: "premium.touch.recap.body \(loads) \(gross) \(diesel) \(rpm(report)) \(net)"))
            .font(.appBody)
            .foregroundStyle(Color.forestText)
            .fixedSize(horizontal: false, vertical: true)
        Text(String(localized: "premium.touch.recap.open \(daysPhrase)"))
            .font(.appBody)
            .foregroundStyle(Color.forestTextSecondary)
            .fixedSize(horizontal: false, vertical: true)
        Button("premium.touch.recap.ok") { dismiss() }
            .buttonStyle(GoldButtonStyle())
            .accessibilityIdentifier("truckorig.trial.recap.ok")
    }

    // MARK: Touch 2, day 12

    @ViewBuilder
    private func valueReport(_ report: TrialValueReport) -> some View {
        title(LocalizedStringKey("premium.touch.value.title \(daysPhrase)"))
        let loads = String(localized: "premium.touch.loads \(report.loads)")
        let gross = USMoneyFormat.currency(report.gross)
        Text(String(localized: "premium.touch.value.body \(loads) \(gross)"))
            .font(.appBody)
            .foregroundStyle(Color.forestText)
            .fixedSize(horizontal: false, vertical: true)
        Text(String(localized: "premium.touch.value.warning \(daysPhrase)"))
            .font(.appBody)
            .foregroundStyle(Color.forestTextSecondary)
            .fixedSize(horizontal: false, vertical: true)
        if let line = priceLine {
            Text(line)
                .font(.appBodyMedium)
                .foregroundStyle(Color.brandGoldInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        Text("premium.touch.value.noHidden")
            .font(.appCaption)
            .foregroundStyle(Color.forestTextSecondary)
            .fixedSize(horizontal: false, vertical: true)
        planPicker
        Button("premium.touch.value.keep") { purchase(chosenPlan) }
            .buttonStyle(GoldButtonStyle())
            .disabled(
                appState.premium.displayPrice(for: chosenPlan) == nil || appState.premium.isPurchasing
            )
            .accessibilityIdentifier("truckorig.trial.value.keep")
        Button("premium.touch.value.later") { dismiss() }
            .buttonStyle(.softSecondary)
    }

    /// Month / year, only when StoreKit returned the price.
    @ViewBuilder
    private var planPicker: some View {
        let premium = appState.premium
        if let month = premium.displayPrice(for: .monthly) {
            HStack(spacing: Spacing.tight) {
                planButton(.monthly, text: String(localized: "premium.touch.plan.month \(month)"))
                if let year = premium.annualDisplayPrice {
                    planButton(.annual, text: String(localized: "premium.touch.plan.year \(year)"))
                }
            }
        }
    }

    private func planButton(_ option: PremiumPlan, text: String) -> some View {
        let selected = chosenPlan == option
        return Button {
            plan = option
        } label: {
            Text(text)
                .font(.appBodyMedium)
                .foregroundStyle(Color.forestText)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.forestCard, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            selected ? Color.brandGold : Color.forestTextSecondary.opacity(0.3),
                            lineWidth: selected ? 2 : 1
                        )
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Year when StoreKit offers it, else month.
    private var chosenPlan: PremiumPlan {
        appState.premium.annualDisplayPrice == nil ? .monthly : plan
    }

    private var priceLine: String? {
        let premium = appState.premium
        guard let month = premium.displayPrice(for: .monthly) else { return nil }
        if let year = premium.annualDisplayPrice {
            return String(localized: "premium.touch.value.price \(month) \(year)")
        }
        return String(localized: "premium.touch.value.priceMonth \(month)")
    }

    // MARK: Touch 3, first open after day 14

    @ViewBuilder
    private var ended: some View {
        title("premium.touch.ended.title")
        let loads = String(localized: "premium.touch.loads \(appState.catalog.loads.count)")
        Text(String(localized: "premium.touch.ended.body \(loads)"))
            .font(.appBody)
            .foregroundStyle(Color.forestText)
            .fixedSize(horizontal: false, vertical: true)
        Text("premium.touch.ended.more")
            .font(.appBody)
            .foregroundStyle(Color.forestTextSecondary)
            .fixedSize(horizontal: false, vertical: true)
        if let month = appState.premium.displayPrice(for: .monthly) {
            Button(String(localized: "premium.touch.ended.back \(month)")) { purchase(.monthly) }
                .buttonStyle(GoldButtonStyle())
                .disabled(appState.premium.isPurchasing)
                .accessibilityIdentifier("truckorig.trial.ended.back")
        }
        Button("premium.touch.ended.stay") { dismiss() }
            .buttonStyle(.softSecondary)
    }

    // MARK: Helpers

    private func title(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.appTitle)
            .foregroundStyle(Color.forestText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var daysPhrase: String {
        let left = max(1, appState.premium.trialDaysLeft ?? 1)
        return String(localized: "premium.touch.days \(left)")
    }

    private func rpm(_ report: TrialValueReport) -> String {
        guard let value = report.rpm else { return "—" }
        return USMoneyFormat.rpmPerMile(value, system: appState.settings.measurementSystem)
    }

    private func purchase(_ option: PremiumPlan) {
        Task { await appState.premium.purchase(plan: option) }
    }
}
