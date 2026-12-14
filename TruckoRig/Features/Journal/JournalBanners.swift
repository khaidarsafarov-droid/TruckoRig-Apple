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
    enum Kind: Equatable { case offline, syncing, imported }

    let kind: Kind
    /// Import result text from pull-to-refresh (used by .imported).
    var message: String = ""

    var body: some View {
        HStack(spacing: 8) {
            switch kind {
            case .offline:
                Image(systemName: "wifi.slash")
                Text("home.banner.offline")
            case .syncing:
                ProgressView().controlSize(.small)
                Text("home.banner.syncing")
            case .imported:
                Image(systemName: "tray.and.arrow.down")
                Text(verbatim: message)
            }
        }
        .font(.appCaptionMedium)
        .foregroundStyle(kind == .offline ? Color.forestWarning : Color.forestTextSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.forestSurfaceMuted, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)

        .accessibilityIdentifier(identifier)
    }

    private var identifier: String {
        switch kind {
        case .offline: return "qa.journal.offline"
        case .syncing: return "qa.journal.syncing"
        case .imported: return "qa.journal.importNotice"
        }
    }
}

/// Placeholder cards shown while the first journal read is still running (contract section 6).
struct JournalLoadingSkeleton: View {
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 12) {
            bone(height: 132)
            bone(height: 42)
            bone(height: 150)
            bone(height: 150)
        }
        .opacity(pulse ? 0.55 : 1)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("home.banner.loading")
        .accessibilityIdentifier("qa.journal.skeleton")
    }

    private func bone(height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(Color.forestSurfaceMuted)
            .frame(height: height)
    }
}
