import SwiftUI
import UIKit

/// What to add, improve, keep, or fix. The message leaves the phone only if the driver sends the mail.
/// "Sent" is shown only when Apple's Mail composer confirms it; a mailto hand-off says so honestly.
struct ImprovementFeedbackView: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var topic: ImprovementFeedbackMail.Topic = .improve
    /// Kept if the driver leaves the screen before sending.
    @SceneStorage("feedbackDraftMessage") private var message = ""
    @State private var includeDiagnostics = true
    @State private var outcome: ImprovementFeedbackMail.Outcome?
    @State private var notice: String?
    @State private var copyNotice: String?
    @State private var composing: ComposeRequest?
    @State private var fallbackDraft: ImprovementFeedbackMail.Draft?

    var body: some View {
        List {
            if outcome?.confirmsDelivery == true {
                sentSection
            } else {
                introSection
                if let outcome, let status = statusText(outcome) {
                    Section {
                        Label {
                            Text(status)
                                .font(.appCaption)
                                .foregroundStyle(outcome == .failed ? Color.forestError : Color.forestText)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: outcome == .failed ? "exclamationmark.triangle" : "envelope.open")
                                .foregroundStyle(outcome == .failed ? Color.forestError : Color.forestPrimary)
                                .accessibilityHidden(true)
                        }
                        .accessibilityIdentifier("qa.feedback.status")
                    }
                    .listRowBackground(Color.forestCard)
                }
                formSection
                if let fallbackDraft {
                    fallbackSection(fallbackDraft)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .keyboardDismissable()
        .forestBackground()
        .navigationTitle("improve.title")
        .sheet(item: $composing) { request in
            MailComposeView(draft: request.draft) { result in
                composing = nil
                finish(result, draft: request.draft)
            }
            .ignoresSafeArea()
        }
    }

    private var sentSection: some View {
        Section {
            Label("improve.sent", systemImage: "checkmark.circle.fill")
                .font(.appHeadline)
                .foregroundStyle(Color.forestPrimary)
            Text("improve.thankYou")
                .font(.appHeadline)
            Text("improve.thankYouBody")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Button("improve.close") { dismiss() }
        }
        .listRowBackground(Color.forestCard)
    }

    private var introSection: some View {
        Section {
            Text("improve.intro")
                .font(.appBody)
            Text("improve.to \(ImprovementFeedbackMail.supportEmail)")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .textSelection(.enabled)
        }
        .listRowBackground(Color.forestCard)
    }

    private var formSection: some View {
        Section("improve.topic") {
            Picker("improve.topic", selection: $topic) {
                Text("improve.topic.add").tag(ImprovementFeedbackMail.Topic.add)
                Text("improve.topic.improve").tag(ImprovementFeedbackMail.Topic.improve)
                Text("improve.topic.works").tag(ImprovementFeedbackMail.Topic.works)
                Text("improve.topic.broken").tag(ImprovementFeedbackMail.Topic.broken)
            }
            .pickerStyle(.segmented)
            SoftTextField(
                title: "improve.message",
                text: $message,
                placeholder: "improve.message.hint",
                fieldID: "qa.feedback.message",
                lineLimit: 5...12
            )
            Text(String(localized: "improve.counter \(message.count)"))
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .trailing)
            Toggle(isOn: $includeDiagnostics) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("improve.diagnostics")
                    if includeDiagnostics {
                        Text(verbatim: diagnosticsPreview)
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
            }
            .tint(Color.forestPrimary)
            .accessibilityIdentifier("qa.feedback.diagnostics")
            SoftButton(title: "improve.send") { send() }
                .accessibilityIdentifier("qa.feedback.send")
            if let notice {
                Text(notice)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestError)
            }
        }
        .listRowBackground(Color.forestCard)
    }

    /// No Mail account and no app took the link: copy or share, only when the driver taps it.
    private func fallbackSection(_ draft: ImprovementFeedbackMail.Draft) -> some View {
        Section {
            Text("improve.noMail.title")
                .font(.appBodyMedium)
            Text("improve.noMail.body \(ImprovementFeedbackMail.supportEmail)")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                UIPasteboard.general.string = draft.body
                copyNotice = String(localized: "improve.copied.message \(ImprovementFeedbackMail.supportEmail)")
            } label: {
                Label("improve.copyMessage", systemImage: "doc.on.doc")
            }
            .accessibilityIdentifier("qa.feedback.copyMessage")
            Button {
                UIPasteboard.general.string = ImprovementFeedbackMail.supportEmail
                copyNotice = String(localized: "improve.copied.address")
            } label: {
                Label("improve.copyAddress", systemImage: "at")
            }
            .accessibilityIdentifier("qa.feedback.copyAddress")
            ShareLink(
                item: ImprovementFeedbackMail.shareText(draft),
                subject: Text(verbatim: draft.subject)
            ) {
                Label("improve.shareMessage", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("qa.feedback.share")
            if let copyNotice {
                Text(copyNotice)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestPrimary)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .listRowBackground(Color.forestCard)
    }

    private func statusText(_ outcome: ImprovementFeedbackMail.Outcome) -> String? {
        switch outcome {
        case .sent, .cancelled: return nil
        case .saved: return String(localized: "improve.status.saved")
        case .failed: return String(localized: "improve.status.failed")
        case .mailAppOpened: return String(localized: "improve.opened")
        case .noMailApp: return nil
        }
    }

    private var diagnosticsPreview: String {
        ImprovementFeedbackMail.diagnosticsLine(
            appVersion: Self.appVersion,
            systemName: "iOS",
            systemRelease: UIDevice.current.systemVersion,
            deviceModel: DeviceModelName.identifier
        )
    }

    private func makeDraft() -> ImprovementFeedbackMail.Draft? {
        ImprovementFeedbackMail.compose(
            topic: topic,
            message: message,
            topicLabel: topicLabel(topic),
            appVersion: Self.appVersion,
            systemName: "iOS",
            systemRelease: UIDevice.current.systemVersion,
            topicHeading: String(localized: "improve.mail.topic"),
            deviceModel: DeviceModelName.identifier,
            includeDiagnostics: includeDiagnostics
        )
    }

    private func send() {
        guard let draft = makeDraft() else {
            notice = String(localized: "improve.empty")
            return
        }
        notice = nil
        copyNotice = nil
        if MailComposeView.canSendMail {
            composing = ComposeRequest(draft: draft)
            return
        }
        guard let url = URL(string: ImprovementFeedbackMail.mailtoURI(draft)) else {
            finish(.noMailApp, draft: draft)
            return
        }
        openURL(url) { accepted in
            finish(accepted ? .mailAppOpened : .noMailApp, draft: draft)
        }
    }

    private func finish(_ result: ImprovementFeedbackMail.Outcome, draft: ImprovementFeedbackMail.Draft) {
        outcome = result == .cancelled ? nil : result
        fallbackDraft = result.offersFallback ? draft : nil
        if result.clearsMessage { message = "" }
    }

    private func topicLabel(_ topic: ImprovementFeedbackMail.Topic) -> String {
        switch topic {
        case .add: return String(localized: "improve.topic.add")
        case .improve: return String(localized: "improve.topic.improve")
        case .works: return String(localized: "improve.topic.works")
        case .broken: return String(localized: "improve.topic.broken")
        }
    }

    private static var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }
}

/// One Mail composer presentation.
private struct ComposeRequest: Identifiable {
    let id = UUID()
    let draft: ImprovementFeedbackMail.Draft
}
