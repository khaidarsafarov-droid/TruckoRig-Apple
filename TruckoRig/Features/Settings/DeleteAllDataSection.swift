import SwiftUI

/// Settings → Delete all data. Two clear steps; nothing happens until the driver confirms.
struct DeleteAllDataSection: View {

    @Environment(AppState.self) private var appState
    @State private var confirming = false
    @State private var errorMessage: String?

    var body: some View {
        Section {
            Button(role: .destructive) {
                confirming = true
            } label: {
                Label("settings.deleteAll.title", systemImage: "trash")
                    .foregroundStyle(Color.forestError)
            }
            .disabled(appState.persistence.isEphemeral)
            .accessibilityIdentifier("truckorig.settings.deleteAll")
            Text("settings.deleteAll.subtitle")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
        .confirmationDialog("settings.deleteAll.confirm.title", isPresented: $confirming, titleVisibility: .visible) {
            Button("settings.deleteAll.confirm.button", role: .destructive) { erase() }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("settings.deleteAll.confirm.message")
        }
        .alert(
            "error.title",
            isPresented: .isPresented($errorMessage),
            actions: { Button("action.ok") {} },
            message: { Text(errorMessage ?? "") }
        )
    }

    private func erase() {
        do {
            try appState.eraseAllData()
        } catch {
            errorMessage = String(localized: "settings.deleteAll.error")
        }
    }
}
