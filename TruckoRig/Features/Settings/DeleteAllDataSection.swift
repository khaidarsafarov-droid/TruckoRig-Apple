import SwiftUI

/// Settings → Delete all data. Two clear steps; nothing happens until the driver confirms.
struct DeleteAllDataSection: View {

    @Environment(AppState.self) private var appState
    var onExportBackup: () -> Void = {}
    @State private var confirming = false
    @State private var erasing = false
    @State private var errorMessage: String?

    var body: some View {
        Section {
            Button(role: .destructive) {
                confirming = true
            } label: {
                if erasing {
                    ProgressView()
                        .tint(Color.forestError)
                } else {
                    Label("settings.deleteAll.title", systemImage: "trash")
                        .foregroundStyle(Color.forestError)
                }
            }
            .disabled(appState.persistence.isEphemeral || erasing)
            .accessibilityIdentifier("truckorig.settings.deleteAll")
            Text("settings.deleteAll.subtitle")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        } header: {
            Text("settings.section.danger")
                .foregroundStyle(Color.forestError)
        }
        .confirmationDialog("settings.deleteAll.confirm.title", isPresented: $confirming, titleVisibility: .visible) {
            Button("settings.backup.export") { exportFirst() }
            Button("settings.deleteAll.confirm.button", role: .destructive) { erase() }
                .accessibilityIdentifier("qa.deleteAll.confirm")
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

    private func exportFirst() {
        confirming = false
        onExportBackup()
    }

    private func erase() {
        erasing = true
        do {
            try appState.eraseAllData()
            erasing = false
        } catch {
            erasing = false
            errorMessage = String(localized: "settings.deleteAll.error")
        }
    }
}
