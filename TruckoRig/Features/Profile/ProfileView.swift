import SwiftUI

/// Driver name and lifetime totals. Settings and load tools live in the journal menu.
/// Screens Profile pushes onto its navigation stack.
enum ProfileRoute: Hashable {
    /// Backup row: straight to Data & backups, not the Settings root (GB-138 4.13).
    case backup
}

struct ProfileView: View {

    @Environment(AppState.self) private var appState

    @State private var isEditing = false
    @State private var showPaywall = false

    private var profile: DriverProfile? { appState.catalog.profile }
    private var totals: LifetimeTotals {
        LifetimeTotals.make(loads: appState.catalog.loads.map(\.summary))
    }

    private var displayName: String {
        profile?.name?.nonEmpty ?? String(localized: "auth.localDriver")
    }

    var body: some View {
        List {
            Section {
                headerRow
                if totals.loads == 0 {
                    Button {
                        appState.selectedTab = .journal
                        appState.pendingPresentation = .addLoad
                    } label: {
                        Label("profile.addLoad", systemImage: "plus")
                            .font(.appBodyMedium)
                            .foregroundStyle(Color.brandGold)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .accessibilityIdentifier("qa.profile.addLoad")
                }
            }
            .listRowBackground(Color.forestCard)

            Section("profile.totals") {
                LabeledContent("profile.loads", value: USMoneyFormat.number(Double(totals.loads)))
                LabeledContent(
                    appState.settings.measurementSystem == .kilometers ? "profile.miles.km" : "profile.miles",
                    value: USMoneyFormat.number(
                        MeasurementUnits.displayDistance(totals.miles, system: appState.settings.measurementSystem)
                    )
                )
            }
            .listRowBackground(Color.forestCard)

            Section("profile.account") {
                // Active: App Store subscription management (GB-138 4.12); otherwise the paywall.
                Button {
                    if appState.premium.subscriptionActive {
                        Task { await appState.premium.manage() }
                    } else {
                        showPaywall = true
                    }
                } label: {
                    LabeledContent("premium.title", value: premiumStatus)
                }
                .accessibilityIdentifier(premiumIdentifier)
                NavigationLink(value: ProfileRoute.backup) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("profile.backup")
                        Text(backupStatus)
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                .accessibilityIdentifier("qa.profile.backup")
            }
            .listRowBackground(Color.forestCard)

        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .forestBackground()
        .navigationTitle("tab.profile")
        // The destination is registered on the stack root (`profileRouteDestinations`), not here.
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("action.edit") { isEditing = true }
            }
        }
        .sheet(isPresented: $isEditing) {
            ProfileEditorView(profile: profile)
        }
        .sheet(isPresented: $showPaywall) {
            PremiumPaywallSheet(entry: .general, onClose: { showPaywall = false })
        }
    }

    private var premiumStatus: String {
        if appState.premium.subscriptionActive {
            return String(localized: "profile.premium.active")
        }
        return String(localized: "profile.premium.inactive")
    }

    /// Stable id for the billing UI test. VoiceOver still speaks the localized status.
    private var premiumIdentifier: String {
        appState.premium.subscriptionActive ? "profile.premium.active" : "profile.premium.inactive"
    }

    private var backupStatus: String {
        let icloud = appState.icloud
        switch icloud.availability {
        case .available:
            if icloud.lastSyncAt > 0 {
                let date = ICloudCopyPresentation.dateText(icloud.lastSyncAt)
                return String(localized: "settings.icloud.lastSync \(date)")
            }
            return String(localized: "profile.backup.subtitle")
        case .signedOut:
            return String(localized: "settings.icloud.unavailable")
        case .containerMissing:
            return String(localized: "settings.icloud.container")
        case .unknown:
            return String(localized: "settings.icloud.checking")
        }
    }

    private var headerRow: some View {
        HStack(spacing: Spacing.standard) {
            Text(displayName.initials.nonEmpty ?? "TR")
                .font(.appTitle)
                .foregroundStyle(Color.forestOnPrimary)
                .frame(width: 60, height: 60)
                .background(Color.forestPrimary, in: Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text(displayName)
                    .font(.appHeadline)
                if totals.loads == 0 {
                    Text("profile.empty.title")
                        .font(.appBodyMedium)
                    Text("profile.empty.hint")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                } else {
                    Text(String(localized: "profile.lifetime"))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                    Text(Formatters.money(totals.income))
                        .font(.appNumber)
                    Text(String(localized: "profile.rpm \(rpmText)"))
                        .font(.appCaptionMedium)
                        .foregroundStyle(rpmColor)
                }
                Text(appState.premium.subscriptionActive ? "profile.premium.tag" : "profile.free")
                    .font(.appCaptionMedium)
                    .foregroundStyle(premiumInk)
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }

    private var rpmText: String {
        USMoneyFormat.rpmPerMile(totals.rpm, system: appState.settings.measurementSystem)
    }

    private var premiumInk: Color {
        appState.premium.subscriptionActive ? Color.brandGoldInk : Color.forestTextSecondary
    }

    private var rpmColor: Color {
        switch RPMCalculator.band(for: totals.rpm, thresholds: appState.settings.rpmThresholds) {
        case .good: return .forestSuccess
        case .acceptable: return .forestWarning
        case .low: return .forestError
        case .unknown: return .forestTextSecondary
        }
    }
}

/// Edits the single profile row for this account.
struct ProfileEditorView: View {

    let profile: DriverProfile?

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var givenName: String
    @State private var familyName: String

    init(profile: DriverProfile?) {
        self.profile = profile
        let parts = profile?.givenAndFamilyName ?? (given: "", family: "")
        _givenName = State(initialValue: parts.given)
        _familyName = State(initialValue: parts.family)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("profile.driver") {
                    SoftTextField(
                        title: "onboard.givenName",
                        text: $givenName,
                        autocapitalization: .words,
                        fieldID: "qa.profile.given"
                    )
                    SoftTextField(
                        title: "onboard.familyName",
                        text: $familyName,
                        autocapitalization: .words,
                        fieldID: "qa.profile.family"
                    )
                    if !ProfileInputRules.nameIsValid(given: givenName, family: familyName) {
                        fieldError("onboard.nameRequired")
                    }
                }
            }
            .navigationTitle("profile.edit")
            .navigationBarTitleDisplayMode(.inline)
            .settingsPageChrome()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                        .disabled(!canSave)
                        .accessibilityIdentifier("qa.profile.save")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
        }
    }

    /// Soft check shared with Android: a name is required.
    /// Truck details are no longer edited here; stored truck fields are kept as they are.
    private var canSave: Bool {
        ProfileInputRules.nameIsValid(given: givenName, family: familyName)
    }

    private func fieldError(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.appCaption)
            .foregroundStyle(Color.forestError)
    }

    private func save() {
        guard canSave else { return }
        let target = profile ?? DriverProfile(
            preferredLanguage: appState.settings.language,
            weeklyGoal: appState.settings.weeklyGoal
        )

        target.name = DriverProfile.fullName(given: givenName, family: familyName)
        target.weeklyGoal = appState.settings.weeklyGoal

        appState.saveProfile(target)
        dismiss()
    }
}
