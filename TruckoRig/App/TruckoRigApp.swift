import SwiftUI

@main
struct TruckoRigApp: App {

    @UIApplicationDelegateAdaptor(TruckoRigAppDelegate.self) private var appDelegate
    @State private var appState: AppState?

    init() {
        AppLocale.install()
        DiagnosticReporter.start()
        TelegramBackgroundRegistrar.register()
        ICloudBackgroundRegistrar.register()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let appState {
                    RootView()
                        .environment(appState)
                        .tint(.forestPrimary)
                        .modifier(AppCabinTheme(
                            mode: appState.settings.themeMode,
                            oledDark: appState.settings.oledDark,
                            reduceMotion: appState.settings.reduceMotion
                        ))
                        .environment(\.locale, locale(for: appState))
                } else {
                    Color.clear
                        .forestBackground()
                }
            }
            .task {
                guard appState == nil else { return }
                // Keychain, SQLCipher key derivation and the one-time migration run off the main
                // thread; the window keeps its plain background until the journal is ready.
                let persistence = await Task.detached(priority: .userInitiated) {
                    AppState.openLocalStore()
                }.value
                let state = AppState(launching: persistence)
                await state.prepareJournalAsync()
                appState = state
                state.bootstrap()
            }
        }
    }

    /// Reads the setting so a language change republishes `\.locale` in the same update.
    private func locale(for appState: AppState) -> Locale {
        _ = appState.settings.language
        return AppLocale.locale
    }
}
