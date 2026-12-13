import Foundation

/// Support email drafted on the device. The app never sends it itself; Mail (or another app) does.
public enum ImprovementFeedbackMail {
    public static let supportEmail = "truckorig@gmail.com"
    public static let displayName = "TruckoRig"

    public enum Topic: String, CaseIterable, Sendable {
        case add
        case improve
        case works
        case broken

        /// Chip order on both platforms: Bug / broken, Improvement, New feature, Love it.
        public static let displayOrder: [Topic] = [.broken, .improve, .add, .works]

        /// "Love it" offers the store rating card (the note can still be sent).
        public var offersStoreRating: Bool { self == .works }
    }

    public struct Draft: Equatable, Sendable {
        public var to: String
        public var subject: String
        public var body: String

        public init(to: String, subject: String, body: String) {
            self.to = to
            self.subject = subject
            self.body = body
        }
    }

    /// What happened after the driver tapped Send. Only `.sent` means Mail really sent it.
    public enum Outcome: String, Equatable, Sendable {
        /// The Mail composer reported `.sent`.
        case sent
        /// The Mail composer saved a draft. Nothing left the phone.
        case saved
        /// The driver closed the composer without sending.
        case cancelled
        /// The Mail composer reported an error.
        case failed
        /// No in-app composer; the system mail app was opened with a mailto link. We cannot know if it was sent.
        case mailAppOpened
        /// No mail account and no app accepted the mailto link.
        case noMailApp

        /// The thank-you ("Sent") screen is shown only for a confirmed send.
        public var confirmsDelivery: Bool { self == .sent }

        /// Copy / share buttons are offered when nothing could take the message.
        public var offersFallback: Bool { self == .failed || self == .noMailApp }

        /// The typed message is kept unless Mail confirmed the send.
        public var clearsMessage: Bool { self == .sent }
    }

    /// One line with the app version, the OS, the device model, the plan, and the locale,
    /// e.g. `TruckoRig 1.6.5 (7) · iOS 18.4 · iPhone15,2 · Plan: Premium · en_US`.
    public static func diagnosticsLine(
        appVersion: String,
        systemName: String,
        systemRelease: String,
        deviceModel: String?,
        plan: String? = nil,
        locale: String? = nil
    ) -> String {
        diagnosticsParts(
            appVersion: appVersion, systemName: systemName, systemRelease: systemRelease,
            deviceModel: deviceModel, plan: plan, locale: locale
        )
        .joined(separator: " · ")
    }

    /// Diagnostics stay in English key-value form so support can read them in any app language.
    static func diagnosticsParts(
        appVersion: String,
        systemName: String,
        systemRelease: String,
        deviceModel: String?,
        plan: String?,
        locale: String?
    ) -> [String] {
        var parts = ["\(displayName) \(appVersion)", "\(systemName) \(systemRelease)"]
        if let model = deviceModel?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty {
            parts.append(model)
        }
        if let plan = plan?.trimmingCharacters(in: .whitespacesAndNewlines), !plan.isEmpty {
            parts.append("Plan: \(plan)")
        }
        if let locale = locale?.trimmingCharacters(in: .whitespacesAndNewlines), !locale.isEmpty {
            parts.append("Locale: \(locale)")
        }
        return parts
    }

    /// Empty text is rejected. The topic heading comes from the localized catalog (`Topic:`, `Тема:`, …).
    /// With diagnostics on, the footer names the app version, the OS, and the device model.
    public static func compose(
        topic: Topic,
        message: String,
        topicLabel: String,
        appVersion: String,
        systemName: String,
        systemRelease: String,
        topicHeading: String,
        deviceModel: String? = nil,
        includeDiagnostics: Bool = true,
        plan: String? = nil,
        locale: String? = nil
    ) -> Draft? {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let subject = "[\(displayName)] \(topicLabel)"
        var body = """
        \(topicHeading) \(topicLabel)

        \(text)
        """
        if includeDiagnostics {
            let footer = ["—"] + diagnosticsParts(
                appVersion: appVersion, systemName: systemName, systemRelease: systemRelease,
                deviceModel: deviceModel, plan: plan, locale: locale
            )
            body += "\n\n" + footer.joined(separator: "\n")
        }
        return Draft(to: supportEmail, subject: subject, body: body)
    }

    public static func mailtoURI(_ draft: Draft) -> String {
        "mailto:\(draft.to)?subject=\(formEncode(draft.subject))&body=\(formEncode(draft.body))"
    }

    /// Text handed to the share sheet or the clipboard when there is no mail account: address, subject, body.
    public static func shareText(_ draft: Draft) -> String {
        "\(draft.to)\n\(draft.subject)\n\n\(draft.body)"
    }

    /// `application/x-www-form-urlencoded`, with spaces as `%20` the way Android's mail link does it.
    static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
