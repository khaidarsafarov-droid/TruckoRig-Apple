import SwiftUI

/// Plays a short cascade the first time a card appears on this screen visit.
/// Later scrolls reuse the settled state so the list does not keep bouncing.
struct CabinStaggerModifier: ViewModifier {
    let index: Int
    let id: AnyHashable

    @Environment(\.cabinReduceMotion) private var reduceMotion
    @Environment(\.cabinEntranceOpen) private var entranceOpen
    @State private var shown = false

    func body(content: Content) -> some View {
        let instant = reduceMotion || !entranceOpen || UITestLaunch.isEnabled
        content
            .opacity(shown || instant ? 1 : 0)
            .offset(y: shown || instant ? 0 : CabinMotion.staggerRise)
            .onAppear(perform: reveal)
            .onChange(of: id) { _, _ in
                shown = instant
                reveal()
            }
    }

    private func reveal() {
        if shown { return }
        if reduceMotion || !entranceOpen || UITestLaunch.isEnabled {
            shown = true
            return
        }
        let delay = Double(CabinMotion.staggerDelayMs(index: index, reduceMotion: false)) / 1_000
        let duration = Double(CabinMotion.staggerDurationMs) / 1_000
        withAnimation(.easeOut(duration: duration).delay(delay)) {
            shown = true
        }
    }
}

private struct CabinEntranceOpenKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var cabinEntranceOpen: Bool {
        get { self[CabinEntranceOpenKey.self] }
        set { self[CabinEntranceOpenKey.self] = newValue }
    }
}

/// Marks a screen visit. Cards that appear after the cascade window skip the entrance.
struct CabinEntranceScope: ViewModifier {
    @Environment(\.cabinReduceMotion) private var reduceMotion
    @State private var open = true

    func body(content: Content) -> some View {
        content
            .environment(\.cabinEntranceOpen, open)
            .onAppear {
                open = true
                guard !reduceMotion else {
                    open = false
                    return
                }
                let window = Double(CabinMotion.staggerCapMs + CabinMotion.staggerDurationMs + 40) / 1_000
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(window * 1_000_000_000))
                    open = false
                }
            }
    }
}

extension View {
    func cabinStagger(index: Int, id: some Hashable) -> some View {
        modifier(CabinStaggerModifier(index: index, id: AnyHashable(id)))
    }

    func cabinEntranceScope() -> some View {
        modifier(CabinEntranceScope())
    }

    /// Search and filter results fade in as a group instead of popping.
    func cabinResultsReveal<ID: Equatable>(id: ID) -> some View {
        modifier(CabinResultsReveal(token: id))
    }
}

private struct CabinResultsReveal<ID: Equatable>: ViewModifier {
    var token: ID
    @Environment(\.cabinReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: token)
    }
}
