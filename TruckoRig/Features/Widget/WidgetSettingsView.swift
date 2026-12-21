import SwiftUI
import WidgetKit

/// Android `WidgetConfigureScreen`, opened from Settings because iOS does not show a
/// configure activity when the driver drops a widget on the Home Screen.
struct WidgetSettingsView: View {

    @State private var appearance = WidgetAppearance.load()
    @State private var snapshot = WidgetBridge.load() ?? .placeholder

    var body: some View {
        Form {
            Section {
                Text("widget.configure.subtitle")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            Section("widget.configure.preview") {
                WeeklyGoalWidgetView(snapshot: snapshot, appearance: appearance, familyOverride: previewFamily)
                    .preferredColorScheme(previewScheme)
                    .frame(height: previewFamily == .systemSmall ? 158 : 158)
                    .frame(maxWidth: previewFamily == .systemSmall ? 158 : .infinity)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            Section {
                CabinPillPicker(
                    selection: $appearance.size,
                    options: WidgetAppearance.Size.allCases.map { CabinPillOption($0, verbatim: $0.title) },
                    accessibilityName: "widget.configure.size"
                )
                Text(appearance.size.hint)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }

            Section("widget.configure.theme") {
                CabinPillPicker(
                    selection: $appearance.theme,
                    options: WidgetAppearance.Theme.allCases.map { CabinPillOption($0, verbatim: $0.title) },
                    accessibilityName: "widget.configure.theme"
                )
            }

            Section("widget.configure.metrics") {
                Toggle("widget.configure.gross", isOn: $appearance.showGross)
                Toggle("widget.configure.pace", isOn: $appearance.showPace)
                Toggle("widget.configure.goal", isOn: $appearance.showGoal)
                if !appearance.showGross && !appearance.showPace && !appearance.showGoal {
                    Text("widget.configure.empty")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .forestBackground()
        .navigationTitle("widget.configure.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("widget.configure.save") { save() }
                    .accessibilityIdentifier("qa.form.save")
            }
        }
        .onAppear {
            snapshot = WidgetBridge.load() ?? snapshot
        }
        .onChange(of: appearance) { _, updated in
            updated.save()
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetBridge.kind)
        }
    }

    private var previewScheme: ColorScheme? {
        switch appearance.pinnedColorScheme {
        case .light: return .light
        case .dark: return .dark
        case nil: return nil
        }
    }

    private var previewFamily: WidgetFamily {
        switch appearance.size {
        case .auto, .compact: return .systemSmall
        case .standard, .expanded: return .systemMedium
        }
    }

    private func save() {
        appearance.save()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetBridge.kind)
    }
}
