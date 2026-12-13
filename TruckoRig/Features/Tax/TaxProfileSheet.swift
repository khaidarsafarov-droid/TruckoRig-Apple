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

/// Driver type, filing status and the quarterly-payment mode. Saved in the `tax_profile` table.
struct TaxProfileSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let inferred: Bool
    let current: DriverType
    /// The year on screen; the prior-year tax is stored under `taxYear - 1`.
    let taxYear: Int
    /// W-2 has no quarterly payments, so the section is hidden.
    let showsQuarterly: Bool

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
                            _ = appState.updateTaxSettings { settings in
                                var next = settings
                                next.driverType = type
                                return next
                            }
                        }
                    }
                    Text("tax.profile.filingStatus")
                        .font(.appHeadline)
                        .padding(.top, Spacing.standard)
                    ForEach(FilingStatus.allCases, id: \.self) { status in
                        option(selected: status == appState.taxSettings.filingStatus) {
                            Text(TaxProfileText.filing(status)).font(.appBodyMedium)
                        } action: {
                            _ = appState.updateTaxSettings { settings in
                                var next = settings
                                next.filingStatus = status
                                return next
                            }
                        }
                    }
                    if showsQuarterly {
                        quarterlySection
                    }
                }
                .padding(Spacing.standard)
            }
            .forestBackground()
            .navigationTitle("tax.profile.title")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDismissable()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("tax.profile.done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private var quarterlySection: some View {
        let settings = appState.taxSettings
        let prior = String(taxYear - 1)
        Text("tax.profile.quarterly")
            .font(.appHeadline)
            .padding(.top, Spacing.standard)
        ForEach(QuarterlyMode.allCases, id: \.self) { mode in
            option(selected: settings.quarterlyMode == mode) {
                Text(TaxPlanText.mode(mode)).font(.appBodyMedium)
            } action: {
                _ = appState.updateTaxSettings { current in
                    var next = current
                    next.quarterlyMode = mode
                    return next
                }
            }
        }
        PriorYearTaxField(
            label: "tax.profile.priorTax \(prior)",
            cents: settings.priorYearTax(for: taxYear)
        ) { cents in
            _ = appState.updateTaxSettings { current in
                current.settingPriorYear(
                    taxYear: taxYear, taxCents: cents, highAgi: current.priorYearHighAgi(for: taxYear)
                )
            }
        }
        Toggle(isOn: Binding(
            get: { settings.priorYearHighAgi(for: taxYear) },
            set: { flag in
                _ = appState.updateTaxSettings { current in
                    current.settingPriorYear(
                        taxYear: taxYear, taxCents: current.priorYearTax(for: taxYear), highAgi: flag
                    )
                }
            }
        )) {
            Text("tax.profile.highAgi \(prior)").font(.appBody)
        }
        .tint(Color.brandGold)
        .frame(minHeight: 48)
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
