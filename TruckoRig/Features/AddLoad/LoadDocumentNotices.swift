import SwiftUI

/// Under the import buttons: which pay week the load counts in (it follows the delivery date) and an amber
/// note when the document had only a pickup date. Mirrors Android `AddLoadDocumentNotices`.
struct LoadDocumentNotices: View {
    let draftDate: Date
    let pickupOnlyDate: Date?
    let hasSource: Bool

    @Environment(AppState.self) private var appState

    var body: some View {
        let week = appState.settings.truckingWeek.week(for: draftDate)
        if hasSource, week != appState.settings.truckingWeek.week(for: Date()) {
            Label(String(localized: "load.document.countsInWeek \(week.weekNumber)"), systemImage: "calendar")
                .font(.appCaption)
                .foregroundStyle(Color.brandGold)
        }
        if let pickupOnlyDate, Calendar.current.isDate(pickupOnlyDate, inSameDayAs: draftDate) {
            Label("load.document.pickupOnly", systemImage: "exclamationmark.triangle")
                .font(.appCaption)
                .foregroundStyle(Color.forestWarning)
                .accessibilityIdentifier("uitest.addLoadPickupOnly")
        }
    }
}
