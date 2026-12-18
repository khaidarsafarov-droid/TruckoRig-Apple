import Foundation

/// A Telegram load that looked doubtful (rate per mile out of range, pickup after delivery) and was held behind
/// «Да» / «Править». Recognized loads are now saved immediately, so new reviews are never opened; this type and
/// `TelegramLoadReview` only finish reviews that were already pending before that change.
public struct TelegramLoadReviewDraft: Codable, Equatable, Sendable {
    public var raw: String
    public var date: Int64?
    public var fileName: String?
    public var draft: TelegramPartialDraft
    public var flags: [String]

    public init(raw: String, date: Int64?, fileName: String?, draft: TelegramPartialDraft, flags: [ReviewFlag]) {
        self.raw = raw
        self.date = date
        self.fileName = fileName
        self.draft = draft
        self.flags = flags.map(\.rawValue)
    }

    public var reviewFlags: [ReviewFlag] { flags.compactMap(ReviewFlag.init(rawValue:)) }
}

public enum TelegramLoadReview {
    /// Inline-button data. The `rc:` prefix routes the tap through the existing receipt callback path.
    public static let yes = "rc:lr:yes"
    public static let edit = "rc:lr:edit"

    /// Flags that make an unattended save unsafe, the same set as Android `LoadQualityGate`.
    static let blocking: [ReviewFlag] = [.rpmLow, .rpmHigh, .pickupAfterDelivery]

    public static func isCallback(_ data: String) -> Bool { data == yes || data == edit }

    /// Quality flags of a single parsed load (rate per mile out of range, pickup after delivery), kept for
    /// diagnostics and old pending reviews. They no longer block a save: a recognized load is saved as is.
    /// Empty for batches (several loads in one message or file).
    public static func blockingFlags(_ loads: [ParsedLoad], text: String, reference: Date) -> [ReviewFlag] {
        guard loads.count == 1, let load = loads.first else { return [] }
        let review = LoadReviewAnalyzer.analyze(text, fields: LoadFields(load), today: reference)
        return blocking.filter { review.flags.contains($0) }
    }

    public static func keyboard(_ language: TelegramLanguage) -> String {
        let yesButton = button(TelegramCopy.text("sync_load_review_yes", language), yes)
        let editButton = button(TelegramCopy.text("sync_load_review_edit", language), edit)
        return #"{"inline_keyboard":[[\#(yesButton),\#(editButton)]]}"#
    }

    public static func message(_ review: TelegramLoadReviewDraft, _ language: TelegramLanguage) -> String {
        let lines = [TelegramIngest.foundSummary(review.draft.load)]
            + review.reviewFlags.map { TelegramCopy.text(flagKey($0), language) }
        let body = lines.filter { !$0.isEmpty }.joined(separator: "\n")
        return TelegramCopy.text("sync_load_needs_review", language, body)
    }

    /// «Править»: the doubtful rate is cleared so the bot asks for it again. `nil` when only the dates are in
    /// doubt; those are fixed in the app.
    public static func editDraft(_ review: TelegramLoadReviewDraft) -> TelegramPartialDraft? {
        let flags = review.reviewFlags
        guard flags.contains(.rpmLow) || flags.contains(.rpmHigh) else { return nil }
        var draft = review.draft
        draft.rate = 0
        draft.invalidReplies = nil
        return draft
    }

    static func flagKey(_ flag: ReviewFlag) -> String {
        switch flag {
        case .rpmLow: return "sync_review_flag_rpm_low"
        case .rpmHigh: return "sync_review_flag_rpm_high"
        case .revised: return "sync_review_flag_revised"
        case .pickupAfterDelivery: return "sync_review_flag_pickup_after_delivery"
        case .stopOrder: return "sync_review_flag_stop_order"
        }
    }

    private static func button(_ text: String, _ data: String) -> String {
        #"{"text":\#(TelegramJSON.string(text)),"callback_data":\#(TelegramJSON.string(data))}"#
    }
}
