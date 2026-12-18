import SwiftUI

/// Opens the encrypted journal as soon as the process starts, overlapping the first frame.
enum LaunchStore {
    static let task = Task.detached(priority: .userInitiated) {
        AppState.openLocalStore()
    }
}

@main
struct TruckoRigApp: App {

    @UIApplicationDelegateAdaptor(TruckoRigAppDelegate.self) private var appDelegate
    @State private var appState: AppState?

    init() {
        NavigationTransition.install
        AppLocale.install()
        DiagnosticReporter.start()
        TelegramBackgroundRegistrar.register()
        ICloudBackgroundRegistrar.register()
        _ = LaunchStore.task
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
                    LaunchPlaceholder()
                }
            }
            .modifier(AppCabinTheme(
                mode: appState?.settings.themeMode ?? LaunchCabin.themeMode(),
                oledDark: appState?.settings.oledDark ?? LaunchCabin.oledDark(),
                reduceMotion: appState?.settings.reduceMotion ?? LaunchCabin.reduceMotion()
            ))
            .task {
                guard appState == nil else { return }
                // The shell appears as soon as the file is open. The full journal read used to
                // block this task, so the driver stared at an empty page for the whole read.
                let persistence = await LaunchStore.task.value
                guard !Task.isCancelled, appState == nil else { return }
                let state = AppState(launching: persistence)
                // Detached from this .task: swapping in RootView must not cancel the catalog read.
                Task { @MainActor in
                    await state.prepareJournalAsync()
                    state.finishLaunchAfterCatalog()
                }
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

/// Home chrome shown while SQLCipher is still opening. Same bones as the journal's first read,
/// so the hand-off to the real journal does not flash a second blank page.
struct LaunchPlaceholder: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("home.brand")
                .font(.appTitle)
                .foregroundStyle(Color.forestText)
                .padding(.top, 8)
            JournalLoadingSkeleton()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .forestBackground()
        .accessibilityIdentifier("qa.launch.placeholder")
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
