import Foundation

/// Tax profile reads and writes for the Taxes screen. The profile lives in the `tax_profile` table;
/// a profile the stage-1 build kept in `AppSettings` is read until the first save moves it over.
@MainActor
extension AppState {
    var taxSettings: TaxSettings {
        catalog.taxSettings ?? settings.legacyTaxSettings ?? TaxSettings()
    }

    /// Saves the changed profile, then drops the old `AppSettings` copy.
    @discardableResult
    func updateTaxSettings(_ transform: (TaxSettings) -> TaxSettings) -> Error? {
        do {
            try financeRepository().saveTaxSettings(transform(taxSettings))
            settings.clearLegacyTaxSettings()
            return nil
        } catch {
            AppLog.persistence.error("Could not save the tax profile: \(error.localizedDescription, privacy: .public)")
            return error
        }
    }
}
