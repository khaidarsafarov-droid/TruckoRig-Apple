import SwiftUI

/// Business screens that belong with the journal. On iPhone they open from the journal menu.
/// On iPad the sidebar already lists them, so the menu stays hidden.
/// Grouped like the Android drawer: money, then capture (Camera, Scanner, Gallery side by side), then upkeep.
enum JournalTool: String, CaseIterable, Identifiable, Hashable {
    case analytics
    case paycheck
    case diesel
    case expenses
    case tax
    case map
    case camera
    case scanner
    case gallery
    case maintenance

    /// Menu groups, separated by dividers.
    static let groups: [[JournalTool]] = [
        [.analytics, .paycheck, .diesel, .expenses, .tax, .map],
        [.camera, .scanner, .gallery],
        [.maintenance],
    ]

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .analytics: return "screen.analytics"
        case .paycheck: return "screen.paycheck"
        case .diesel: return "screen.diesel"
        case .expenses: return "screen.expenses"
        case .tax: return "screen.tax"
        case .maintenance: return "screen.maintenance"
        case .gallery: return "screen.gallery"
        case .map: return "screen.map"
        case .camera: return "camera.title"
        case .scanner: return "scanner.title"
        }
    }

    /// Stable id for UI tests. Not a localized string.
    var uiTestID: String {
        switch self {
        case .analytics: return "qa.tool.analytics"
        case .paycheck: return "qa.tool.paycheck"
        case .diesel: return "qa.tool.diesel"
        case .expenses: return "qa.tool.expenses"
        case .tax: return "qa.tool.tax"
        case .maintenance: return "qa.tool.maintenance"
        case .gallery: return "qa.tool.gallery"
        case .map: return "qa.tool.map"
        case .camera: return "qa.tool.camera"
        case .scanner: return "qa.tool.scanner"
        }
    }

    var systemImage: String {
        switch self {
        case .analytics: return "chart.bar"
        case .paycheck: return "dollarsign.circle"
        case .diesel: return "fuelpump"
        case .expenses: return "receipt"
        case .tax: return "percent"
        case .maintenance: return "wrench.and.screwdriver"
        case .gallery: return "photo.on.rectangle"
        case .map: return "map"
        case .camera: return "camera"
        case .scanner: return "doc.viewfinder"
        }
    }
}

struct JournalToolsMenu: View {
    var onTool: (JournalTool) -> Void
    var onSettings: () -> Void = {}

    var body: some View {
        Menu {
            ForEach(Array(JournalTool.groups.enumerated()), id: \.offset) { _, group in
                Section {
                    ForEach(group) { tool in
                        Button {
                            onTool(tool)
                        } label: {
                            Label(tool.title, systemImage: tool.systemImage)
                        }
                        .accessibilityIdentifier(tool.uiTestID)
                    }
                }
            }
            // Settings moved here from the bottom of Profile; always the last item.
            Section {
                Button {
                    onSettings()
                } label: {
                    Label("screen.settings", systemImage: "gearshape")
                }
                .accessibilityIdentifier("qa.open.settings")
            }
        } label: {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Color.forestText)
                .minimumHitTarget()
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("profile.records")
        .accessibilityIdentifier("journalToolsMenu")
    }
}

struct JournalToolScreen: View {
    let tool: JournalTool

    var body: some View {
        screen
            .navigationTitle(tool.title)
            .toolbar(.visible, for: .navigationBar)
    }

    @ViewBuilder
    private var screen: some View {
        switch tool {
        case .analytics: AnalyticsView()
        case .paycheck: PaycheckListView()
        case .diesel: DieselListView()
        case .expenses: MiscExpenseListView()
        case .tax: TaxTrackerView()
        case .maintenance: MaintenanceListView()
        case .gallery: GalleryView()
        case .map: MapScreen()
        case .camera: AttachLoadPickView(mode: .camera)
        case .scanner: AttachLoadPickView(mode: .scanner)
        }
    }
}
