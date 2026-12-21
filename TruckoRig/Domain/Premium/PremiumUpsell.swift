import Foundation

/// Where the driver opened the paywall. The matching benefit moves to the top and the headline
/// speaks to that tool. Same entry points as Android `PaywallEntry`.
public enum PaywallEntry: String, CaseIterable, Equatable, Identifiable, Sendable {
    public var id: String { rawValue }

    case general
    case telegram
    case map
    case analytics
    case tax
    case scanner
    case camera
    case export
    case goal
    case smartFileImport
}
