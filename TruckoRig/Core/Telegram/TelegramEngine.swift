import Foundation
import UIKit

struct TelegramPollOutcome: Equatable {
    var processed = 0
    var failed = false
    var stop = false
    var delaySeconds: Int64 = 0
    var status = 0
}

/// One long-poll pass: parse updates, pair the chat, and write the journal.
@MainActor
final class TelegramEngine {
    let database: AppDatabase
    let settings: AppSettings
    let prefs: TelegramPrefs
    let session: any TelegramTransport
    var onJournalChanged: ((JournalTables) -> Void)?
    var onStateChanged: (() -> Void)?

    init(database: AppDatabase, settings: AppSettings, prefs: TelegramPrefs, session: any TelegramTransport) {
        self.database = database
        self.settings = settings
        self.prefs = prefs
        self.session = session
    }

    func runOnce(token: String) async -> TelegramPollOutcome {
        let offset = prefs.offset
        let request = TelegramBotAPI.getUpdates(token: token, offset: offset > 0 ? offset : nil, timeoutSeconds: TelegramBotAPI.longPollSeconds)
        let response: TelegramHTTPResponse
        do {
            response = try await session.send(request)
        } catch {
            let message = TelegramRedactor.redact(error.localizedDescription)
            return TelegramPollOutcome(failed: true, stop: TelegramSyncRules.shouldStop(errorMessage: message), delaySeconds: TelegramSyncRules.errorDelaySeconds)
        }
        if let error = TelegramBotAPI.requireOK(method: "getUpdates", status: response.status, body: response.body) {
            let retryAfter = TelegramRetryPolicy.retryAfter(status: response.status, body: response.body)
            return TelegramPollOutcome(
                failed: true,
                stop: TelegramSyncRules.shouldStop(errorMessage: error) || response.status == 401,
                delaySeconds: retryAfter ?? TelegramSyncRules.nextDelaySeconds(status: response.status),
                status: response.status
            )
        }
        prefs.lastCheckAt = Date()
        let batch = TelegramBotAPI.parseUpdates(response.body, requestedOffset: offset > 0 ? offset : nil)
        let (processed, stopped) = await process(batch, from: offset, token: token)
        // A failed update waits 5 s, then 15 s, before its next attempt.
        let poisonDelay = stopped ? TelegramRetryPolicy.poisonRetryDelaySeconds(failures: lastPoisonFailures) : 0
        return TelegramPollOutcome(
            processed: processed,
            delaySeconds: max(
                poisonDelay,
                TelegramSyncRules.delayAfterPoll(processed: processed, updatesNonEmpty: !batch.updates.isEmpty)
            )
        )
    }

    /// Handles one batch in order. A failed update is retried on the next poll; after
    /// `maxPoisonRetries` it is skipped with a reply, so one bad message cannot block the chat.
    /// Returns how many updates were handled and whether the batch stopped at a failure.
    /// Failures counted for the update that stopped the last batch.
    private var lastPoisonFailures = 1

    private func process(_ batch: TelegramUpdateBatch, from offset: Int64, token: String) async -> (Int, Bool) {
        var next = offset
        var processed = 0
        var stopped = false
        for update in batch.updates {
            if update.updateId + 1 <= next { continue }
            // The offset was not confirmed yet, but this update already produced its reply.
            if prefs.isUpdateHandled(update.updateId) {
                next = update.updateId + 1
                prefs.offset = next
                prefs.setPoison(update.updateId, 0)
                continue
            }
            processed += 1
            let failed = await handle(update, token: token)
            if failed {
                let count = prefs.poison(update.updateId) + 1
                prefs.setPoison(update.updateId, count)
                if TelegramSyncRules.shouldDeadLetter(previousFailures: count - 1) {
                    next = update.updateId + 1
                    prefs.offset = next
                    prefs.setPoison(update.updateId, 0)
                    if !update.chatId.isEmpty {
                        await reply(token, update.chatId, TelegramCopy.text("sync_update_skipped_error", language), removeKeyboard: false)
                    }
                } else {
                    lastPoisonFailures = count
                    stopped = true
                    break
                }
            } else {
                next = update.updateId + 1
                prefs.offset = next
                prefs.setPoison(update.updateId, 0)
                // A failed send stays unmarked so the poison retry can run. A success is remembered
                // so a second sync pass does not repeat the reply.
                prefs.markUpdateHandled(update.updateId)
            }
        }
        if !stopped {
            for skipped in batch.unparsedUpdateIds.sorted() where skipped + 1 > next {
                next = skipped + 1
                prefs.offset = next
            }
        }
        return (processed, stopped)
    }

    /// Short poll used by pull-to-refresh and the background task. Timeout stays 0 so this is not the 25-second long poll.
    /// Uses the same retry and skip rules as the long poll, so a failed update is not lost.
    func catchUp(token: String) async -> TelegramPollOutcome {
        let offset = prefs.offset
        let request = TelegramBotAPI.getUpdates(token: token, offset: offset > 0 ? offset : nil, timeoutSeconds: 0)
        do {
            let response = try await session.send(request)
            if TelegramBotAPI.requireOK(method: "getUpdates", status: response.status, body: response.body) != nil {
                return TelegramPollOutcome(failed: true, stop: response.status == 401, status: response.status)
            }
            prefs.lastCheckAt = Date()
            let batch = TelegramBotAPI.parseUpdates(response.body, requestedOffset: offset > 0 ? offset : nil)
            let (processed, stopped) = await process(batch, from: offset, token: token)
            return TelegramPollOutcome(processed: processed, failed: stopped)
        } catch {
            return TelegramPollOutcome(failed: true)
        }
    }

    func applyBranding(token: String, forceName: Bool) async {
        _ = try? await session.send(TelegramBotAPI.deleteWebhook(token))
        if forceName || prefs.nameStamp != TelegramBranding.nameStamp(token) {
            if let response = try? await session.send(TelegramBotAPI.setMyName(token)),
               TelegramBotAPI.requireOK(method: "setMyName", status: response.status, body: response.body) == nil {
                prefs.nameStamp = TelegramBranding.nameStamp(token)
            }
        }
        _ = try? await session.send(TelegramBotAPI.setMyCommands(token))
        for languageCode in TelegramMenu.menuLanguageCodes {
            _ = try? await session.send(TelegramBotAPI.setMyCommands(token, languageCode: languageCode))
        }
        _ = try? await session.send(TelegramBotAPI.setChatMenuButton(token))
        if prefs.photoStamp != TelegramBranding.photoStamp(token), let jpeg = TelegramLogoJPEG.encode() {
            if await session.setProfilePhoto(token: token, jpeg: jpeg) {
                prefs.photoStamp = TelegramBranding.photoStamp(token)
            }
        }
    }

