import Foundation

/// Passed only by UI tests. A normal launch never includes these arguments.
enum UITestLaunch {
    static let argument = "-TruckoRigUITest"
    static let environmentKey = "TRUCKORIG_UI_TEST"
    /// Opens the Premium paywall, in English, on the Midnight & Gold dark cabin.
    /// Used for the App Store review screenshot. Implies `isEnabled`.
    static let paywallScreenshotArgument = "-TruckoRigPaywallScreenshot"

    static var isEnabled: Bool {
        isEnabled(
            arguments: ProcessInfo.processInfo.arguments,
            environment: ProcessInfo.processInfo.environment
        )
    }

    static var showsPaywallScreenshot: Bool {
        showsPaywallScreenshot(arguments: ProcessInfo.processInfo.arguments)
    }

    static func isEnabled(arguments: [String], environment: [String: String]) -> Bool {
        arguments.contains(argument)
            || showsPaywallScreenshot(arguments: arguments)
            || environment[environmentKey] == "1"
    }

    static func showsPaywallScreenshot(arguments: [String]) -> Bool {
        arguments.contains(paywallScreenshotArgument)
    }

    /// The unit-test host boots the real app, and that launch was raising the notification
    /// alert over the later UI test. Skip the system prompt there and during the UI test.
    static var suppressesSystemPrompts: Bool {
        suppressesSystemPrompts(
            uiTest: isEnabled,
            xcTestConfigurationPath: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"]
        )
    }

    static func suppressesSystemPrompts(uiTest: Bool, xcTestConfigurationPath: String?) -> Bool {
        uiTest || (xcTestConfigurationPath?.isEmpty == false)
    }
}
