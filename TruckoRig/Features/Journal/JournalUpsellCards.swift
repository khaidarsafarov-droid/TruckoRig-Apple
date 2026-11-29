import SwiftUI

/// Soft Premium moments on the journal (Gemini Premium review §5). At most one shows, each once
/// per its period, with `UpsellPolicy.minimumGap` between any two.
enum JournalUpsell: Equatable {
    /// Last afternoon of the trucking week, free version.
    case weekClose(gross: Double, weekKey: String)
    /// Day 25 of the free month: what the month already did.
    case trialValue(TrialValueSummary, purchaseID: String)
}

/// Week totals on the closing day, with a calm link to analytics.
struct WeekCloseUpsellCard: View {
    var gross: Double
    var onOpen: () -> Void
    var onClose: () -> Void

    var body: some View {
        UpsellCardChrome(onClose: onClose) {
            Text("premium.upsell.weekClose.title \(USMoneyFormat.currency(gross))")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
                .fixedSize(horizontal: false, vertical: true)
            Text("premium.upsell.weekClose.body")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("premium.upsell.weekClose.action", action: onOpen)
                .buttonStyle(.softPrimary)
        }
        .accessibilityIdentifier("truckorig.premium.upsell.weekClose")
    }
}

/// Day 25 of the free month. Numbers come from the journal; the renewal price is StoreKit's.
struct TrialValueCard: View {
    var summary: TrialValueSummary
    var onManage: () -> Void
    var onClose: () -> Void

    var body: some View {
        UpsellCardChrome(onClose: onClose) {
            Text("premium.upsell.trialValue.title")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            let gross = USMoneyFormat.currency(summary.gross)
            Text("premium.upsell.trialValue.body \(summary.loads) \(gross) \(summary.dieselReceipts)")
                .font(.appBody)
                .foregroundStyle(Color.forestText)
                .fixedSize(horizontal: false, vertical: true)
            Text("premium.upsell.trialValue.renews")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("settings.premium.manage", action: onManage)
                .font(.appCaptionMedium)
        }
        .accessibilityIdentifier("truckorig.premium.upsell.trialValue")
    }
}

/// Gold-edged card with a 44 pt close button.
struct UpsellCardChrome<Content: View>: View {
    var onClose: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestTextSecondary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(Text("premium.close"))
        }
        .padding(.leading, Spacing.standard)
        .padding(.vertical, Spacing.tight)
        .padding(.trailing, 4)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                .stroke(Color.brandGold.opacity(0.6), lineWidth: 1)
        )
    }
}

/// Subtle line while every Premium feature is open in the first week: «Premium открыт ещё N дней».
struct OpenWeekHint: View {
    let days: Int
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Color.brandGold)
                    .accessibilityHidden(true)
                Text(String(localized: "premium.openWeek.hint \(days)"))
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.forestTextSecondary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.forestTextSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule().strokeBorder(Color.brandGold.opacity(0.45), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("truckorig.premium.openWeekHint")
    }
}
