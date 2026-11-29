import Observation
import UIKit

/// Home-screen quick actions (long press on the app icon). Android has the same four
/// launcher shortcuts (G1-20 / G2-18). Each one opens an allow-listed `WidgetRoute`; none writes data.
enum QuickActions {
    static let typePrefix = "com.truckorig.quick."

    static let routes: [WidgetRoute] = [.addLoad, .addDiesel, .camera, .scanner]

    /// Titles follow the app language, so they are set at runtime rather than in Info.plist.
    @MainActor
    static func install() {
        UIApplication.shared.shortcutItems = routes.map { route in
            UIApplicationShortcutItem(
                type: typePrefix + route.rawValue,
                localizedTitle: title(route),
                localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: symbol(route)),
                userInfo: nil
            )
        }
    }

    static func route(for item: UIApplicationShortcutItem) -> WidgetRoute? {
        guard item.type.hasPrefix(typePrefix) else { return nil }
        return WidgetRoute(rawValue: String(item.type.dropFirst(typePrefix.count)))
    }

    private static func title(_ route: WidgetRoute) -> String {
        switch route {
        case .addLoad: return String(localized: "journal.addLoad")
        case .addDiesel: return String(localized: "widget.action.diesel")
        case .camera: return String(localized: "widget.action.camera")
        case .scanner: return String(localized: "widget.action.scanner")
        default: return ""
        }
    }

    private static func symbol(_ route: WidgetRoute) -> String {
        switch route {
        case .addLoad: return "plus.circle"
        case .addDiesel: return "fuelpump"
        case .camera: return "camera"
        case .scanner: return "doc.viewfinder"
        default: return "app"
        }
    }
}

/// Holds a quick action until the journal is open (a cold launch can arrive before it is ready).
@MainActor
@Observable
final class QuickActionInbox {
    static let shared = QuickActionInbox()
    var pending: WidgetRoute?
}

final class TruckoRigAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let item = options.shortcutItem, let route = QuickActions.route(for: item) {
            Task { @MainActor in QuickActionInbox.shared.pending = route }
        }
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = QuickActionSceneDelegate.self
        return configuration
    }
}

final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        guard let route = QuickActions.route(for: shortcutItem) else {
            completionHandler(false)
            return
        }
        Task { @MainActor in QuickActionInbox.shared.pending = route }
        completionHandler(true)
    }
}
