import SwiftUI

/// Identifiers of the included rows and free chips, in layout order.
struct PaywallRowIDKey: PreferenceKey {
    static var defaultValue: [String] = []
    static func reduce(value: inout [String], nextValue: () -> [String]) {
        value.append(contentsOf: nextValue())
    }
}

/// Four grouped Premium outcomes (Gemini paywall review): fewer rows, each one a result the
/// driver pays for. The entry point's outcome moves to the top in a gold-edged card.
enum PaywallFeature: String, CaseIterable, Identifiable {
    case automation
    case insights
    case tax
    case exports

    var id: String { rawValue }

    var accessibilityID: String { "paywall.feature.\(rawValue)" }

    var symbol: String {
        switch self {
        case .automation: return "paperplane.fill"
        case .insights: return "chart.line.uptrend.xyaxis"
        case .tax: return "receipt"
        case .exports: return "square.and.arrow.down"
        }
    }

    // Literal keys: Tools/check_strings.py matches the catalog against literals in code.
    var titleKeyName: String {
        switch self {
        case .automation: return "premium.benefit.automation.title"
        case .insights: return "premium.benefit.insights.title"
        case .tax: return "premium.benefit.tax.title"
        case .exports: return "premium.benefit.exports.title"
        }
    }

    var benefitKeyName: String {
        switch self {
        case .automation: return "premium.benefit.automation.body"
        case .insights: return "premium.benefit.insights.body"
        case .tax: return "premium.benefit.tax.body"
        case .exports: return "premium.benefit.exports.body"
        }
    }

    var titleKey: LocalizedStringKey { LocalizedStringKey(titleKeyName) }
    var benefitKey: LocalizedStringKey { LocalizedStringKey(benefitKeyName) }

    /// The outcome that answers why the driver tapped a locked tool.
    static func focus(for entry: PaywallEntry) -> PaywallFeature? {
        switch entry {
        case .general, .openWeekEnd: return nil
        case .telegram, .scanner, .camera: return .automation
        case .map, .analytics: return .insights
        case .tax: return .tax
        case .export, .goal: return .exports
        }
    }

    /// Display order: the focused outcome first, then the rest in their usual order.
    static func ordered(for entry: PaywallEntry) -> [PaywallFeature] {
        guard let focus = focus(for: entry) else { return allCases }
        return [focus] + allCases.filter { $0 != focus }
    }
}

/// Headline under the gold pill. The general one is the review's «Окупается за один звонок брокеру».
enum PaywallHeadline {
    static func keyName(for entry: PaywallEntry) -> String {
        switch entry {
        case .general: return "premium.headline.general"
        case .telegram: return "premium.headline.telegram"
        case .map: return "premium.headline.map"
        case .analytics: return "premium.headline.analytics"
        case .tax: return "premium.headline.tax"
        case .scanner: return "premium.headline.scanner"
        case .camera: return "premium.headline.camera"
        case .export: return "premium.headline.export"
        case .goal: return "premium.headline.goal"
        case .openWeekEnd: return "premium.headline.openWeekEnd"
        }
    }

    static func key(for entry: PaywallEntry) -> LocalizedStringKey {
        LocalizedStringKey(keyName(for: entry))
    }
}

/// Journal tools that stay free forever. Shown as chips under the paid outcomes.
enum PaywallFreeTool: String, CaseIterable, Identifiable {
    case loads
    case diesel
    case pay
    case photos
    case goal
    case weekSummary
    case backup

    var id: String { rawValue }

    var accessibilityID: String { "paywall.free.\(rawValue)" }

    var titleKeyName: String {
        switch self {
        case .loads: return "premium.free.loads"
        case .diesel: return "premium.free.diesel"
        case .pay: return "premium.free.pay"
        case .photos: return "premium.free.photos"
        case .goal: return "premium.free.goal"
        case .weekSummary: return "premium.free.weekSummary"
        case .backup: return "premium.free.backup"
        }
    }

    var titleKey: LocalizedStringKey { LocalizedStringKey(titleKeyName) }
}

/// "What's included" list and the free-forever chips.
struct PaywallIncludedSection: View {
    var entry: PaywallEntry = .general

