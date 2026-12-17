import SwiftUI
import UIKit

/// Telegram bot block on Settings. The token is entered in a sheet and kept in the Keychain.
struct TelegramSettingsSection: View {
    @Binding var showTokenDialog: Bool
    @Binding var showPaywall: Bool

    @Environment(AppState.self) private var appState

    var body: some View {
        let telegram = appState.telegram
        Section("settings.telegram.title") {
            if !appState.link.isOnline {
                Text("settings.sync.offline")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestError)
            }
            Text("settings.telegram.desc")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            let state = TelegramBotStatus.resolve(
                premium: appState.premium.isActive,
                hasToken: telegram.hasToken,
                keyRejected: telegram.keyRejected,
                online: appState.link.isOnline,
                paired: telegram.paired
            )
            HStack(spacing: 8) {
                Circle()
                    .fill(state.isProblem ? Color.forestTextSecondary : Color.forestPrimary)
                    .frame(width: 8, height: 8)
                Text(LocalizedStringKey(state.titleKey))
                    .font(.appCaption)
                    .foregroundStyle(state.isProblem ? Color.forestTextSecondary : Color.forestPrimary)
                    .accessibilityIdentifier("qa.telegram.state")
            }
            if !appState.premium.isActive {
                Text("premium.locked.telegram")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                Button("premium.subscribe") { showPaywall = true }
            } else {
                if telegram.hasToken {
                    if let last = telegram.lastCheckAt {
                        let time = last.formatted(
                            Date.FormatStyle(date: .omitted, time: .shortened).locale(AppLocale.locale)
                        )
                        Text("settings.telegram.lastCheck \(time)")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    } else {
                        Text("settings.telegram.lastCheckNever")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                Text(telegram.hasToken ? "settings.telegram.configured" : "settings.telegram.missing")
                    .font(.appCaption)
                    .foregroundStyle(telegram.hasToken ? Color.forestPrimary : Color.forestTextSecondary)
                if telegram.hasToken {
                    Button("settings.telegram.test") { Task { await telegram.testToken() } }
                        .disabled(telegram.busy)
                    Button("settings.telegram.change") { showTokenDialog = true }
                        .disabled(telegram.busy)
                    if telegram.paired {
                        Text("settings.telegram.paired")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestPrimary)
                        Button("settings.telegram.unpair") { telegram.unpair() }
                    } else {
                        Text("settings.telegram.pairHint \(telegram.pairingCode)")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                        if telegram.username != nil {
                            Button("settings.telegram.openBot") { open(telegram.openBotURL()) }
                        }
                    }
                } else {
                    Button("settings.telegram.add") { showTokenDialog = true }
                        .disabled(telegram.busy)
                        .accessibilityIdentifier("qa.telegram.add")
                        .accessibilityAction { showTokenDialog = true }
                    Button("onboard.telegram.botfather") { TelegramLinks.openBotFather() }
                }
                if telegram.keyRejected {
                    Text("settings.telegram.keyRejected")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                        .accessibilityIdentifier("qa.telegram.keyRejected")
                    HStack(spacing: 12) {
                        Button("settings.telegram.pasteNewToken") {
                            showTokenDialog = true
                        }
                        .accessibilityIdentifier("qa.telegram.pasteNewToken")
                        Button("onboard.telegram.botfather") { TelegramLinks.openBotFather() }
                    }
                    .font(.appCaptionMedium)
                }
                DisclosureGroup("settings.telegram.whyLonger") {
                    Text("settings.telegram.whyLongerDetails")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.appCaption)
                .accessibilityIdentifier("qa.telegram.whyLonger")
                if telegram.busy { ProgressView() }
                if let status = telegram.statusMessage, !status.isEmpty {
                    Text(status)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
            }
        }
        .task {
            telegram.refresh()
            await telegram.refreshUsername()
        }
    }

    private func open(_ url: URL?) {
        guard let url else { return }
        UIApplication.shared.open(url)
    }
}

/// Add or change the BotFather token. The saved value is not shown again on the settings row.
struct TelegramTokenSheet: View {
    @Environment(AppState.self) private var appState
    var onClose: () -> Void

    @State private var token = ""
    @State private var revealed = false
    @State private var errorMessage: String?
    @FocusState private var focus: String?

    private var focusBinding: Binding<String?> {
        Binding(get: { focus }, set: { focus = $0 })
    }

    var body: some View {
        NavigationStack {
            KeyboardAvoidingScroll(focus: $focus) {
            VStack(alignment: .leading, spacing: Spacing.standard) {
                Text("settings.telegram.dialogHint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                SoftTextField(
                    title: "settings.telegram.tokenLabel",
                    text: $token,
                    placeholder: "settings.telegram.placeholder",
                    isSecure: !revealed,
                    autocapitalization: .never
                )
                .keyboardFocus(KeyboardField.telegramToken, in: focusBinding)
                Button(revealed ? "settings.telegram.hide" : "settings.telegram.show") {
                    revealed.toggle()
                }
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestPrimary)
                if let errorMessage {
                    Text(errorMessage)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                }
                if appState.telegram.busy { ProgressView("settings.telegram.checking") }
                Spacer()
            }
            .padding(Spacing.section)
            .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .forestBackground()
            .navigationTitle("settings.telegram.dialogTitle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { onClose() }
                        .disabled(appState.telegram.busy)
                        .accessibilityIdentifier("qa.telegram.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(appState.telegram.busy ? "settings.telegram.checking" : "action.save") {
                        Task { await save() }
                    }
                    .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || appState.telegram.busy)
                }
            }
        }
    }

    private func save() async {
        errorMessage = await appState.telegram.saveToken(token)
        if errorMessage == nil {
            token = ""
            onClose()
        }
    }
}

enum TelegramLinks {
    static let botFatherApp = URL(string: "tg://resolve?domain=BotFather")
    static let botFatherWeb = URL(string: "https://t.me/BotFather")

    static func openBotFather() {
        if let botFatherApp, UIApplication.shared.canOpenURL(botFatherApp) {
            UIApplication.shared.open(botFatherApp)
        } else if let botFatherWeb {
            UIApplication.shared.open(botFatherWeb)
        }
    }
}
