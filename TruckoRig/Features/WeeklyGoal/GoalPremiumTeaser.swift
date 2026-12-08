import SwiftUI

/// Free-plan view of the Goal planning tools (Android #577): the real day plan under a blur with
/// one calm card on top. It never opens anything by itself; the paywall shows only on a tap.
/// During the subscription or the 14-day in-app trial the caller shows the tools instead.
struct GoalPremiumTeaser<Content: View>: View {
    let onOpen: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Color.clear.frame(minHeight: 220)
            content
                .blur(radius: 10)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            VStack(spacing: Spacing.tight) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(Color.brandGoldInk)
                    .accessibilityHidden(true)
                Text("goal.premium.title")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                    .multilineTextAlignment(.center)
                Text("goal.premium.body")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("goal.premium.open", action: onOpen)
                    .buttonStyle(GoldButtonStyle())
                    .accessibilityIdentifier("truckorig.goal.premium.open")
                Text("goal.premium.freeNote")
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
            .padding(Spacing.standard)
        }
    }
}
