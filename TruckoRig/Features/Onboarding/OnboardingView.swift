import SwiftUI

/// First launch: first and last name, then the optional Telegram bot wizard
/// (Premium note → BotFather key → link the chat), as on Android.
struct OnboardingView: View {

    @Environment(AppState.self) private var appState
    @Environment(\.openURL) private var openURL
    // Scene storage: iOS may end the app while the driver is in Telegram/BotFather; the name and the
    // wizard step come back instead of starting over (GB-138 3.3).
    @SceneStorage("OnboardDraftStep") private var step = 0
    @SceneStorage("OnboardDraftGivenName") private var givenName = ""
    @SceneStorage("OnboardDraftFamilyName") private var familyName = ""
    @State private var token = ""
    @State private var revealed = false
    @State private var errorMessage: String?
    @State private var tokenSaved = false
    @State private var showPaywall = false
    @State private var isFinishing = false
    @State private var saveError: String?
    @FocusState private var focus: String?

    private var canContinueName: Bool {
        !givenName.trimmed.isEmpty && !familyName.trimmed.isEmpty
    }

    var body: some View {
        NavigationStack {
            KeyboardAvoidingScroll(focus: $focus) {
                VStack(alignment: .leading, spacing: Spacing.section) {
                    if step == 0 {
                        nameStep
                    } else {
                        Text("onboard.telegram.subtitle")
                            .font(.appBody)
                            .foregroundStyle(Color.forestTextSecondary)
                        switch telegramWizardStep {
                        case .premium: premiumStep
                        case .token: telegramStep
                        case .pair: pairStep
                        }
                    }
                }
                .padding(Spacing.section)
                .padReadable(maxWidth: 560)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .forestBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
            .onChange(of: step) { _, _ in
                focus = nil
                KeyboardDismissal.resign()
            }
            .overlay {
                if isFinishing {
                    ProgressView()
                        .controlSize(.large)
                        .tint(Color.brandGold)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.forestBackground.opacity(0.72))
                }
            }
            .allowsHitTesting(!isFinishing)
            .alert(
                "error.title",
                isPresented: .isPresented($saveError),
                actions: {
                    Button("action.ok") {}
                    // Never a dead end on step 1 when the profile cannot be written (GB-138 3.2).
                    Button("onboard.enterWithoutName") { completeOnboarding() }
                },
                message: { Text(saveError ?? "") }
            )
        }
    }