    private var language: TelegramLanguage {
        TelegramLanguage.resolve(appLanguage: settings.language.rawValue, deviceIdentifier: Locale.current.identifier)
    }

    private var week: TruckingWeek { settings.truckingWeek }

    @discardableResult
    private func handle(_ update: TelegramUpdate, token: String) async -> Bool {
        writeFailed = false
        defer { writeFailed = false }
        if update.isEdited {
            // Edits are never re-parsed: answer once with the resend hint, only in the paired chat.
            guard let paired = prefs.chatId, String(paired) == update.chatId else { return false }
            let hint = TelegramCopy.text("sync_edited_message_hint", language)
            return await reply(token, update.chatId, hint, removeKeyboard: false)
        }
        let context = routerContext(for: update.chatId)
        let steps = TelegramRouter.steps(for: update, context: context)
        for step in steps {
            let failed = await perform(step, token: token)
            if failed { return true }
        }
        return false
    }

    private func perform(_ step: TelegramStep, token: String) async -> Bool {
        switch step {
        case .answer(let callbackId, let text):
            _ = try? await session.send(TelegramBotAPI.answerCallback(token: token, callbackId: callbackId, text: text))
        case .send(let chatId, let text):
            if await reply(token, chatId, text, removeKeyboard: true) { return true }
        case .plain(let chatId, let text):
            if await reply(token, chatId, text, removeKeyboard: false) { return true }
        case .markup(let chatId, let text, let markup):
            if await reply(token, chatId, text, removeKeyboard: false, markup: markup) { return true }
        case .typing(let chatId):
            _ = try? await session.send(TelegramBotAPI.sendChatAction(token: token, chatId: chatId))
        case .pair(let chatId):
            prefs.chatId = chatId
            onStateChanged?()
        case .consumeCode(let code):
            if TelegramPairingCode.matches(stored: prefs.pairingCode, candidate: code) {
                prefs.pairingCode = ""
            }
        case .markHint(let chatId):
            var hinted = prefs.hinted
            hinted.insert(chatId)
            prefs.hinted = hinted
        case .stash(let updateId, let chatId, let text, let date):
            var rows = prefs.stash().filter { $0.updateId != updateId }
            rows.append(TelegramStash(updateId: updateId, chatId: chatId, text: text, date: date))
            prefs.setStash(rows)
        case .replay(let chatId):
            if await replay(token, chatId) { return true }
        case .setImport(let chatId, let active):
            var ids = prefs.importing
            if active { ids.insert(chatId) } else { ids.remove(chatId) }
            prefs.importing = ids
        case .setRestore(let chatId, let active):
            prefs.setRestore(chatId, active: active)
        case .clearPending(let chatId):
            prefs.setReceipt(chatId, nil)
            prefs.setPartialLoad(chatId, nil)
            prefs.setLoadReview(chatId, nil)
            prefs.setTeach(chatId, nil)
        case .ingest(let chatId, let text, let date):
            let body = completePartial(chatId, text) ?? ingestReply(text, date: date, fileName: nil, chatId: chatId)
            if await deliverIngest(token, chatId, body) { return true }
        case .importText(let chatId, let text):
            let body = await importReply(text, fileName: nil)
            if await reply(token, chatId, body, removeKeyboard: true) { return true }
        case .restoreText(let chatId, let text, let date):
            prefs.touchRestore(chatId)
            if await reply(token, chatId, restoreReply(text, date: date), removeKeyboard: true) { return true }
        case .fetch(let fetch):
            if await fetchFile(token, fetch) { return true }
        case .undo(let chatId):
            if await reply(token, chatId, undoReply(), removeKeyboard: true) { return true }
        case .setRate(let chatId, let amount):
            if await reply(token, chatId, rateReply(amount), removeKeyboard: true) { return true }
        case .dedup(let chatId):
            if await reply(token, chatId, dedupReply(), removeKeyboard: true) { return true }
        case .export(let chatId):
            if await exportJournal(token, chatId) { return true }
        case .teachStart(let chatId):
            prefs.setTeach(chatId, TelegramTeachDraft(phase: TelegramTeach.document, body: "", tripLabel: ""))
        case .teachContinue(let chatId, let text):
            if await teach(token, chatId, text) { return true }
        case .receipt(let chatId, let data):
            if await receipt(token, chatId, data) { return true }
        }
        return false
    }

    private func routerContext(for chatId: String) -> TelegramRouterContext {
        // Only the tables the router counts; photos, scans and maintenance are not read per update.
        let graph = (try? database.fetchSlice([.loads, .paychecks, .diesel])) ?? AppDatabase.StoredGraph(
            loads: [], paychecks: [], diesel: [], maintenance: [], maintenanceArchive: [],
            photos: [], scans: [], profile: nil, expenses: [], perDiemOverrides: []
        )
        let current = week.currentWeek()
        let weekLoads = graph.loads.filter { $0.weekNumber == current.weekNumber && $0.year == current.year }
        return TelegramRouterContext(
            boundChatId: prefs.chatId,
            hintedChatIds: prefs.hinted,
            importActive: prefs.importing.contains(chatId),
            restoreActive: prefs.restoreIsActive(chatId),
            pendingReceipt: prefs.receipt(chatId) != nil,
            teachPhase: prefs.teach(chatId)?.phase,
            language: language,
            loads: graph.loads.count,
            paychecks: graph.paychecks.count,
            diesel: graph.diesel.count,
            totalLoads: graph.loads.count,
            weekLoads: weekLoads.count,
            weekGross: weekLoads.reduce(0) { $0 + $1.totalRate },
            weekMiles: weekLoads.reduce(0) { $0 + $1.totalMiles },
            measurementSystem: settings.measurementSystem,
            pairingCode: prefs.pairingCode,
            pairingWindowOpen: prefs.pairingWindowOpen()
        )
    }