    var body: some View {
        let ordered = PaywallFeature.ordered(for: entry)
        let focus = PaywallFeature.focus(for: entry)
        VStack(alignment: .leading, spacing: 12) {
            Text("premium.included.title")
                .font(AppFont.font(.bold, size: 18, relativeTo: .title3))
                .foregroundStyle(Color.forestText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("paywall.included")
                .preference(key: PaywallRowIDKey.self, value: ["paywall.included"])
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(ordered.enumerated()), id: \.element.id) { index, feature in
                    if feature == focus {
                        PaywallFeatureRow(feature: feature)
                            .padding(.horizontal, 12)
                            .background(
                                Color.brandGold.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                                    .stroke(Color.brandGold, lineWidth: 1.5)
                            )
                            .padding(.bottom, 8)
                            .accessibilityAddTraits(.isSelected)
                    } else {
                        if index > 0 && ordered[index - 1] != focus {
                            Rectangle()
                                .fill(Color.forestSeparator)
                                .frame(height: 1)
                                .accessibilityHidden(true)
                        }
                        PaywallFeatureRow(feature: feature)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("premium.free.title")
                    .font(AppFont.font(.semibold, size: 14, relativeTo: .subheadline))
                    .foregroundStyle(Color.forestTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("paywall.free.title")
                    .preference(key: PaywallRowIDKey.self, value: ["paywall.free.title"])
                PaywallChipFlow(spacing: 8) {
                    ForEach(PaywallFreeTool.allCases) { tool in
                        PaywallFreeChip(tool: tool)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct PaywallFeatureRow: View {
    var feature: PaywallFeature

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PaywallFeatureIcon(symbol: feature.symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(feature.titleKey)
                    .font(AppFont.font(.bold, size: 16, relativeTo: .headline))
                    .foregroundStyle(Color.forestText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(feature.benefitKey)
                    .font(.appCallout)
                    .foregroundStyle(Color.forestTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(feature.titleKey) + Text(verbatim: ". ") + Text(feature.benefitKey))
        .accessibilityIdentifier(feature.accessibilityID)
        .preference(key: PaywallRowIDKey.self, value: [feature.accessibilityID])
    }
}

private struct PaywallFreeChip: View {
    var tool: PaywallFreeTool

    var body: some View {
        Text(tool.titleKey)
            .font(AppFont.font(.semibold, size: 14, relativeTo: .subheadline))
            .foregroundStyle(Color.forestSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.forestSurfaceMuted, in: Capsule())
            .accessibilityIdentifier(tool.accessibilityID)
            .preference(key: PaywallRowIDKey.self, value: [tool.accessibilityID])
    }
}

/// Gold mark. The circle is `#C8A867` at 18% on the light card. Dark and OLED use a
/// slightly stronger champagne wash so the same icon still reads on black.
private struct PaywallFeatureIcon: View {
    var symbol: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.brandGold.opacity(colorScheme == .dark ? 0.28 : 0.18))
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(PaywallGold.icon)
        }
        .frame(width: 40, height: 40)
        .accessibilityHidden(true)
    }
}

/// Icon on the gold wash. Darker gold on the light card, champagne on dark and OLED.
private enum PaywallGold {
    static let icon = Color.adaptive(light: "86542A", dark: "D6BC85")
}

/// Chips wrap onto the next line on a narrow phone and at accessibility text sizes.
private struct PaywallChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? idealWidth(subviews)
        let rows = pack(subviews, width: width)
        return CGSize(width: proposal.width ?? width, height: rowsHeight(rows))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = pack(subviews, width: bounds.width)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX
            let rowHeight = row.map(\.height).max() ?? 0
            for item in row {
                item.subview.place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: item.width, height: item.height)
                )
                x += item.width + spacing
            }
            y += rowHeight + spacing
        }
    }

    private struct Item {
        var subview: LayoutSubview
        var width: CGFloat
        var height: CGFloat
    }

    private func idealWidth(_ subviews: Subviews) -> CGFloat {
        let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        let gaps = spacing * CGFloat(max(subviews.count - 1, 0))
        return widths.reduce(0, +) + gaps
    }

    private func pack(_ subviews: Subviews, width: CGFloat) -> [[Item]] {
        let limit = width.isFinite ? max(width, 1) : .greatestFiniteMagnitude
        var rows: [[Item]] = []
        var row: [Item] = []
        var used: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > limit {
                size = subview.sizeThatFits(ProposedViewSize(width: limit, height: nil))
                size.width = min(max(size.width, 1), limit)
            }
            let gap: CGFloat = row.isEmpty ? 0 : spacing
            if !row.isEmpty, used + gap + size.width > limit + 0.5 {
                rows.append(row)
                row = []
                used = 0
            }
            let placedGap: CGFloat = row.isEmpty ? 0 : spacing
            row.append(Item(subview: subview, width: size.width, height: size.height))
            used += placedGap + size.width
        }
        if !row.isEmpty { rows.append(row) }
        return rows
    }

    private func rowsHeight(_ rows: [[Item]]) -> CGFloat {
        guard !rows.isEmpty else { return 0 }
        let content = rows.reduce(CGFloat(0)) { partial, row in
            partial + (row.map(\.height).max() ?? 0)
        }
        return content + spacing * CGFloat(rows.count - 1)
    }
}
