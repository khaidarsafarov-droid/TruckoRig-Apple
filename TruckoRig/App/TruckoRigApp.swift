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
                        .environment(\.locale, locale(for: appState))
                } else {
                    Color.clear
                        .forestBackground()
                }
            }
            .modifier(AppCabinTheme(
                mode: appState?.settings.themeMode ?? LaunchCabin.themeMode(),
                oledDark: appState?.settings.oledDark ?? LaunchCabin.oledDark(),
                reduceMotion: appState?.settings.reduceMotion ?? LaunchCabin.reduceMotion()
            ))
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

/// Saved cabin, read from UserDefaults before the database opens so the first frame is not the light page.
enum LaunchCabin {
    private static let prefix = "truckorig.local."

    static func themeMode(defaults: UserDefaults = .standard) -> AppThemeMode {
        let key = prefix + "app_theme_mode"
        guard defaults.object(forKey: key) != nil else { return .system }
        return AppThemeMode.fromOrdinal(defaults.integer(forKey: key))
    }

    static func oledDark(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: prefix + "oled_dark")
    }

    static func reduceMotion(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: prefix + "reduce_motion")
    }
}
