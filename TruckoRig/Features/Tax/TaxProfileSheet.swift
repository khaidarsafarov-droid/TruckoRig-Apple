import SwiftUI

/// Localized labels for the tax profile (Android `TaxProfileUi`).
enum TaxProfileText {
    static func short(_ type: DriverType) -> String {
        switch type {
        case .ownerOperatorLeased: return String(localized: "tax.driver.leased.short")
        case .ownerOperatorAuthority: return String(localized: "tax.driver.authority.short")
        case .companyW2: return String(localized: "tax.driver.w2.short")
        }
    }

    static func title(_ type: DriverType) -> LocalizedStringKey {
        switch type {
        case .ownerOperatorLeased: return "tax.driver.leased"
        case .ownerOperatorAuthority: return "tax.driver.authority"
        case .companyW2: return "tax.driver.w2"
        }
    }

    static func hint(_ type: DriverType) -> LocalizedStringKey {
        switch type {
        case .ownerOperatorLeased: return "tax.driver.leased.hint"
        case .ownerOperatorAuthority: return "tax.driver.authority.hint"
        case .companyW2: return "tax.driver.w2.hint"
        }
    }

    static func filing(_ status: FilingStatus) -> String {
        switch status {
        case .single: return String(localized: "tax.filing.single")
        case .marriedJoint: return String(localized: "tax.filing.mfj")
        case .headOfHousehold: return String(localized: "tax.filing.hoh")
        }
    }
}

/// Driver type and filing status, one tap each. Saved per account in `AppSettings`.
struct TaxProfileSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let inferred: Bool
    let current: DriverType

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text("tax.profile.driverType").font(.appHeadline)
                    if inferred {
                        Text("tax.profile.inferred")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    ForEach(DriverType.allCases, id: \.self) { type in
                        option(selected: type == current) {
                            Text(TaxProfileText.title(type)).font(.appBodyMedium)
                            Text(TaxProfileText.hint(type))
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        } action: {
                            appState.settings.taxDriverType = type
                        }
                    }
                    Text("tax.profile.filingStatus")
                        .font(.appHeadline)
                        .padding(.top, Spacing.standard)
                    ForEach(FilingStatus.allCases, id: \.self) { status in
                        option(selected: status == appState.settings.taxFilingStatus) {
                            Text(TaxProfileText.filing(status)).font(.appBodyMedium)
                        } action: {
                            appState.settings.taxFilingStatus = status
                        }
                    }
                }
                .padding(Spacing.standard)
            }
            .forestBackground()
            .navigationTitle("tax.profile.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("tax.profile.done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func option<Content: View>(
        selected: Bool,
        @ViewBuilder label: () -> Content,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: Spacing.tight) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? Color.brandGold : Color.forestTextSecondary)
                VStack(alignment: .leading, spacing: 2) { label() }
                    .foregroundStyle(Color.forestText)
                Spacer()
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
