import Network
import SwiftUI

/// Tracks whether the phone has a network path, for the journal offline banner.
@MainActor
@Observable
final class JournalConnectivity {
    private(set) var isOffline = false
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var started = false

    func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            let offline = path.status != .satisfied
            Task { @MainActor in self?.isOffline = offline }
        }
        monitor.start(queue: DispatchQueue(label: "JournalConnectivity"))
    }
}

/// Slim banner shared by the journal states: offline, syncing, import result.
struct JournalStatusBanner: View {
    enum Kind { case offline, syncing }

    let kind: Kind

    var body: some View {
        HStack(spacing: 8) {
            switch kind {
            case .offline:
                Image(systemName: "wifi.slash")
                Text("home.banner.offline")
            case .syncing:
                ProgressView().controlSize(.small)
                Text("home.banner.syncing")
            }
        }
        .font(.appCaptionMedium)
        .foregroundStyle(kind == .offline ? Color.forestWarning : Color.forestTextSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.forestSurfaceMuted, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(kind == .offline ? "qa.journal.offline" : "qa.journal.syncing")
    }
}