    private var focusBinding: Binding<String?> {
        Binding(get: { focus }, set: { focus = $0 })
    }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: Spacing.standard) {
            Text("onboard.nameHint")
                .font(.appBody)
                .foregroundStyle(Color.forestTextSecondary)
            SoftTextField(
                title: "onboard.givenName",
                text: $givenName,
                autocapitalization: .words,
                fieldID: "qa.onboard.given"
            )
                .keyboardFocus(KeyboardField.givenName, in: focusBinding)
            SoftTextField(
                title: "onboard.familyName",
                text: $familyName,
                autocapitalization: .words,
                fieldID: "qa.onboard.family"
            )
                .keyboardFocus(KeyboardField.familyName, in: focusBinding)
            if let errorMessage {
                Text(errorMessage)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestError)
            }
            SoftButton(title: "onboard.continue") {
                guard canContinueName else {
                    errorMessage = String(localized: "onboard.nameRequired")
                    return
                }
                errorMessage = nil
                step = 1
                saveNameNow()
            }
            Button("onboard.skip") { finish(name: nil) }
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestTextSecondary)
        }
    }

    private var telegramWizardStep: TelegramOnboardingStep {
        // A key already in the Keychain skips the BotFather step after a relaunch (GB-138 3.3).
        TelegramOnboardingFlow.step(
            premiumUnlocked: appState.premium.isActive,
            tokenSaved: tokenSaved || appState.telegram.hasToken
        )
    }

    /// Telegram import is Premium: say so before asking for a BotFather key (Android PREMIUM step).
    private var premiumStep: some View {
        VStack(alignment: .leading, spacing: Spacing.standard) {
            Text("onboard.telegram.premiumTitle")
                .font(.appHeadline)
                .foregroundStyle(Color.forestAccent)
            Text("onboard.telegram.premiumBody")
                .font(.appBody)
                .foregroundStyle(Color.forestText)
            let note = TelegramOnboardingFlow.priceNote(
                displayPrice: appState.premium.displayPrice,
                includesFreeTrial: appState.premium.includesFreeMonth,
                trialDays: appState.premium.trialLength(for: .monthly).days
            )
            Group {
                switch note {
                case .trial(let days, let price):
                    Text("onboard.telegram.premiumTrial \(days) \(price)")
                case .price(let price):
                    Text("onboard.telegram.premiumPrice \(price)")
                case .trialNoPrice:
                    Text("premium.disclosure.trial.noPrice")
                case .paidNoPrice:
                    Text("premium.disclosure.paid.noPrice")
                }
            }
            .font(.appCaption)
            .foregroundStyle(Color.forestTextSecondary)
            .fixedSize(horizontal: false, vertical: true)
            if let annual = appState.premium.annualDisplayPrice {
                Text("premium.plan.perYear \(annual)")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            SoftButton(title: "onboard.telegram.premiumOpen") { showPaywall = true }
            Button("onboard.telegram.later") { finish(name: enteredName) }
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestTextSecondary)
            Text("onboard.telegram.skipHint")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
        .sheet(isPresented: $showPaywall) {
            PremiumPaywallSheet(entry: .general, onClose: { showPaywall = false })
        }
    }

    /// Key saved: the chat still has to be linked with Start before loads arrive (Android PAIR step).
    @ViewBuilder private var pairStep: some View {
        let telegram = appState.telegram
        VStack(alignment: .leading, spacing: Spacing.standard) {
            if telegram.paired {
                Text("onboard.telegram.pairedDone")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestSuccess)
                Text("onboard.telegram.pairedDelay")
                    .font(.appBody)
                    .foregroundStyle(Color.forestTextSecondary)
                SoftButton(title: "onboard.telegram.done") { finish(name: enteredName) }
            } else {
                Text("onboard.telegram.pairTitle")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                Text("onboard.telegram.pairBody")
                    .font(.appBody)
                    .foregroundStyle(Color.forestTextSecondary)
                Text("settings.telegram.pairHint \(telegram.pairingCode)")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                if let url = telegram.openBotURL() {
                    SoftButton(title: "onboard.telegram.openBotStart") { openURL(url) }
                }
                Button("onboard.telegram.pairLater") { finish(name: enteredName) }
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
        .task(id: telegram.paired) {
            // The engine stores the chat on /start; re-read it while this step is open.
            while !Task.isCancelled && !appState.telegram.paired {
                try? await Task.sleep(for: .seconds(3))
                appState.telegram.refresh()
            }
        }
    }

    private var telegramStep: some View {
        VStack(alignment: .leading, spacing: Spacing.standard) {
            Text("onboard.telegram.steps")
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestText)
            Text("onboard.telegram.step1")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Text("onboard.telegram.step2")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Text("onboard.telegram.step3")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Text("onboard.telegram.step4")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Button("onboard.telegram.botfather") { TelegramLinks.openBotFather() }
                .font(.appBodyMedium)
                .foregroundStyle(Color.forestPrimary)
            SoftTextField(
                title: "settings.telegram.tokenLabel",
                text: $token,
                placeholder: "settings.telegram.placeholder",
                isSecure: !revealed,
                autocapitalization: .never
            )
            .keyboardFocus(KeyboardField.telegramToken, in: focusBinding)
            Button(revealed ? "settings.telegram.hide" : "settings.telegram.show") { revealed.toggle() }
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestPrimary)
            if let errorMessage {
                Text(errorMessage)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestError)
            }
            if appState.telegram.busy { ProgressView("settings.telegram.checking") }
            SoftButton(title: "onboard.telegram.save") {
                Task { await saveToken() }
            }
            .disabled(appState.telegram.busy)
            Button("onboard.telegram.skip") { finish(name: enteredName) }
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestTextSecondary)
                .disabled(appState.telegram.busy)
            Text("onboard.telegram.skipHint")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
    }

    private var title: LocalizedStringKey {
        step == 0 ? "onboard.title" : "onboard.telegram.title"
    }

    private var enteredName: String? {
        let name = [givenName.trimmed, familyName.trimmed].filter { !$0.isEmpty }.joined(separator: " ")
        return name.nonEmpty
    }

    private func saveToken() async {
        if let error = await appState.telegram.saveToken(token) {
            errorMessage = error
            return
        }
        errorMessage = nil
        tokenSaved = true
    }

    /// Leaves onboarding and clears the restored draft so a later reset starts at the name step.
    private func completeOnboarding() {
        step = 0
        givenName = ""
        familyName = ""
        appState.settings.onboardingComplete = true
    }

    /// Writes the name as soon as the name step is left, like Android, so it survives the trip to
    /// Telegram. A failure here is retried by finish(name:) (GB-138 3.3).
    private func saveNameNow() {
        guard let name = enteredName else { return }
        let profile = appState.catalog.profile ?? DriverProfile(
            preferredLanguage: appState.settings.language,
            weeklyGoal: appState.settings.weeklyGoal
        )
        profile.name = name
        Task { _ = await appState.saveProfileOffMain(profile) }
    }

    private func finish(name: String?) {
        guard !isFinishing else { return }
        isFinishing = true
        let profile = appState.catalog.profile ?? DriverProfile(
            preferredLanguage: appState.settings.language,
            weeklyGoal: appState.settings.weeklyGoal
        )
        if let name {
            profile.name = name
        }
        Task {
            let saved = await appState.saveProfileOffMain(profile)
            if saved || name == nil {
                // Skip still enters the journal when the empty profile cannot be written,
                // so the driver can reach Settings and the store banner.
                completeOnboarding()
            } else {
                saveError = String(localized: "onboard.saveFailed")
            }
            isFinishing = false
        }
    }
}