    /// `true` when Telegram did not accept the message, so the update can be retried.
    @discardableResult
    private func reply(_ token: String, _ chatId: String, _ text: String, removeKeyboard: Bool, markup: String? = nil) async -> Bool {
        // A journal write failed while building this reply. Say nothing and let the update be retried,
        // instead of telling the driver it was saved (or was a duplicate).
        if writeFailed { return true }
        guard !chatId.isEmpty, !text.isEmpty else { return false }
        let markup = markup ?? (removeKeyboard ? TelegramMenu.removeKeyboardJSON : nil)
        let request = TelegramBotAPI.sendMessage(token: token, chatId: chatId, text: text, replyMarkup: markup)
        var attempt = 0
        while true {
            var status: Int?
            var retryAfter: Int64?
            do {
                let response = try await session.send(request)
                status = response.status
                let failure = TelegramBotAPI.requireOK(
                    method: "sendMessage", status: response.status, body: response.body
                )
                if failure == nil {
                    return false
                }
                retryAfter = TelegramRetryPolicy.retryAfter(status: response.status, body: response.body)
            } catch {
                // Network error: retry with backoff.
            }
            guard let delay = TelegramRetryPolicy.sendRetryDelay(
                attempt: attempt, status: status, retryAfter: retryAfter
            ) else {
                return true
            }
            attempt += 1
            try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
        }
    }

    private func deliverIngest(_ token: String, _ chatId: String, _ body: String) async -> Bool {
        if let markup = pendingReviewMarkup {
            pendingReviewMarkup = nil
            return await reply(token, chatId, body, removeKeyboard: false, markup: markup)
        }
        if let draft = pendingDraft {
            prefs.setReceipt(chatId, draft)
            pendingDraft = nil
            let markup = TelegramReceiptData.amountPicker(
                yes: TelegramCopy.text("sync_paycheck_confirm_yes", language),
                typeOwn: TelegramCopy.text("sync_amount_type_own", language),
                cancel: TelegramCopy.text("common_cancel", language)
            )
            return await reply(token, chatId, body, removeKeyboard: false, markup: markup)
        }
        return await reply(token, chatId, body, removeKeyboard: true)
    }

    /// A short reply to "still missing: …" fills the next field; the load is saved once nothing is missing.
    /// `nil` when there is no open partial load or the text is a new message.
    private func completePartial(_ chatId: String, _ text: String) -> String? {
        guard let open = prefs.partialLoad(chatId) else { return nil }
        let filled: TelegramPartialDraft
        switch IncompleteLoadFill.classify(open, reply: text) {
        case .filled(let draft):
            filled = draft
        case .invalid:
            // A typo ("abc" for the rate) keeps what the driver already sent and asks again.
            let typos = (open.invalidReplies ?? 0) + 1
            guard typos <= IncompleteLoadFill.maxInvalidReplies else {
                prefs.setPartialLoad(chatId, nil)
                return nil
            }
            var kept = open
            kept.invalidReplies = typos
            prefs.setPartialLoad(chatId, kept)
            return partialPrompt(kept)
        case .notAnswer:
            prefs.setPartialLoad(chatId, nil)
            return nil
        }
        if filled.missingKeys.isEmpty {
            let body = saveLoads([filled.load], raw: filled.raw)
            // Keep the draft when the save failed, so the retried update can finish it.
            if !writeFailed { prefs.setPartialLoad(chatId, nil) }
            return body
        }
        prefs.setPartialLoad(chatId, filled)
        let labels = filled.missingKeys.map { TelegramIngest.fieldLabel($0, language) }.joined(separator: ", ")
        return TelegramCopy.text("sync_load_found_partial", language, TelegramIngest.foundSummary(filled.load), labels)
    }

    /// "Found: … Still missing: …" for an open partial load.
    private func partialPrompt(_ draft: TelegramPartialDraft) -> String {
        let labels = draft.missingKeys.map { TelegramIngest.fieldLabel($0, language) }.joined(separator: ", ")
        return TelegramCopy.text("sync_load_found_partial", language, TelegramIngest.foundSummary(draft.load), labels)
    }

    private func ingestReply(_ text: String, date: Int64?, fileName: String?, chatId: String? = nil) -> String {
        UserBrokerTemplates.current = prefs.brokerTemplates
        pendingDraft = nil
        pendingReviewMarkup = nil
        pendingIngestDate = date
        pendingIngestFile = fileName
        let reference = date.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? Date()
        switch TelegramIngest.decide(text, fileName: fileName, reference: reference) {
        case .saveLoads(let loads):
            // A doubtful rate per mile or dates: ask «Да / Править» before writing the journal.
            let flags = TelegramLoadReview.blockingFlags(loads, text: text, reference: reference)
            if let chatId, !flags.isEmpty, let load = loads.first {
                let review = TelegramLoadReviewDraft(
                    raw: text, date: date, fileName: fileName,
                    draft: TelegramPartialDraft(fields: LoadFields(load), raw: text), flags: flags
                )
                prefs.setLoadReview(chatId, review)
                pendingReviewMarkup = TelegramLoadReview.keyboard(language)
                return TelegramLoadReview.message(review, language)
            }
            return saveLoads(loads, raw: text, chatId: chatId)
        case .missingFields(let fields):
            let labels = fields.map { TelegramIngest.fieldLabel($0, language) }.joined(separator: ", ")
            return TelegramCopy.text("sync_load_missing_fields", language, labels)
        case .partialLoad(let found, let missing, let draft):
            if let chatId { prefs.setPartialLoad(chatId, draft) }
            let labels = missing.map { TelegramIngest.fieldLabel($0, language) }.joined(separator: ", ")
            return TelegramCopy.text("sync_load_found_partial", language, found, labels)
        case .confirm(let kind, let amount, let gallons, let price, let location, let driver, let weekHint):
            prefsRememberConfirm(kind: kind, amount: amount, text: text, date: date, gallons: gallons, price: price, location: location, driver: driver, weekHint: weekHint, fileName: fileName)
            return confirmAsk(kind: kind, amount: amount)
        case .confirmRateParts(let labeled, let parts):
            prefsRememberConfirm(
                kind: "rate-parts", amount: labeled, text: text, date: date,
                gallons: nil, price: nil, location: nil, driver: nil, weekHint: nil, fileName: fileName
            )
            return TelegramCopy.text(
                "sync_rate_parts_ask",
                language,
                TelegramFigures.money(labeled),
                TelegramFigures.money(parts)
            )
        case .paycheckAmountMissing:
            return TelegramCopy.text("sync_paycheck_amount_missing", language)
        case .unrecognized:
            return TelegramCopy.text("sync_parse_unrecognized", language)
        }
    }

