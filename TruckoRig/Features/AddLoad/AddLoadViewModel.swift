import Foundation
import Observation

/// Backs both the paste-from-Relay flow and manual entry on the add screen.
@MainActor
@Observable
final class AddLoadViewModel {

    var draft = LoadDraft()
    var relayText = ""
    var parseMessage: String?
    var errorMessage: String?
    /// Trip ID that already exists, driving the duplicate alert.
    var duplicateTripId: String?
    var isSaving = false
    /// Extra trips found in the same paste, offered as a bulk import.
    private(set) var additionalParsed: [ParsedLoad] = []
    /// Set after a paste that left required fields empty: those fields get a gold outline until filled.
    private(set) var highlightMissing = false

    /// Required fields still empty after a partial paste ("trip", "rate", "pickup", "delivery").
    var missingFields: Set<String> {
        guard highlightMissing else { return [] }
        var keys: Set<String> = []
        if draft.tripId.isEmpty { keys.insert("trip") }
        if draft.totalRate <= 0 { keys.insert("rate") }
        if draft.pointA.isEmpty { keys.insert("pickup") }
        if draft.pointB.isEmpty { keys.insert("delivery") }
        return keys
    }

    /// Confidence, warnings, broker and appointment windows for the last paste.
    private(set) var review: LoadReview?
    /// The values the paste produced, so an edited field stops being flagged.
    private var reviewedFields: LoadFields?

    /// Filled fields the parser was unsure about and the driver has not touched since ("trip", "rate", "miles").
    var checkFields: Set<String> {
        guard let review, let seen = reviewedFields else { return [] }
        var keys: Set<String> = []
        let low = review.lowConfidence
        if low.contains(.tripId), !draft.tripId.isEmpty, draft.tripId == seen.tripId { keys.insert("trip") }
        if low.contains(.rate), draft.totalRate > 0, draft.totalRate == seen.rate { keys.insert("rate") }
        if low.contains(.miles), draft.totalMiles > 0, draft.totalMiles == seen.miles { keys.insert("miles") }
        if low.contains(.pickup), !draft.pointA.isEmpty, draft.pointA == seen.pointA { keys.insert("pickup") }
        if low.contains(.delivery), !draft.pointB.isEmpty, draft.pointB == seen.pointB { keys.insert("delivery") }
        return keys
    }

    var canSave: Bool { draft.isValid && !isSaving }

    // MARK: - Relay paste

    /// Parses pasted text into the form.
    ///
    /// The first trip fills the form so the driver can check it before saving; any extra trips in
    /// the same paste are kept aside and imported in one go.
    func parseRelayText(now: Date = Date()) {
        parseMessage = nil
        errorMessage = nil
        additionalParsed = []
        highlightMissing = false
        review = nil
        reviewedFields = nil

        let results = AmazonRelayParser.parseAll(relayText, reference: now)
        guard let first = results.first else {
            fillFromPartial(now: now)
            return
        }

        draft = LoadDraft(parsed: first.load, fallbackDate: now)
        analyze(LoadFields(first.load), now: now)
        additionalParsed = results.dropFirst().map(\.load)
        parseMessage = additionalParsed.isEmpty
            ? String(localized: "relay.parsed.one \(first.tripId)")
            : String(localized: "relay.parsed.many \(results.count)")
    }

    /// Text that is a load but lacks a required piece (no rate yet, no address): fill every field that was found,
    /// leave the rest empty for the driver, and say what is missing instead of rejecting the paste.
    /// Uses the same merge as Android: Relay draft first, then chat, ranked, stop-block and generic readings.
    private func fillFromPartial(now: Date) {
        let fields = LoadFieldsExtractor.extract(relayText, reference: now)
        guard !fields.isEmpty else {
            errorMessage = AmazonRelayParser.diagnose(relayText).localizedMessage
            return
        }
        let partial = fields.parsedLoad(raw: relayText)
        draft = LoadDraft(parsed: partial, fallbackDate: now)
        analyze(fields, now: now)
        highlightMissing = true
        var missing: [String] = []
        if partial.tripId.isEmpty { missing.append(String(localized: "relay.missing.tripId")) }
        if partial.totalRate <= 0 { missing.append(String(localized: "relay.missing.rate")) }
        if partial.pointA.isEmpty { missing.append(String(localized: "relay.missing.pickup")) }
        if partial.pointB.isEmpty { missing.append(String(localized: "relay.missing.delivery")) }
        parseMessage = String(localized: "relay.parsed.partial \(missing.joined(separator: ", "))")
    }

    private func analyze(_ fields: LoadFields, now: Date) {
        reviewedFields = fields
        review = LoadReviewAnalyzer.analyze(relayText, fields: fields, today: now)
    }

    func clearRelayText() {
        relayText = ""
        review = nil
        reviewedFields = nil
        parseMessage = nil
        errorMessage = nil
        additionalParsed = []
        highlightMissing = false
    }

    // MARK: - Stops

    func addStop(_ type: StopType) {
        draft.stops.append(StopDraft(type: type, stopNumber: draft.stops.count + 1))
    }

    func removeStops(at offsets: IndexSet) {
        draft.stops.remove(atOffsets: offsets)
        draft.renumberStops()
    }

    func moveStops(from source: IndexSet, to destination: Int) {
        draft.stops.move(fromOffsets: source, toOffset: destination)
        draft.renumberStops()
    }

    // MARK: - Save

    /// Saves the form and any extra parsed trips.
    ///
    /// - Returns: `true` when the sheet should close.
    func save(using repository: LoadRepository) -> Bool {
        guard canSave else { return false }
        isSaving = true
        defer { isSaving = false }

        do {
            try repository.create(draft)
        } catch LoadRepositoryError.duplicateTripId(let tripId) {
            duplicateTripId = tripId
            return false
        } catch {
            errorMessage = error.localizedDescription
            return false
        }

        if !additionalParsed.isEmpty {
            let outcome = repository.importParsed(additionalParsed)
            if !outcome.duplicates.isEmpty {
                AppLog.parser.notice("Skipped \(outcome.duplicates.count, privacy: .public) duplicate trips on import")
            }
        }
        return true
    }
}
