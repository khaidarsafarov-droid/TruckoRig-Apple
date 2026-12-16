import SwiftUI

/// Settings → Delete all data. Two clear steps; nothing happens until the driver confirms.
struct DeleteAllDataSection: View {

    @Environment(AppState.self) private var appState
    var onExportBackup: () -> Void = {}
    @State private var confirming = false
    @State private var finalStep = false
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
        // Step 1 (GB-138 4.5/4.6): the backup is the gold, first choice; going on to delete is secondary.
        .confirmationDialog(
            "settings.deleteAll.backupStep.title",
            isPresented: $confirming,
            titleVisibility: .visible
        ) {
            Button("settings.deleteAll.backupStep.save") { exportFirst() }
                .accessibilityIdentifier("qa.deleteAll.backupFirst")
            Button("settings.deleteAll.backupStep.continue") { finalStep = true }
                .accessibilityIdentifier("qa.deleteAll.continue")
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("settings.deleteAll.backupStep.message")
        }
        // Step 2: the one red button, on its own screen.
        .alert("settings.deleteAll.confirm.title", isPresented: $finalStep) {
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

    /// Runs after the spinner has drawn, so the tap never looks ignored.
    private func erase() {
        erasing = true
        Task { @MainActor in
            await Task.yield()
            do {
                try appState.eraseAllData()
            } catch {
                errorMessage = String(localized: "settings.deleteAll.error")
            }
            erasing = false
        }
    }
}