    private func prefsRememberConfirm(kind: String, amount: Double?, text: String, date: Int64?, gallons: Double?, price: Double?, location: String?, driver: String?, weekHint: String?, fileName: String?) {
        // The chat id is applied by the caller through the draft keyed later. Stored inside receipt() by the perform path.
        pendingDraft = TelegramReceiptDraft(
            kind: kind, amount: amount, text: text, awaitingTyped: amount == nil, date: date,
            gallons: gallons, pricePerGallon: price, location: location, driverName: driver,
            weekHint: weekHint, fileName: fileName
        )
    }

    private var pendingDraft: TelegramReceiptDraft?
    /// Inline «Да / Править» buttons for the reply `ingestReply` just built.
    private var pendingReviewMarkup: String?
    private var pendingIngestDate: Int64?
    private var pendingIngestFile: String?
    private var pendingPaycheckDuplicateWeek: Int?
    private var forcePaycheck = false
    /// Set when a journal write fails while handling the current update. See `reply`.
    private var writeFailed = false

    private func confirmAsk(kind: String, amount: Double?) -> String {
        guard let amount, amount > 0 else { return TelegramCopy.text("sync_amount_type_prompt", language) }
        let formatted = TelegramFigures.plainGrouped(amount)
        if kind == "diesel" || kind == "def" {
            return TelegramCopy.text("sync_diesel_save_ask", language, formatted)
        }
        return TelegramCopy.text("sync_paycheck_confirm_ask", language, formatted)
    }

    /// «Да» saves the load as read; «Править» asks for the doubtful rate again (or points to the app for dates).
    private func loadReview(_ token: String, _ chatId: String, _ data: String) async -> Bool {
        // The receipt-expired line is only for a receipt draft that aged out. A load review that
        // was just saved, or was never opened, is not that draft. Saying so after «Да» repeated
        // the message on every extra tap and every extra sync pass.
        guard let review = prefs.loadReview(chatId) else { return false }
        if data == TelegramLoadReview.yes {
            let reference = review.date.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? Date()
            var loads = [review.draft.load]
            let again = TelegramIngest.decide(review.raw, fileName: review.fileName, reference: reference)
            if case .saveLoads(let parsed) = again { loads = parsed }
            let body = saveLoads(loads, raw: review.raw, chatId: chatId)
            // On a failed write the review stays, so the retried tap can still save it.
            if !writeFailed { prefs.setLoadReview(chatId, nil) }
            return await reply(token, chatId, body, removeKeyboard: true)
        }
        prefs.setLoadReview(chatId, nil)
        if let draft = TelegramLoadReview.editDraft(review) {
            prefs.setPartialLoad(chatId, draft)
            return await reply(token, chatId, partialPrompt(draft), removeKeyboard: true)
        }
        let hint = TelegramCopy.text("sync_load_review_dates_hint", language)
        return await reply(token, chatId, hint, removeKeyboard: true)
    }

    private func replaceConfirm(_ token: String, _ chatId: String, _ data: String) async -> Bool {
        guard let pending = prefs.replace(chatId) else { return false }
        prefs.setReplace(chatId, nil)
        if TelegramReplaceConfirm.isExpired(pending) {
            return await reply(token, chatId, TelegramCopy.text("sync_replace_expired", language), removeKeyboard: true)
        }
        if data == TelegramReplaceConfirm.keep {
            return await reply(
                token, chatId, TelegramCopy.text("sync_replace_kept", language, pending.tripId), removeKeyboard: true
            )
        }
        let reference = pending.date.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? Date()
        guard case .saveLoads(let loads) = TelegramIngest.decide(
            pending.raw, fileName: pending.fileName, reference: reference
        ), let load = loads.first(where: { TripID.normalize($0.tripId) == TripID.normalize(pending.tripId) }) else {
            return await reply(
                token, chatId, TelegramCopy.text("sync_parse_unrecognized", language), removeKeyboard: true
            )
        }
        let repository = LoadRepository(database: database, week: week) { [weak self] tables in
            self?.onJournalChanged?(tables)
        }
        do {
            guard let existing = try repository.load(tripId: TripID.normalize(pending.tripId)) else {
                return await reply(
                    token, chatId, TelegramCopy.text("sync_parse_unrecognized", language), removeKeyboard: true
                )
            }
            try repository.update(existing, with: LoadDraft(parsed: load))
            prefs.lastLoadId = existing.id.uuidString
            prefs.lastLoadTrip = existing.tripId
        } catch {
            noteWriteFailure(error)
            return false
        }
        let head = TelegramCopy.text("load_replaced", language, pending.tripId)
        let body = TelegramIngest.savedLoadReply(
            load, added: true, language: language, system: settings.measurementSystem
        )
        return await reply(token, chatId, head + "\n" + body, removeKeyboard: true)
    }

    private func savePaycheckAnyway(_ token: String, _ chatId: String) async -> Bool {
        guard case .ready(let draft) = prefs.lookupReceipt(chatId), draft.kind == "paycheck",
              let amount = draft.amount, amount > 0 else { return false }
        forcePaycheck = true
        let body = writeReceipt(draft, amount: amount)
        forcePaycheck = false
        if !writeFailed { prefs.setReceipt(chatId, nil) }
        return await reply(token, chatId, body, removeKeyboard: true)
    }

    private func noteWriteFailure(_ error: Error) {
        writeFailed = true
        AppLog.persistence.error("Telegram journal write failed: \(error.localizedDescription, privacy: .public)")
    }

