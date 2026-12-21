import SwiftUI

/// Identifiers of the timeline rows and short-paywall bullets, in layout order.
struct PaywallRowIDKey: PreferenceKey {
    static var defaultValue: [String] = []
    static func reduce(value: inout [String], nextValue: () -> [String]) {
        value.append(contentsOf: nextValue())
    }
}

/// Headline on the locked pane. The paywall uses the same words.
enum PaywallHeadline {
    static func keyName(for entry: PaywallEntry) -> String {
        switch PaywallPresentation.forEntry(entry) {
        case .full:
            return "premium.full.headline"
        case .short:
            // The tapped tool's own line where it has one (GB-138 6.7).
            switch entry {
            case .telegram: return "premium.short.headline.telegram"
            case .tax: return "premium.short.headline.tax"
            case .scanner, .camera: return "premium.short.headline.scanner"
            case .map: return "premium.short.headline.map"
            case .smartFileImport: return "premium.short.headline.smartFileImport"
            case .general, .goal, .export, .analytics: return "premium.short.headline"
            }
        }
    }

    static func key(for entry: PaywallEntry) -> LocalizedStringKey {
        LocalizedStringKey(keyName(for: entry))
    }
}

extension PaywallBullet {
    var accessibilityID: String { "paywall.bullet.\(rawValue)" }

    var symbol: String {
        switch self {
        case .rate: return "dollarsign.circle"
        case .week: return "calendar"
        case .proof: return "camera"
        case .export: return "square.and.arrow.up"
        case .telegram: return "paperplane"
        case .tax: return "building.columns"
        }
    }

    var titleKeyName: String {
        switch self {
        case .rate: return "premium.bullet.rate"
        case .week: return "premium.bullet.week"
        case .proof: return "premium.bullet.proof"
        case .export: return "premium.bullet.export"
        case .telegram: return "premium.bullet.telegram"
        case .tax: return "premium.bullet.tax"
        }
    }

    var titleKey: LocalizedStringKey { LocalizedStringKey(titleKeyName) }
}

/// Four verified outcomes. The locked tool's line is first.
struct PaywallBulletList: View {
    var entry: PaywallEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(PaywallBullet.ordered(for: entry).enumerated()), id: \.element.rawValue) { index, bullet in
                if index > 0 {
                    Rectangle()
                        .fill(Color.forestSeparator)
                        .frame(height: 1)
                        .accessibilityHidden(true)
                }
                PaywallBulletRow(bullet: bullet)
            }
        }
    }
}

/// Today, the reminder day, and the day the plan starts. Hidden when the intro offer is not eligible.
struct PaywallTimelineView: View {
    var reminderDay: Int
    var endDay: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            step(
                id: "paywall.timeline.today",
                title: "premium.timeline.today",
                detail: "premium.timeline.today.body",
                last: false
            )
            step(
                id: "paywall.timeline.remind",
                title: "premium.timeline.day \(reminderDay)",
                detail: "premium.timeline.remind.body",
                last: false
            )
            step(
                id: "paywall.timeline.end",
                title: "premium.timeline.day \(endDay)",
                detail: "premium.timeline.end.body",
                last: true
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("paywall.timeline")
    }

    private func step(
        id: String,
        title: LocalizedStringKey,
        detail: LocalizedStringKey,
        last: Bool
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Circle()
                    .fill(Color.brandGold)
                    .frame(width: 12, height: 12)
                    .padding(.top, 4)
                if !last {
                    Rectangle()
                        .fill(Color.brandGold.opacity(0.45))
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(AppFont.font(.bold, size: 16, relativeTo: .headline))
                    .foregroundStyle(Color.forestText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.appCallout)
                    .foregroundStyle(Color.forestTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, last ? 0 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
        .preference(key: PaywallRowIDKey.self, value: [id])
    }
}

private struct PaywallBulletRow: View {
    var bullet: PaywallBullet

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PaywallFeatureIcon(symbol: bullet.symbol)
            Text(bullet.titleKey)
                .font(.appCallout)
                .foregroundStyle(Color.forestText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(bullet.titleKey))
        .accessibilityIdentifier(bullet.accessibilityID)
        .preference(key: PaywallRowIDKey.self, value: [bullet.accessibilityID])
    }
}

/// Gold mark on the card. Dark and OLED use a stronger champagne wash.
private struct PaywallFeatureIcon: View {
    var symbol: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.brandGold.opacity(colorScheme == .dark ? 0.28 : 0.18))
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(PaywallGold.icon)
        }
        .frame(width: 36, height: 36)
        .accessibilityHidden(true)
    }
}

private enum PaywallGold {
    static let icon = Color.adaptive(light: "86542A", dark: "D6BC85")
}
