import Foundation
import Observation

/// Backs both the paste-from-Relay flow and manual entry on the add screen.
@MainActor
@Observable
final class AddLoadViewModel {
    /// The running Parse-button parse; cancelled by a newer parse or Clear.
    @ObservationIgnored private var parseTask: Task<Void, Never>?

    var draft: LoadDraft
    @ObservationIgnored private let pristineDraft: LoadDraft
    var relayText = ""
    var parseMessage: String?
    var errorMessage: String?
    /// Trip ID that already exists, driving the duplicate alert.
    var duplicateTripId: String?
    var isSaving = false

    init() {
        let blank = LoadDraft()
        draft = blank
        pristineDraft = blank
    }

    /// Anything typed, pasted or parsed that a close would lose (GB-138 1.10).
    var isDirty: Bool {
        draft != pristineDraft || !relayText.trimmed.isEmpty
    }
    /// The row the last successful save created, so the view can file the source rate con with it.
    private(set) var savedLoad: Load?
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

    var canSave: Bool { draft.validationErrorsAllowingBlankTrip.isEmpty && !isSaving }

    // MARK: - Relay paste

    /// Parses pasted text into the form.
    ///
    /// The first trip fills the form so the driver can check it before saving; any extra trips in
    /// the same paste are kept aside and imported in one go.
    /// Shared load and rate-confirmation files use the same inbound parser as Android.
    func importInboundText(_ text: String, now: Date = Date()) {
        relayText = text
        let loads = InboundLoadParser.parseAll(text, reference: now)
        if let first = loads.first {
            draft = LoadDraft(parsed: first, fallbackDate: now)
            highlightMissing = !draft.isValid
            return
        }
        parseRelayText(now: now)
    }

    /// Fire-and-forget parse for the Parse button. A newer tap or Clear cancels the older run so a
    /// stale result never overwrites the form (GB-138 1.2).
    func parseRelayText(now: Date = Date()) {
        parseTask?.cancel()
        parseTask = Task { await parseRelayTextAsync(now: now) }
    }

    /// Parses the pasted text and fills the form. Callers that adjust the draft afterwards (document
    /// import sets the delivery date) await this so the parse cannot overwrite their change.
    func parseRelayTextAsync(now: Date = Date()) async {
        parseMessage = nil
        errorMessage = nil
        additionalParsed = []
        highlightMissing = false
        let text = relayText
        let prepared = await Task.detached(priority: .userInitiated) {
            ParserInput.prepare(text)
        }.value
        let results = await Task.detached(priority: .userInitiated) {
            AmazonRelayParser.parseAll(prepared, reference: now)
        }.value
        guard !Task.isCancelled, relayText == text else { return }
        guard let first = results.first else {
            await fillFromPartial(text: prepared, now: now)
            return
        }
        draft = LoadDraft(parsed: first.load, fallbackDate: now)
        additionalParsed = results.dropFirst().map(\.load)
        parseMessage = additionalParsed.isEmpty
            ? String(localized: "relay.parsed.one \(first.tripId)")
            : String(localized: "relay.parsed.many \(results.count)")
    }

    /// Text that is a load but lacks a required piece (no rate yet, no address): fill every field that was found,
    /// leave the rest empty for the driver, and say what is missing instead of rejecting the paste.
    /// Uses the same merge as Android: Relay draft first, then chat, ranked, stop-block and generic readings.
    private func fillFromPartial(text: String, now: Date) async {
        let fields = await Task.detached(priority: .userInitiated) {
            LoadFieldsExtractor.extract(text, reference: now)
        }.value
        guard !Task.isCancelled else { return }
        guard !fields.isEmpty else {
            errorMessage = AmazonRelayParser.diagnose(text).localizedMessage
            return
        }
        let partial = fields.parsedLoad(raw: text)
        draft = LoadDraft(parsed: partial, fallbackDate: now)
        highlightMissing = true
        var missing: [String] = []
        if partial.tripId.isEmpty { missing.append(String(localized: "relay.missing.tripId")) }
        if partial.totalRate <= 0 { missing.append(String(localized: "relay.missing.rate")) }
        if partial.pointA.isEmpty { missing.append(String(localized: "relay.missing.pickup")) }
        if partial.pointB.isEmpty { missing.append(String(localized: "relay.missing.delivery")) }
        parseMessage = String(localized: "relay.parsed.partial \(missing.joined(separator: ", "))")
    }

    func clearRelayText() {
        parseTask?.cancel()
        parseTask = nil
        relayText = ""
        parseMessage = nil
        errorMessage = nil
        additionalParsed = []
        highlightMissing = false
    }

    /// A newly chosen file replaces the form. If it cannot be read, the previous trip is gone
    /// instead of sitting under the new file name (Android C25).
    func replaceWithDocument() {
        clearRelayText()
        draft = LoadDraft()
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

        var toSave = draft
        if !TripID.isValid(toSave.tripId) {
            // Spot and cash loads may have no number yet (GB-138 1.4).
            toSave.tripId = TripID.generateManual(date: toSave.date)
            while repository.exists(tripId: toSave.tripId) {
                toSave.tripId = TripID.generateManual(date: toSave.date)
            }
        }
        do {
            savedLoad = try repository.create(toSave)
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

    /// Duplicate Trip ID answered with Update: the saved load takes the revised rate con, keeping
    /// its finish date, dispute and penalties (GB-138 1.4).
    func updateExisting(using repository: LoadRepository) -> Bool {
        guard let tripId = duplicateTripId else { return false }
        duplicateTripId = nil
        isSaving = true
        defer { isSaving = false }
        do {
            guard let existing = try repository.load(tripId: tripId) else { return false }
            let merged = LoadDraft.mergingRevised(draft, into: LoadDraft(load: existing))
            try repository.update(existing, with: merged)
            savedLoad = existing
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