    private func saveLoads(_ loads: [ParsedLoad], raw: String, chatId: String? = nil) -> String {
        let repository = LoadRepository(database: database, week: week) { [weak self] tables in
            self?.onJournalChanged?(tables)
        }
        var lines: [String] = []
        repository.batch {
        for load in loads {
            let draft = LoadDraft(parsed: load)
            do {
                let saved = try repository.create(draft)
                prefs.lastLoadId = saved.id.uuidString
                prefs.lastLoadTrip = saved.tripId
                lines.append(TelegramIngest.savedLoadReply(load, added: true, language: language, system: settings.measurementSystem))
            } catch LoadRepositoryError.duplicateTripId {
                // Same Trip ID with different fields: ask Replace / Keep old instead of silently skipping.
                if let chatId, loads.count == 1,
                   let existing = (try? repository.load(tripId: TripID.normalize(load.tripId))) ?? nil,
                   TelegramReplaceConfirm.differs(
                       existing: .init(
                           totalRate: existing.totalRate, totalMiles: existing.totalMiles,
                           pointA: existing.pointA, pointB: existing.pointB
                       ),
                       incoming: load
                   ) {
                    prefs.setReplace(
                        chatId,
                        TelegramReplaceDraft(
                            tripId: existing.tripId, raw: raw, date: pendingIngestDate, fileName: pendingIngestFile
                        )
                    )
                    pendingReviewMarkup = TelegramReplaceConfirm.keyboard(language)
                    lines.append(TelegramCopy.text("sync_replace_confirm", language, existing.tripId))
                    continue
                }
                lines.append(TelegramIngest.duplicateReply(load.tripId, language))
            } catch {
                // Not a duplicate: the journal did not take the row. Retry the update instead of
                // telling the driver the load is already there.
                writeFailed = true
                AppLog.persistence.error("Telegram load save failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        }
        _ = raw
        return lines.joined(separator: "\n\n")
    }

    private func importReply(_ text: String, fileName: String?) async -> String {
        let started = Date()
        // Splitting and parsing a chat export is the slow part; keep it off the main actor.
        let loads = await Task.detached(priority: .userInitiated) {
            if TelegramFiles.isCSV(name: fileName, mime: nil) || TelegramExportText.looksLikeCSV(text) {
                return TelegramExportText.csvLoads(text)
            }
            let messages: [TelegramExportMessage]
            if let fileName, TelegramFiles.isHTML(fileName, mime: nil) || TelegramExportText.isHTMLExport(text) {
                messages = TelegramExportText.htmlMessages(text)
            } else if let fileName, TelegramFiles.isJSON(fileName, mime: nil) || TelegramExportText.isJSONExport(text) {
                messages = TelegramExportText.jsonMessages(text)
            } else {
                messages = [TelegramExportMessage(text: text, reference: nil)]
            }
            return TelegramExportText.loads(in: messages)
        }.value
        let cap = (fileName?.lowercased().hasSuffix(".json") == true) ? TelegramBotAPI.jsonImportMaxLoads : TelegramBotAPI.importMaxLoads
        if loads.count > cap {
            return TelegramCopy.text("sync_import_too_many", language, String(loads.count), String(cap))
        }
        if loads.isEmpty { return TelegramCopy.text("sync_import_nothing_found", language) }
        if Date().timeIntervalSince(started) > 30 {
            return TelegramCopy.text("sync_import_timeout", language, "30")
        }
        let repository = LoadRepository(database: database, week: week) { [weak self] tables in
            self?.onJournalChanged?(tables)
        }
        let outcome = repository.importParsed(loads)
        let elapsed = Int(Date().timeIntervalSince(started) * 1000)
        return [
            TelegramCopy.text("sync_import_done_title", language),
            TelegramCopy.text("sync_import_result_header", language),
            TelegramCopy.text("sync_import_found", language, String(loads.count)),
            TelegramCopy.text("sync_import_added", language, String(outcome.imported.count)),
            TelegramCopy.text("sync_import_skipped", language, String(outcome.duplicates.count)),
            outcome.duplicates.isEmpty ? "" : TelegramCopy.text("sync_import_reason_duplicate", language),
            TelegramCopy.text("sync_import_failed", language, String(outcome.rejected.count)),
            outcome.rejected.isEmpty ? "" : TelegramCopy.text("sync_import_reason_invalid", language),
            TelegramCopy.text("sync_import_duration", language, String(elapsed)),
        ].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private func restoreReply(_ text: String, date: Int64?) -> String {
        let reference = date.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? Date()
        guard MessageClassifier.isLoadLike(text) else {
            return TelegramCopy.text("sync_restore_manual_not_load", language)
        }
        let loads = LoadMessageParser.parseAll(text, reference: reference)
        if loads.isEmpty { return TelegramCopy.text("sync_restore_manual_not_load", language) }
        let system = settings.measurementSystem
        let distance = MeasurementUnits.displayDistance(loads[0].totalMiles, system: system)
        let addedKey = system == .kilometers ? "sync_restore_manual_added_km" : "sync_restore_manual_added"
        return saveLoads(loads, raw: text).replacingOccurrences(
            of: TelegramCopy.text("load_added", language, loads[0].tripId),
            with: TelegramCopy.text(
                addedKey,
                language,
                loads[0].tripId,
                TelegramFigures.miles(distance),
                TelegramFigures.plainGrouped(loads[0].totalRate)
            )
        )
    }

    private func undoReply() -> String {
        guard let load = lastLoad() else {
            prefs.lastLoadId = nil
            prefs.lastLoadTrip = nil
            return TelegramCopy.text("sync_load_undo_none", language)
        }
        _ = try? database.delete(load)
        prefs.lastLoadId = nil
        prefs.lastLoadTrip = nil
        onJournalChanged?([.loads, .photos, .scans])
        return TelegramCopy.text("sync_load_undo_done", language, load.tripId)
    }

    private func rateReply(_ amount: Double) -> String {
        guard let load = lastLoad() else {
            prefs.lastLoadId = nil
            prefs.lastLoadTrip = nil
            return TelegramCopy.text("sync_load_undo_none", language)
        }
        load.totalRate = amount
        load.updatedAt = Date()
        load.refreshDerivedFields(week: week)
        try? database.save(load)
        onJournalChanged?(.loads)
        let detail = TelegramLoadReply.detail(
            rate: load.totalRate,
            miles: load.totalMiles,
            origin: load.pointA ?? "",
            destination: load.pointB ?? "",
            system: settings.measurementSystem
        )
        return TelegramCopy.text("sync_load_rate_updated", language, load.tripId, detail)
    }

    private func lastLoad() -> Load? {
        let loads = (try? database.loads()) ?? []
        if let id = prefs.lastLoadId, let uuid = UUID(uuidString: id), let load = loads.first(where: { $0.id == uuid }) {
            return load
        }
        if let trip = prefs.lastLoadTrip {
            return loads.first { $0.tripId == TripID.normalize(trip) }
        }
        return nil
    }

    private func dedupReply() -> String {
        let started = Date()
        let loads = (try? database.loads()) ?? []
        var keep: [String: Load] = [:]
        var removed: [String] = []
        for load in loads {
            let key = TripID.normalize(load.tripId)
            if let existing = keep[key] {
                let drop = existing.updatedAt >= load.updatedAt ? load : existing
                let stay = drop.id == load.id ? existing : load
                keep[key] = stay
                _ = try? database.delete(drop)
                removed.append(drop.tripId)
            } else {
                keep[key] = load
            }
        }
        var payRemoved = 0
        var seenPay: Set<String> = []
        for paycheck in (try? database.fetchGraph().paychecks) ?? [] {
            let key = "\(paycheck.year)-\(paycheck.weekNumber)"
            if seenPay.contains(key) {
                try? database.delete(paycheck)
                payRemoved += 1
            } else {
                seenPay.insert(key)
            }
        }
        var dieselRemoved = 0
        var seenFuel: Set<String> = []
        for fill in (try? database.fetchGraph().diesel) ?? [] {
            let key = TelegramFingerprint.dieselDedupKey(
                id: fill.id,
                rawText: fill.rawText,
                salt: fill.sourceFileName,
                date: fill.date,
                totalCost: fill.totalCost,
                gallons: fill.gallons
            )
            if seenFuel.contains(key) {
                try? database.delete(fill)
                dieselRemoved += 1
            } else {
                seenFuel.insert(key)
            }
        }
        var changed: JournalTables = []
        if !removed.isEmpty { changed.formUnion([.loads, .photos, .scans]) }
        if payRemoved > 0 { changed.insert(.paychecks) }
        if dieselRemoved > 0 { changed.insert(.diesel) }
        if !changed.isEmpty { onJournalChanged?(changed) }
        let elapsed = Int(Date().timeIntervalSince(started) * 1000)
        return TelegramDedupReport.text(
            loadsScanned: loads.count,
            loadsRemoved: removed.count,
            paychecksRemoved: payRemoved,
            dieselRemoved: dieselRemoved,
            removedTrips: removed,
            elapsedMs: elapsed,
            language: language
        )
    }

    private func teach(_ token: String, _ chatId: String, _ text: String) async -> Bool {
        guard var draft = prefs.teach(chatId) else { return false }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("/") {
            prefs.setTeach(chatId, nil)
            return false
        }
        let move = TelegramTeach.advance(phase: draft.phase, body: draft.body, tripLabel: draft.tripLabel, reply: text)
        if move.saved {
            prefs.setTeach(chatId, nil)
            let taught = TaughtBrokerTemplate(tripLabel: move.tripLabel, rateLabel: move.rateLabel)
            let stored = UserBrokerTemplates.adding(taught, to: prefs.brokerTemplates)
            prefs.brokerTemplates = stored
            UserBrokerTemplates.current = stored
            let message = TelegramCopy.text("sync_teach_saved", language, move.tripLabel, move.rateLabel)
            return await reply(token, chatId, message, removeKeyboard: true)
        }
        draft.phase = move.phase
        draft.body = move.body
        draft.tripLabel = move.tripLabel
        prefs.setTeach(chatId, draft)
        return await reply(token, chatId, TelegramCopy.text(move.messageKey, language), removeKeyboard: true)
    }

    /// One announcement per expired draft. Repeated taps, and a second sync pass that sees the same draft, stay quiet.
    private func announceExpiredReceipt(_ token: String, _ chatId: String, savedAtMillis: Int64) async -> Bool {
        guard prefs.claimExpiredReceiptNotice(chatId: chatId, savedAtMillis: savedAtMillis) else { return false }
        return await reply(token, chatId, TelegramCopy.text("sync_receipt_expired", language), removeKeyboard: true)
    }

    private func receipt(_ token: String, _ chatId: String, _ data: String) async -> Bool {
        if TelegramLoadReview.isCallback(data) { return await loadReview(token, chatId, data) }
        if TelegramReplaceConfirm.isCallback(data) { return await replaceConfirm(token, chatId, data) }
        if data == TelegramPaycheckSaveAnyway.callback { return await savePaycheckAnyway(token, chatId) }
        if data == TelegramReceiptData.cancel {
            prefs.setReceipt(chatId, nil)
            return await reply(token, chatId, TelegramCopy.text("sync_receipt_cancelled", language), removeKeyboard: true)
        }
        var draft: TelegramReceiptDraft
        switch prefs.lookupReceipt(chatId) {
        case .ready(let ready):
            draft = ready
        case .expired(let savedAtMillis):
            return await announceExpiredReceipt(token, chatId, savedAtMillis: savedAtMillis)
        case .missing:
            // A button with no draft is not a new load and not an expiry.
            return false
        }
        if data == TelegramReceiptData.typeAmount {
            draft.awaitingTyped = true
            prefs.setReceipt(chatId, draft)
            return await reply(token, chatId, TelegramCopy.text("sync_amount_type_prompt", language), removeKeyboard: true)
        }
        if let amount = TelegramReceiptData.parseAmount(data) {
            draft.amount = amount
            draft.awaitingTyped = false
        } else if data == TelegramReceiptData.load {
            draft.kind = "load"
        } else if data == TelegramReceiptData.diesel {
            draft.kind = "diesel"
        } else if data == TelegramReceiptData.def {
            draft.kind = "def"
        } else if data == TelegramReceiptData.paycheck || data == TelegramReceiptData.confirm {
            if draft.kind == "unknown" { draft.kind = "paycheck" }
        }
        if draft.kind == "rate-parts" {
            let reference = draft.date.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? Date()
            var loads = InboundLoadParser.parseAll(draft.text, fileName: draft.fileName, reference: reference)
            if TelegramReceiptData.parseAmount(data) != nil, let amount = draft.amount, !loads.isEmpty {
                loads[0].totalRate = amount
            }
            let replyText = loads.isEmpty
                ? TelegramCopy.text("sync_receipt_load_parse_failed", language)
                : saveLoads(loads, raw: draft.text)
            if !writeFailed { prefs.setReceipt(chatId, nil) }
            return await reply(token, chatId, replyText, removeKeyboard: true)
        }
        if draft.kind == "load" {
            let reference = draft.date.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? Date()
            let loads = LoadMessageParser.parseAll(draft.text, reference: reference)
            let replyText = loads.isEmpty
                ? TelegramCopy.text("sync_receipt_load_parse_failed", language)
                : saveLoads(loads, raw: draft.text)
            // On a failed write the draft stays, so the retried button press can still save it.
            if !writeFailed { prefs.setReceipt(chatId, nil) }
            return await reply(token, chatId, replyText, removeKeyboard: true)
        }
        guard let amount = draft.amount, amount > 0 else {
            draft.awaitingTyped = true
            prefs.setReceipt(chatId, draft)
            return await reply(token, chatId, TelegramCopy.text("sync_amount_type_prompt", language), removeKeyboard: true)
        }
        pendingPaycheckDuplicateWeek = nil
        let body = writeReceipt(draft, amount: amount)
        if let week = pendingPaycheckDuplicateWeek {
            pendingPaycheckDuplicateWeek = nil
            _ = week
            return await reply(
                token, chatId, body, removeKeyboard: false, markup: TelegramPaycheckSaveAnyway.keyboard(language)
            )
        }
        if !writeFailed { prefs.setReceipt(chatId, nil) }
        return await reply(token, chatId, body, removeKeyboard: true)
    }

    private func writeReceipt(_ draft: TelegramReceiptDraft, amount: Double) -> String {
        let date = draft.date.map { Date(timeIntervalSince1970: TimeInterval($0)) } ?? Date()
        let ref = week.week(for: date)
        let finance = FinanceRepository(database: database, week: week) { [weak self] tables in
            self?.onJournalChanged?(tables)
        }
        if draft.kind == "paycheck" {
            let existing = ((try? database.fetchGraph().paychecks) ?? []).contains { $0.weekNumber == ref.weekNumber && $0.year == ref.year }
            if existing && !forcePaycheck {
                // Keep the draft so Save anyway can write the second paycheck for this week.
                pendingPaycheckDuplicateWeek = ref.weekNumber
                return TelegramCopy.text("sync_paycheck_exists", language, String(ref.weekNumber))
            }
            do {
                // Keep the statement fields the parser reads (gross, deductions, miles, carrier).
                let parsed = PaycheckTextParser.parse(draft.text, fileName: draft.fileName)
                _ = try finance.addPaycheck(FinanceRepository.PaycheckInput(
                    amount: amount,
                    date: date,
                    company: parsed?.company,
                    notes: nil,
                    grossAmount: parsed?.grossAmount,
                    driverName: draft.driverName,
                    rawText: draft.text,
                    sourceFileName: draft.fileName,
                    deductions: parsed?.deductionsAmount,
                    miles: parsed?.miles,
                    settlementDate: parsed?.settlementDate.flatMap { PaycheckDates.day(fromISO: $0) }
                ))
            } catch {
                noteWriteFailure(error)
            }
            return TelegramCopy.text("sync_last_paycheck", language, TelegramFigures.plainGrouped(amount), String(ref.weekNumber))
        }
        let salt = draft.kind == "def" ? "def" : nil
        let fingerprint = TelegramFingerprint.diesel(draft.text, salt: salt)
        let fills = (try? database.fetchGraph().diesel) ?? []
        let sameText = fills.contains {
            TelegramFingerprint.diesel($0.rawText ?? "", salt: $0.sourceFileName == "def" ? "def" : nil) == fingerprint
        }
        // Camera scan first, then the same receipt sent to the bot: same total on the same or next day.
        // Same rule as the scanner warning and Android `TelegramJournalIngest.isDuplicateFill`.
        let saved = fills.map {
            SavedAmount(id: $0.id.uuidString, date: $0.fillDateISO, totalCents: Int64(($0.totalCost * 100).rounded()))
        }
        let sameTotal = ScanDuplicateGuard.find(
            date: FinanceDate.of(date: date).iso,
            totalCents: Int64((amount * 100).rounded()),
            saved: saved
        ) != nil
        if sameText || sameTotal { return TelegramCopy.text("sync_duplicate_diesel", language) }
        let gallons = draft.gallons ?? 0
        let price = draft.pricePerGallon ?? (gallons > 0 ? amount / gallons : 0)
        do {
            _ = try finance.addDiesel(
                gallons: gallons,
                totalCost: amount,
                pricePerGallon: price,
                location: draft.location,
                state: nil,
                date: date,
                odometer: nil,
                rawText: draft.text,
                sourceFileName: salt
            )
        } catch {
            noteWriteFailure(error)
        }
        let key = draft.kind == "def" ? "sync_last_def" : "sync_last_diesel"
        return TelegramCopy.text(key, language, TelegramFigures.plainGrouped(amount), String(ref.weekNumber))
    }

    private func fetchFile(_ token: String, _ fetch: TelegramFetch) async -> Bool {
        if let size = fetch.size, size > TelegramBotAPI.maxDownloadBytes {
            let limit = Int(TelegramBotAPI.maxDownloadBytes / (1024 * 1024))
            return await reply(token, fetch.chatId, TelegramCopy.text("sync_import_file_too_large", language, String(limit)), removeKeyboard: true)
        }
        let data: Data
        do {
            data = try await session.download(token: token, fileId: fetch.fileId)
        } catch {
            // A download or network failure is infrastructure, not a parse miss. Leave the update
            // unmarked so the poll retries it, then dead-letters with sync_update_skipped_error.
            return true
        }
        if fetch.bulk || TelegramFiles.isHTML(fetch.fileName, mime: fetch.mime) || TelegramFiles.isJSON(fetch.fileName, mime: fetch.mime) || TelegramFiles.isExportText(name: fetch.fileName, mime: fetch.mime) {
            let text = String(decoding: data, as: UTF8.self)
            let body = await importReply(text, fileName: fetch.fileName)
            return await reply(token, fetch.chatId, body, removeKeyboard: true)
        }
        // A fleet diesel spreadsheet is saved as fills, like the Files import.
        if let dieselReply = dieselSpreadsheetReply(data, fileName: fetch.fileName, mime: fetch.mime) {
            return await reply(token, fetch.chatId, dieselReply, removeKeyboard: true)
        }
        // PDF / DOCX / XLSX go through the same reader the Files import uses
        // (Android parity).
        if let documentText = await Self.documentText(data, fileName: fetch.fileName, mime: fetch.mime) {
            guard !documentText.isEmpty else {
                return await reply(
                    token, fetch.chatId, TelegramCopy.text("sync_parse_unrecognized", language), removeKeyboard: true
                )
            }
            let body = ingestReply(documentText, date: fetch.date, fileName: fetch.fileName, chatId: fetch.chatId)
            return await deliverIngest(token, fetch.chatId, body)
        }
        if let image = UIImage(data: data), let recognition = await OCRService.recognizeText(in: image), !recognition.text.isEmpty {
            let body = ingestReply(recognition.text, date: fetch.date, fileName: fetch.fileName, chatId: fetch.chatId)
            return await deliverIngest(token, fetch.chatId, body)
        }
        if let text = TextDecoding.decode(data, latin1Fallback: false),
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let body = ingestReply(text, date: fetch.date, fileName: fetch.fileName, chatId: fetch.chatId)
            return await deliverIngest(token, fetch.chatId, body)
        }
        return await reply(
            token, fetch.chatId, TelegramCopy.text("sync_parse_unrecognized", language), removeKeyboard: true
        )
    }

    private func replay(_ token: String, _ chatId: String) async -> Bool {
        let rows = prefs.stash().filter { $0.chatId == chatId && TelegramRestorable.isData($0.text) }
        guard !rows.isEmpty else { return false }
        // Leave the stash in place until each row is saved and its reply is delivered.
        // Clearing it first drops every later trip if the network fails on the first one.
        for row in rows {
            let text = ingestReply(row.text, date: row.date, fileName: nil)
            if writeFailed { return true }
            if await deliverIngest(token, chatId, text) { return true }
            let done = row.updateId
            prefs.setStash(prefs.stash().filter { $0.updateId != done })
        }
        return await reply(token, chatId, TelegramCopy.text("sync_unpaired_replayed", language, String(rows.count)), removeKeyboard: true)
    }

    /// Saves the fills of a diesel spreadsheet. Nil when the file is not a diesel spreadsheet.
    private func dieselSpreadsheetReply(_ data: Data, fileName: String?, mime: String?) -> String? {
        let name = (fileName ?? "").lowercased()
        let type = (mime ?? "").lowercased()
        guard name.hasSuffix(".xlsx") || type.contains("spreadsheetml") else { return nil }
        guard let rows = try? DieselWorkbook.rows(from: data),
              let parsed = try? DieselSpreadsheetParser.parse(
                  rows: rows,
                  fileName: fileName ?? "diesel",
                  week: settings.dieselWeek,
                  metricFallback: settings.measurementSystem == .kilometers
              ), !parsed.fills.isEmpty else { return nil }
        let week = settings.dieselWeek
        let fallback = week.startDate(of: WeekRef(weekNumber: parsed.weekNumber, year: parsed.year)) ?? Date()
        let existing = (try? database.fetchGraph().diesel) ?? []
        let known = Set(existing.compactMap { $0.rawText })
        let fresh = parsed.fills.filter { !known.contains($0.rawLine) }.map { fill in
            Diesel(
                gallons: fill.gallons ?? 0,
                totalCost: fill.totalAmount,
                pricePerGallon: fill.pricePerGallon ?? 0,
                location: fill.location,
                date: DieselSpreadsheetParser.transactionDate(fill.transactionDate, week: week, fallback: fallback),
                discountPricePerGallon: fill.discountPricePerGallon,
                rawText: fill.rawLine,
                sourceFileName: parsed.fileName
            )
        }
        if fresh.isEmpty {
            return TelegramCopy.text("sync_diesel_sheet_no_new", language)
        }
        let finance = FinanceRepository(database: database, week: week) { [weak self] tables in
            self?.onJournalChanged?(tables)
        }
        do {
            try finance.importDiesel(removing: [], fills: fresh)
        } catch {
            noteWriteFailure(error)
            return ""
        }
        return TelegramCopy.text("sync_diesel_sheet_saved", language, String(fresh.count))
    }

    /// Text of a PDF, Word or Excel document sent to the bot. `nil` when the file is not one of those.
    /// A PDF without a text layer is rendered page by page and read with OCR, like Android.
    static func documentText(_ data: Data, fileName: String?, mime: String?) async -> String? {
        let name = (fileName ?? "").lowercased()
        let type = (mime ?? "").lowercased()
        let isPDF = name.hasSuffix(".pdf") || type.contains("pdf") || data.starts(with: Array("%PDF".utf8))
        let isOffice = name.hasSuffix(".docx") || name.hasSuffix(".xlsx")
            || type.contains("wordprocessingml") || type.contains("spreadsheetml")
        guard isPDF || isOffice else { return nil }
        let ext = isPDF ? "pdf" : (name.hasSuffix(".xlsx") || type.contains("spreadsheetml") ? "xlsx" : "docx")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tg-doc-\(UUID().uuidString).\(ext)")
        defer { try? FileManager.default.removeItem(at: url) }
        if (try? data.write(to: url)) != nil, let text = try? LoadDocumentText.read(url: url), !text.isEmpty {
            if !isPDF || text.count >= 40 { return text }
        }
        guard isPDF else { return "" }
        var pages: [String] = []
        for image in ScanPDFWriter.ocrPageImages(data: data) {
            if let recognition = await OCRService.recognizeText(in: image), !recognition.text.isEmpty {
                pages.append(recognition.text)
            }
        }
        return pages.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `/export`: sends the journal as a CSV document with the "TruckoRig load export from <date>" caption.
    private func exportJournal(_ token: String, _ chatId: String) async -> Bool {
        let loads = ((try? database.fetchSlice([.loads]))?.loads ?? []).sorted { $0.date < $1.date }
        guard !loads.isEmpty else {
            let empty = TelegramCopy.text("sync_export_no_loads", language)
            return await reply(token, chatId, empty, removeKeyboard: true)
        }
        let records = loads.map { load in
            LoadCSVRecord(
                tripId: load.tripId,
                date: DateUtils.isoDay(load.date),
                pointA: load.pointA ?? "",
                pointB: load.pointB ?? "",
                totalRate: load.totalRate,
                totalMiles: load.drivenMiles,
                stopCount: load.stopCount,
                weekNumber: load.weekNumber,
                year: load.year,
                isCancelled: load.isCancelled
            )
        }
        let csv = CSVExportParser.csv(from: records)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd.MM.yyyy HH:mm"
        let caption = TelegramCopy.text("telegram_export_caption", language)
            .replacingOccurrences(of: "%s", with: formatter.string(from: Date()))
        let sent = await session.sendDocument(
            token: token, chatId: chatId, fileName: "TruckoRig-loads.csv", data: Data(csv.utf8), caption: caption
        )
        return !sent
    }
}
