import Foundation

/// Save anyway for a second paycheck in a week that already has one.
public enum TelegramPaycheckSaveAnyway {
    /// The rc: prefix routes the tap through the existing receipt callback path.
    public static let callback = "rc:payforce"

    public static func keyboard(_ language: TelegramLanguage) -> String {
        let save = button(TelegramCopy.text("sync_paycheck_save_anyway", language), callback)
        let cancel = button(TelegramCopy.text("common_cancel", language), TelegramReceiptData.cancel)
        return #"{"inline_keyboard":[[\#(save),\#(cancel)]]}"#
    }

    private static func button(_ text: String, _ data: String) -> String {
        #"{"text":\#(TelegramJSON.string(text)),"callback_data":\#(TelegramJSON.string(data))}"#
    }
}
