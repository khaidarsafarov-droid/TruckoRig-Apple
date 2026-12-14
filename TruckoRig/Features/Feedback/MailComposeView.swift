import MessageUI
import SwiftUI
import UIKit

/// Apple's Mail composer inside the app. Unlike a mailto link it reports whether the message was really sent.
struct MailComposeView: UIViewControllerRepresentable {
    let draft: ImprovementFeedbackMail.Draft
    var onFinish: (ImprovementFeedbackMail.Outcome) -> Void

    /// False when no Mail account is set up on this device (or in the simulator).
    static var canSendMail: Bool { MFMailComposeViewController.canSendMail() }

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients([draft.to])
        controller.setSubject(draft.subject)
        controller.setMessageBody(draft.body, isHTML: false)
        return controller
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    static func outcome(for result: MFMailComposeResult, error: Error?) -> ImprovementFeedbackMail.Outcome {
        if error != nil { return .failed }
        switch result {
        case .sent: return .sent
        case .saved: return .saved
        case .cancelled: return .cancelled
        case .failed: return .failed
        @unknown default: return .failed
        }
    }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        private let onFinish: (ImprovementFeedbackMail.Outcome) -> Void

        init(onFinish: @escaping (ImprovementFeedbackMail.Outcome) -> Void) {
            self.onFinish = onFinish
        }

        func mailComposeController(
            _ controller: MFMailComposeViewController,
            didFinishWith result: MFMailComposeResult,
            error: Error?
        ) {
            onFinish(MailComposeView.outcome(for: result, error: error))
        }
    }
}

/// Model name for the support email, e.g. `iPhone15,2`. The simulator reports the model it simulates.
enum DeviceModelName {
    static var identifier: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"], !simulated.isEmpty {
            return simulated
        }
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { buffer -> String in
            let bytes = buffer.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
        return machine.isEmpty ? UIDevice.current.model : machine
    }
}
