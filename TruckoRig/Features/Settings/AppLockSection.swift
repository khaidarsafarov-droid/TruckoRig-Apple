import LocalAuthentication
import SwiftUI

/// Settings → Security: the optional app lock.
struct AppLockSection: View {

    @Environment(AppState.self) private var appState
    @State private var unavailable = false

    var body: some View {
        Section("settings.security") {
            Toggle(isOn: lockBinding) {
                Label(title, systemImage: symbol)
            }
            .disabled(appState.lock.isAuthenticating)
            .accessibilityIdentifier("truckorig.settings.appLock")
            Text("settings.lock.footer")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
        .alert("settings.lock.unavailable.title", isPresented: $unavailable) {
            Button("action.ok") {}
        } message: {
            Text("settings.lock.unavailable.message")
        }
    }

    private var title: LocalizedStringKey {
        switch AppLock.biometry {
        case .faceID: return "settings.lock.faceID"
        case .touchID: return "settings.lock.touchID"
        default: return "settings.lock.passcode"
        }
    }

    private var symbol: String {
        switch AppLock.biometry {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        default: return "lock"
        }
    }

    private var lockBinding: Binding<Bool> {
        Binding(
            get: { appState.settings.appLockEnabled },
            set: { wanted in
                guard wanted != appState.settings.appLockEnabled else { return }
                if wanted, !AppLock.isAvailable {
                    unavailable = true
                    return
                }
                // GB-138 4.7: the passcode was removed while the app was open, so nothing could
                // confirm; turning the lock off must still work.
                if !wanted, !AppLock.isAvailable {
                    appState.settings.appLockEnabled = false
                    appState.lock.clear()
                    return
                }
                Task { @MainActor in
                    let reason = String(localized: wanted ? "auth.lock.reason.enable" : "auth.lock.reason.disable")
                    guard await appState.lock.authenticate(reason: reason) else { return }
                    appState.settings.appLockEnabled = wanted
                    if !wanted { appState.lock.clear() }
                }
            }
        )
    }
}

/// Full-screen cover while the app is locked, and a privacy cover in the app switcher.
struct AppLockCover: View {

    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase

    private var locked: Bool { appState.lock.isLocked }

    var body: some View {
        VStack(spacing: Spacing.standard) {
            Spacer()
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 56, weight: .semibold))
                .foregroundStyle(Color.brandGold)
                .accessibilityHidden(true)
            Text("app.name")
                .font(.appTitle)
                .foregroundStyle(Color.forestText)
            if locked {
                Text("auth.lock.title")
                    .font(.appBody)
                    .foregroundStyle(Color.forestTextSecondary)
                    .multilineTextAlignment(.center)
                Button {
                    Task { await unlock() }
                } label: {
                    Text("auth.lock.unlock")
                }
                .buttonStyle(GoldButtonStyle())
                .disabled(appState.lock.isAuthenticating)
                .padding(.horizontal, Spacing.section)
                .accessibilityIdentifier("truckorig.lock.unlock")
            }
            Spacer()
        }
        .padding(Spacing.standard)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .forestBackground()
        .task(id: TaskKey(phase: scenePhase, locked: locked)) {
            guard locked, scenePhase == .active else { return }
            await unlock()
        }
    }

    private struct TaskKey: Equatable {
        let phase: ScenePhase
        let locked: Bool
    }

    private func unlock() async {
        await appState.lock.unlock(reason: String(localized: "auth.lock.reason.open"))
    }
}
