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
    @State private var pickedPlan: PremiumPlan?
    @State private var isFinishing = false
    @State private var saveError: String?
    @FocusState private var focus: String?

    private var canContinueName: Bool {
        // GB-138 3.6: first OR last name is enough, the same rule as Android DisplayNameRules.isPresent.
        !givenName.trimmed.isEmpty || !familyName.trimmed.isEmpty
    }

    var body: some View {
        NavigationStack {
            KeyboardAvoidingScroll(focus: $focus) {
                VStack(alignment: .leading, spacing: Spacing.section) {
                    if step == 0 {
                        nameStep
                    } else {
                        // The Premium step sells every paid tool, so the Telegram pitch waits for the bot steps (t740u).
                        if telegramWizardStep != .pair && telegramWizardStep != .premium {
                            Text("onboard.telegram.subtitle")
                                .font(.appBody)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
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
            // Every paid tool, not only the Telegram bot (t740u).
            PaywallBulletList(entry: .general)
                .accessibilityIdentifier("qa.onboard.premium.features")
            premiumPlans
            SoftButton(title: "onboard.telegram.premiumOpen") { showPaywall = true }
            // Real secondary button: full width, 44 pt+ tall, readable contrast (t739u).
            SoftButton(title: "onboard.telegram.later", role: .secondary) { finish(name: enteredName) }
                .accessibilityIdentifier("qa.onboard.premium.later")
            Text("onboard.telegram.skipHint")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
        .sheet(isPresented: $showPaywall) {
            PremiumPaywallSheet(entry: .general, initialPlan: onboardingPlan, onClose: { showPaywall = false })
        }
    }

    /// Year and month cards as on Android's Premium step, or Retry when StoreKit sent no price.
    @ViewBuilder private var premiumPlans: some View {
        let premium = appState.premium
        if premium.displayPrice == nil, premium.didRefresh {
            Text("settings.premium.priceError")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
            SoftButton(title: "settings.premium.retry", role: .secondary) {
                Task { await premium.refresh() }
            }
            .accessibilityIdentifier("qa.onboard.premium.retry")
        } else {
            if let annual = premium.annualDisplayPrice {
                PaywallPlanCard(
                    title: "premium.plan.annual",
                    price: "premium.plan.perYear \(annual)",
                    equivalent: premium.annualPerMonthDisplayPrice.map { "premium.plan.perMonth \($0)" },
                    badge: premium.annualSavingsPercent.map { "premium.plan.save \($0)" },
                    selected: onboardingPlan == .annual,
                    identifier: "qa.onboard.plan.annual"
                ) { pickedPlan = .annual }
            }
            PaywallPlanCard(
                title: "premium.plan.monthly",
                price: premium.displayPrice.map { "premium.plan.perMonth \($0)" },
                equivalent: nil,
                badge: nil,
                selected: onboardingPlan == .monthly,
                identifier: "qa.onboard.plan.monthly"
            ) { pickedPlan = .monthly }
        }
    }

    /// The year is preselected when StoreKit offers it, like the paywall.
    private var onboardingPlan: PremiumPlan {
        let offersAnnual = appState.premium.annualDisplayPrice != nil
        if let pickedPlan, pickedPlan == .monthly || offersAnnual { return pickedPlan }
        return offersAnnual ? .annual : .monthly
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
                } else {
                    // GB-138 3.11: offline or no bot name yet; say so instead of a missing button.
                    Text("onboard.telegram.offline")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestWarning)
                    SoftButton(title: "settings.premium.retry", role: .secondary) {
                        Task { await appState.telegram.refreshUsername() }
                    }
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
            HStack(spacing: Spacing.standard) {
                // GB-138 3.11: paste the BotFather token in one tap.
                PasteButton(payloadType: String.self) { strings in
                    guard let pasted = strings.first?.trimmed, !pasted.isEmpty else { return }
                    Task { @MainActor in token = pasted }
                }
                .tint(Color.brandGold)
                .buttonBorderShape(.capsule)
                .labelStyle(.titleAndIcon)
                Button(revealed ? "settings.telegram.hide" : "settings.telegram.show") { revealed.toggle() }
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.forestPrimary)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestError)
            }
            if appState.telegram.busy { ProgressView("settings.telegram.checking") }
            SoftButton(title: "onboard.telegram.save") {
                Task { await saveToken() }
            }
            .disabled(appState.telegram.busy || token.trimmed.isEmpty)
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
        if step == 0 { return "onboard.title" }
        return telegramWizardStep == .premium ? "premium.title" : "onboard.telegram.title"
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
