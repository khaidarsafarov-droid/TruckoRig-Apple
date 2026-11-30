import Foundation

/// What the home-screen widget shows. Android `WidgetPrefs`, stored for the one iOS widget.
///
/// Android keeps a copy per widget id because each placement has its own configure screen.
/// iOS has one TruckoRig widget, so one set of choices in the App Group is the same thing.
struct WidgetAppearance: Equatable {
    var size: Size
    var showGross: Bool
    var showPace: Bool
    var showGoal: Bool
    var theme: Theme

    enum Size: String, CaseIterable, Identifiable {
        case auto
        case compact
        case standard
        case expanded

        var id: String { rawValue }

        var title: String {
            switch self {
            case .auto: return String(localized: "widget.configure.size.auto")
            case .compact: return String(localized: "widget.configure.size.compact")
            case .standard: return String(localized: "widget.configure.size.standard")
            case .expanded: return String(localized: "widget.configure.size.expanded")
            }
        }

        var hint: String {
            switch self {
            case .auto: return String(localized: "widget.configure.size.auto.hint")
            case .compact: return String(localized: "widget.configure.size.compact.hint")
            case .standard: return String(localized: "widget.configure.size.standard.hint")
            case .expanded: return String(localized: "widget.configure.size.expanded.hint")
            }
        }
    }

    enum Theme: String, CaseIterable, Identifiable {
        case system
        case light
        case dark

        var id: String { rawValue }

        var title: String {
            switch self {
            case .system: return String(localized: "widget.configure.theme.system")
            case .light: return String(localized: "widget.configure.theme.light")
            case .dark: return String(localized: "widget.configure.theme.dark")
            }
        }
    }

    static let standard = WidgetAppearance(
        size: .auto,
        showGross: true,
        showPace: true,
        showGoal: true,
        theme: .system
    )

    private static let key = "truckorig.widget.appearance"

    static func load(_ defaults: UserDefaults? = UserDefaults(suiteName: WidgetBridge.appGroup)) -> WidgetAppearance {
        guard let defaults, let raw = defaults.string(forKey: key) else { return .standard }
        let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5 else { return .standard }
        return WidgetAppearance(
            size: Size(rawValue: parts[0]) ?? .auto,
            showGross: parts[1] != "0",
            showPace: parts[2] != "0",
            showGoal: parts[3] != "0",
            theme: Theme(rawValue: parts[4]) ?? .system
        )
    }

    func save(_ defaults: UserDefaults? = UserDefaults(suiteName: WidgetBridge.appGroup)) {
        let raw = [
            size.rawValue,
            showGross ? "1" : "0",
            showPace ? "1" : "0",
            showGoal ? "1" : "0",
            theme.rawValue,
        ].joined(separator: "|")
        defaults?.set(raw, forKey: Self.key)
    }

    /// Light or dark when the driver picked one. Nil follows the app theme.
    var pinnedColorScheme: WidgetColorScheme? {
        switch theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// Foundation stand-in so this file can compile in the widget without importing SwiftUI twice.
enum WidgetColorScheme {
    case light
    case dark
}
