import Foundation

/// Android `strings.xml` replies the on-device bot sends. `%1$s` / `%1$d` stay in the template.
public enum TelegramCopy {
    public static func text(_ key: String, _ language: TelegramLanguage, _ args: String...) -> String {
        let table: [String: String]
        switch language {
        case .ru: table = ru
        case .fr: table = fr
        case .es: table = es
        case .en: table = en
        }
        let template = table[key] ?? en[key] ?? key
        return TelegramFormat.apply(template, args)
    }

    public static let en: [String: String] = [


        "sync_paycheck_invite":
            "💰 Send a settlement (photo, PDF, or text with Grand Total) right here to log a paycheck.",
        "sync_load_invite": "📦 Forward a rate confirmation (text, screenshot, or PDF) right here to log a load.",
        "sync_welcome":
            "🚛 Welcome to TruckoRig!\nSend a rate confirmation (text, screenshot, or PDF) right "
         + "here to log a load.\nReplies take a few seconds while TruckoRig is open. When the "
         + "app is closed, background checks may be delayed by the phone (Telegram keeps messages "
         + "for 24 hours).\nType /help to see all commands.",
"sync_help":
    "📋 TruckoRig bot commands\n\nSend a rate confirmation, settlement, or fuel receipt "
 + "(text, screenshot, or PDF) to save it.\n\n/status — records in the app\n/stats — this "
 + "week\n/load — how to log a load\n/paycheck — how to log a paycheck\n/undo — remove "
 + "the last load this chat saved\n/rate 2500 — correct that load rate\n/export — send "
 + "all loads as a CSV file\n/import — bulk import\n/dedup — remove duplicates\n/cancel "
 + "— stop import, restore, or a pending question\n\nReplies take a few seconds while "
 + "TruckoRig is open. When the app is closed, background checks may be delayed by the "
 + "phone (Telegram keeps messages for 24 hours).",
"sync_status":
    "📊 TruckoRig status:\n• Loads: %1$d\n• Paychecks: %2$d\n• Diesel: %3$d\n\nBot is connected. "
 + "Replies take a few seconds while TruckoRig is open. When the app is closed, background "
 + "checks may be delayed by the phone (Telegram keeps messages for 24 hours). Forward "
 + "new data — I will add it to the app.",
        "sync_help_load": "📦 Forward a rate confirmation (text, screenshot, or PDF) right here to log a load.",
        "sync_help_pay":
            "💰 Send a paycheck, settlement, or fuel receipt (photo, screenshot, or PDF) right "
         + "here to log it.",
        "sync_processing": "Got your message. Reading it now.",
        "sync_update_skipped_error": "Message skipped due to an internal error. Please resend it.",
        "sync_chat_not_authorized":
            "This bot is already paired with another chat. Unpair it in TruckoRig → Settings "
         + "→ Telegram.",
        "sync_link_code_invalid":
            "Invalid or missing link code. Open TruckoRig → Settings → "
            + "Telegram bot and tap 'Open bot and pair'.",
        "sync_chat_pair_required": "To pair this chat, press Start in Telegram or send /start.",
        "sync_unpaired_replayed": "Imported %1$d message(s) saved before this chat was paired.",
        "sync_no_new_data": "🔄 Connection established, but no new data found to sync.",
        "sync_stats": "📊 Statistics:\nTotal loads: %1$d\nThis week: %2$d\nWeekly gross: $%3$s\nWeekly miles: %4$s",
        "sync_stats_km":
            "📊 Statistics:\nTotal loads: %1$d\nThis week: %2$d\nWeekly gross: $%3$s\nWeekly kilometers: "
         + "%4$s",
        "sync_dedup_running": "🔍 Scanning the database for duplicates…",
        "sync_dedup_done_title": "🧹 Duplicate cleanup complete",
        "sync_dedup_scanned": "• Loads scanned: %1$d",
        "sync_dedup_deleted_loads": "• Loads removed: %1$d",
        "sync_dedup_deleted_paychecks": "• Paychecks removed: %1$d",
        "sync_dedup_deleted_diesel": "• Diesel entries removed: %1$d",
        "sync_dedup_duration": "• Time: %1$d ms",
        "sync_dedup_none": "No duplicates found ✅",
        "sync_dedup_removed_loads": "Removed loads:",
        "sync_import_prompt":
            "📥 Import mode activated\n\nSend:\n\n1. Telegram Desktop export HTML files\n   messages.html, "
         + "messages2.html…\n   (Chat settings → Export chat history → HTML)\n\n2. Amazon Relay "
         + "conversation (text)\n\n3. HTML page or CSV / TruckoRig export (.txt)\n\nLimit: 100 loads "
         + "· max file 10 MB · timeout 30 sec\n/cancel — cancel",
        "sync_import_need_command": "Send /import first to start import.",
        "sync_import_empty_message": "❌ Empty message",
        "sync_import_analyzing": "⏳ Analyzing message…",
        "sync_import_progress": "⏳ Import: %1$d/%2$d (%3$d%%)…",
        "sync_import_cancelled": "❌ Import cancelled",
        "sync_import_and_restore_cancelled": "❌ Import and restore cancelled",
        "sync_import_too_many": "❌ Too many loads: %1$d (maximum %2$d)",
        "sync_import_timeout": "⏱️ Import interrupted: exceeded %1$d sec limit",
        "sync_import_nothing_found": "❌ No loads found. Check format (Trip ID, Total Rate, PU/DEL).",
        "sync_import_error": "❌ Import error: %1$s",
        "sync_import_done_title": "✅ Import complete!",
        "sync_import_result_header": "📊 Result:",
        "sync_import_found": "• Found: %1$d",
        "sync_import_added": "• Added: %1$d ✅",
        "sync_import_updated": "• Updated: %1$d 🔄",
        "sync_import_replaced": "• Replaced: %1$d 🔄",
        "sync_import_skipped": "• Skipped: %1$d ⏭️",
        "sync_import_failed": "• Errors: %1$d ❌",
        "sync_import_duration": "• Time: %1$d ms",
        "sync_import_added_list": "📋 Added loads:",
        "sync_import_added_line": "%1$d. %2$s | %3$s | $%4$.2f",
        "sync_import_more": "…and %1$d more loads",
        "sync_import_skipped_list": "⏭️ Skipped:",
        "sync_import_failed_list": "❌ Parse errors:",
        "sync_import_reason_duplicate": "duplicate",
        "sync_import_reason_invalid": "invalid data",
        "sync_import_unsupported_file":
            "❌ Unsupported file format.\nSupported: HTML (messages.html), JSON (result.json), "
         + "or .txt (TruckoRig export).",
        "sync_import_file_too_large": "❌ File too large (max %1$d MB)",
        "sync_import_downloading": "⏳ Downloading file %1$s…",
        "sync_import_download_failed": "❌ File download error",
        "sync_import_telegram_export_detected": "📄 Telegram export detected. Analyzing messages…",
        "sync_import_html_analyzing": "📄 HTML file. Analyzing content…",
        "sync_import_file_name": "• File: %1$s",
        "sync_import_files_processed": "• Files in this import: %1$d 📁",
        "sync_import_json_analyzing": "📄 Telegram JSON export. Analyzing messages…",
        "sync_import_send_more":
            "You can send more files (messages2.html, result.json…) or text.\nFiles in session: "
         + "%1$d · /cancel — cancel",
        "sync_restore_manual_prompt": "🔄 Send me old load messages (one or several).\n\nTo exit: /cancel",
        "sync_restore_manual_added": "✅ Load #%1$s added: %2$d miles for $%3$s",
        "sync_restore_manual_added_km": "✅ Load #%1$s added: %2$d km for $%3$s",
        "sync_restore_manual_not_load": "❌ Does not look like a load. Skipping.",
        "sync_restore_manual_cancelled": "Restore mode cancelled.",
        "sync_restore_not_active": "Restore mode is not active.",
        "sync_load_missing_fields":
            "📦 Looks like a load, but these are missing: %1$s.\nSend a file with those fields, "
         + "or add the load in the app where you can fill them in.",
        "sync_load_found_ask":
            "📦 Found: %1$s\nStill missing: %2$s\nReply with the missing piece, or add the load "
         + "in the app.",
        // swiftlint:disable:next line_length
        "sync_load_found_partial":
            "📦 Found: %1$s\nStill missing: %2$s\nReply with the first missing value and I will "
         + "save it when nothing is missing.",
        "sync_load_undo_done": "Removed the last load this chat saved: %1$s",
        "sync_load_undo_none": "This chat has not saved a load to remove.",
        "sync_load_rate_updated": "Rate updated for %1$s\n%2$s",
        "sync_load_rate_bad": "Send /rate and the amount, for example /rate 2500",
        "sync_rate_parts_ask":
            "The document total is $%1$s.\nLinehaul + fuel + accessorials add up to $%2$s.\nSave "
         + "the document total? Or tap \\\"I'll type it\\\" and send the amount you want.",
        "sync_teach_start":
            "Send the rate confirmation text. Then send the load number and the total as they "
         + "are printed. I will remember those labels.",
        "sync_teach_ask_trip": "Send the load number exactly as it appears.",
        "sync_teach_ask_rate": "Send the total rate exactly as it appears, for example 2500.00.",
        "sync_teach_saved":
            "Saved. Next time a document with \\\"%1$s\\\" and \\\"%2$s\\\" uses those labels. Amazon "
         + "Relay and known brokers still come first.",
        "sync_teach_miss": "I could not find that in the text. Send it again, the way it is printed.",
        "sync_receipt_guess_paycheck": "Recognized: paycheck",
        "sync_receipt_guess_diesel": "Recognized: diesel",
        "sync_receipt_guess_def": "Recognized: DEF",
        "sync_receipt_guess_load": "Recognized: load",
        "sync_receipt_guess_unknown": "Read text from the file",
        "sync_receipt_ask_type": "Is this a load, diesel, DEF, or paycheck?",
        "sync_paycheck_confirm_ask": "Is this paycheck total correct: $%1$s? It will be saved only if you confirm.",
        "sync_paycheck_confirm_yes": "Yes, save",
        "sync_paycheck_confirm_no": "No",
        "sync_amount_confirm_ask": "Save $%1$s? Tap another amount if this is wrong.",
        "sync_diesel_save_ask": "Save $%1$s?",
        "sync_amount_other_found": "Other amounts I found:",
        "sync_amount_or_type": "Or type the correct number, e.g. 4040.30",
        "sync_amount_type_own": "I\'ll type it",
        "sync_amount_type_prompt": "Send the correct amount, e.g. 4040.30",
        "sync_amount_type_not_number": "That doesn\'t look like an amount. Send 4040.30 or tap Cancel.",
        "sync_paycheck_amount_missing":
            "This looks like a settlement, but the take-home total was not found. Send a PDF "
         + "with a text layer, or type Grand Total.",
        "sync_receipt_btn_load": "Load",
        "sync_receipt_btn_diesel": "Diesel",
        "sync_receipt_btn_def": "DEF",
        "sync_receipt_btn_paycheck": "Paycheck",
        "sync_receipt_cancelled": "Not saved — cancelled.",
        "sync_receipt_expired": "Draft expired. Send the file again.",
        "sync_load_needs_review": "⚠️ Load recognized, but please check:\n%1$s\nSave it " +
            "now (Yes) or correct it here (Edit).",
        "sync_load_review_yes": "Yes",
        "sync_load_review_edit": "Edit",
        "sync_load_review_dates_hint": "Nothing was saved. Check the dates and add the load in the app.",
        "sync_review_flag_rpm_low": "Rate per mile looks too low. Check the rate and miles.",
        "sync_review_flag_rpm_high": "Rate per mile looks too high. Check the rate and miles.",
        "sync_review_flag_revised": "This is a revised confirmation. Compare it with the earlier one.",
        "sync_review_flag_pickup_after_delivery": "Pickup is after delivery. Check the dates.",
        "sync_review_flag_stop_order": "Stops are not in time order. Check the stop list.",
        "sync_receipt_need_choice": "Choose load, diesel, DEF, or paycheck.",
        "sync_receipt_load_parse_failed":
            "Could not build a load from this file. Send a rate confirmation or text with Rate "
         + "/ Miles / addresses.",
        // swiftlint:disable:next line_length
        "sync_receipt_empty_ocr":
            "❓ Could not read this as a load. Send a clear screenshot or the load as text, or "
         + "enter it manually in the app.",
        "sync_receipt_extract_failed": "Could not download the file: %1$s",
        "sync_parse_failed":
            "❓ Could not recognize as load, paycheck, or diesel. Send text with Trip ID / Grand "
         + "Total / fuel Total. /help — tips.",
        "sync_ocr_disabled": "📷 OCR disabled. Copy and send load, settlement, or receipt text.",
        "sync_doc_not_supported":
            "📎 To import loads, send Telegram export HTML files (messages.html) or /import.\nPDF/DOCX "
         + "not supported yet — copy the text or photograph the page.",
        "sync_paycheck_exists": "Paycheck for week %1$d is already in the journal. Send a new one to add another.",
        "sync_last_paycheck": "✅ Saved paycheck $%1$s (week %2$d).",
        "sync_duplicate_diesel": "ℹ️ This diesel fill is already in the journal. Send a new one to add another.",
        "sync_last_diesel": "✅ Saved diesel $%1$s (week %2$d).",
        "sync_last_def": "✅ Saved DEF $%1$s (week %2$d).",
        "sync_diesel_not_found": "🔄 Sync successful. No new diesel data found (amount empty).",
        "sync_paycheck_not_found": "🔄 Sync successful. No new paycheck data found (amount empty).",
        "load_added": "✅ New load added: %1$s",
        "load_updated": "🔄 Load updated: %1$s",
        "load_replaced": "🔄 Load replaced: %1$s",
        "sync_replace_confirm":
            "⚠️ Load %1$s is already in the journal with different details. Replace it with the new one?",
        "sync_replace_btn_replace": "Replace",
        "sync_replace_btn_keep": "Keep old",
        "sync_replace_kept": "Kept the old load %1$s. Nothing changed.",
        "sync_replace_expired": "This question expired. Send the document again.",
        "sync_paycheck_save_anyway": "Save anyway",
        "sync_diesel_sheet_saved": "⛽ Added %1$s fills from file",
        "sync_diesel_sheet_no_new": "⛽ All fills from this file are already in the journal.",
        "load_skipped": "⏭️ Skipped (no changes): %1$s",
        "changes_detected": "Changes detected",
        "common_cancel": "Cancel",
        "telegram_export_caption": "📦 TruckoRig load export from %s",
        "sync_edited_message_hint":
            "✏️ I don't apply edits to a message that was already sent. Please send the corrected "
         + "load or document again as a new message.",
        "sync_export_failed": "Could not send the export. Please try /export again.",
        "sync_export_no_loads": "No loads to export yet.",
        "sync_amount_label_deductions": "deductions",
        "sync_amount_label_gross": "gross",
        "sync_amount_label_loads": "loads",
        "sync_import_csv_analyzing": "📊 Analyzing CSV…",
        "sync_import_error_generic": "Import failed. Try again, or send a different file.",
        "sync_import_reason_auto_update_off": "auto-update off",
        "sync_import_reason_booked": "already booked",
        "sync_import_reason_no_changes": "no changes",
        "sync_import_reason_suspicious": "suspicious duplicate",
        "sync_load_typo_again": "Didn't catch that. Send the missing %1$s again, or /cancel.",
        "sync_maintenance_receipt_in_app": "Add maintenance receipts in the app, on the Maintenance screen.",
        "sync_parse_unrecognized":
            "❓ Could not read this as a load. Send a clear screenshot or the load as "
            + "text, or enter it manually in the app.",
        "sync_receipt_download_failed": "Could not download the file. Send it again.",
        "sync_teach_file_unsupported":
            "For /teach, paste the confirmation as text. Files are not supported in "
            + "this step."
    ]

    public static let ru: [String: String] = [


        "sync_paycheck_invite":
            "💰 Пришлите сюда платёжку (фото, PDF или текст с Grand Total), чтобы записать зарплату.",
        "sync_load_invite": "📦 Перешлите сюда rate confirmation (текст, скриншот или PDF), чтобы записать груз.",
        "sync_welcome":
            "🚛 Добро пожаловать в TruckoRig!\nПришлите сюда rate confirmation (текст, скриншот "
         + "или PDF), чтобы записать груз.\nПока TruckoRig открыт, бот отвечает за пару секунд. "
         + "Когда приложение закрыто, телефон может откладывать фоновые проверки (Telegram хранит "
         + "сообщения до 24 ч).\nВсе команды — /help.",
"sync_help":
    "📋 Команды бота TruckoRig\n\nПришлите rate confirmation, платёжку или чек за топливо "
 + "(текст, скриншот или PDF), и бот сохранит.\n\n/status — сколько записей в приложении\n/stats "
 + "— эта неделя\n/load — как записать груз\n/paycheck — как записать зарплату\n/undo — "
 + "удалить последний груз, который сохранил этот чат\n/rate 2500 — исправить ставку "
 + "этого груза\n/export — прислать все грузы файлом CSV\n/import — массовый импорт\n/dedup "
 + "— удалить дубликаты\n/cancel — остановить импорт, восстановление или вопрос\n\nПока "
 + "TruckoRig открыт, бот отвечает за пару секунд. Когда приложение закрыто, телефон "
 + "может откладывать фоновые проверки (Telegram хранит сообщения до 24 ч).",
"sync_status":
    "📊 Статус TruckoRig:\n• Грузов: %1$d\n• Зарплат: %2$d\n• Дизель: %3$d\n\nБот на связи. "
 + "Пока TruckoRig открыт, бот отвечает за пару секунд. Когда приложение закрыто, телефон "
 + "может откладывать фоновые проверки (Telegram хранит сообщения до 24 ч). Перешлите "
 + "новые данные — бот добавит их в приложение.",
        "sync_help_load": "📦 Перешлите сюда rate confirmation (текст, скриншот или PDF), чтобы записать груз.",
        "sync_help_pay":
            "💰 Пришлите сюда зарплату, платёжку или чек за топливо (фото, скриншот или PDF), "
         + "чтобы записать.",
        "sync_processing": "Сообщение получил. Сейчас читаю.",
        "sync_update_skipped_error": "Сообщение пропущено из‑за внутренней ошибки. Пришлите его ещё раз.",
        "sync_chat_not_authorized": "Этот бот уже привязан к другому чату. Отвяжите его в TruckoRig → Настройки → Telegram.",
        "sync_link_code_invalid":
            "Неверный код привязки или его нет. Откройте TruckoRig → Настройки → "
            + "Telegram-бот и нажмите «Открыть бота и привязать».",
        "sync_chat_pair_required": "Чтобы привязать этот чат, нажмите «Старт» в Telegram или отправьте /start.",
        "sync_unpaired_replayed": "Импортировано сообщений, сохранённых до привязки чата: %1$d.",
        "sync_no_new_data": "🔄 Связь установлена, но новых данных для синхронизации не обнаружено.",
        "sync_stats":
            "📊 Статистика:\nВсего грузов: %1$d\nЗа эту неделю: %2$d\nДоход за неделю: $%3$s\nМили "
         + "за неделю: %4$s",
        "sync_stats_km":
            "📊 Статистика:\nВсего грузов: %1$d\nЗа эту неделю: %2$d\nДоход за неделю: $%3$s\nКилометры "
         + "за неделю: %4$s",
        "sync_dedup_running": "🔍 Проверяю базу на дубликаты…",
        "sync_dedup_done_title": "🧹 Очистка дубликатов завершена",
        "sync_dedup_scanned": "• Проверено грузов: %1$d",
        "sync_dedup_deleted_loads": "• Удалено грузов: %1$d",
        "sync_dedup_deleted_paychecks": "• Удалено зарплат: %1$d",
        "sync_dedup_deleted_diesel": "• Удалено записей дизеля: %1$d",
        "sync_dedup_duration": "• Время: %1$d мс",
        "sync_dedup_none": "Дубликатов не найдено ✅",
        "sync_dedup_removed_loads": "Удалённые грузы:",
        "sync_import_prompt": "📥 Режим импорта активирован\n\nОтправьте:\n\n1. HTML-файлы экспорта Telegram " +
            "Desktop\n   messages.html, messages2.html…\n   (Настройки чата → Экспорт истории → HTML)\n\n2. " +
            "Переписку Amazon Relay (текст)\n\n3. HTML-страницу или CSV / экспорт TruckoRig (.txt)\n\nЛимит: 100 " +
            "грузов · макс. файл 10 МБ · таймаут 30 сек\n/cancel — отмена",
        "sync_import_need_command": "Сначала отправьте /import для начала импорта.",
        "sync_import_empty_message": "❌ Пустое сообщение",
        "sync_import_analyzing": "⏳ Анализирую сообщение…",
        "sync_import_progress": "⏳ Импорт: %1$d/%2$d (%3$d%%)…",
        "sync_import_cancelled": "❌ Импорт отменён",
        "sync_import_and_restore_cancelled": "❌ Импорт и восстановление отменены",
        "sync_import_too_many": "❌ Слишком много грузов: %1$d (максимум %2$d)",
        "sync_import_timeout": "⏱️ Импорт прерван: превышен лимит %1$d сек",
        "sync_import_nothing_found": "❌ Грузы не найдены. Проверьте формат (Trip ID, Total Rate, PU/DEL).",
        "sync_import_error": "❌ Ошибка импорта: %1$s",
        "sync_import_done_title": "✅ Импорт завершён!",
        "sync_import_result_header": "📊 Результат:",
        "sync_import_found": "• Найдено: %1$d",
        "sync_import_added": "• Добавлено: %1$d ✅",
        "sync_import_updated": "• Обновлено: %1$d 🔄",
        "sync_import_replaced": "• Заменено: %1$d 🔄",
        "sync_import_skipped": "• Пропущено: %1$d ⏭️",
        "sync_import_failed": "• Ошибок: %1$d ❌",
        "sync_import_duration": "• Время: %1$d мс",
        "sync_import_added_list": "📋 Добавленные грузы:",
        "sync_import_added_line": "%1$d. %2$s | %3$s | $%4$.2f",
        "sync_import_more": "…и ещё %1$d грузов",
        "sync_import_skipped_list": "⏭️ Пропущенные:",
        "sync_import_failed_list": "❌ Ошибки парсинга:",
        "sync_import_reason_duplicate": "дубликат",
        "sync_import_reason_invalid": "невалидные данные",
        "sync_import_unsupported_file":
            "❌ Неподдерживаемый формат файла.\nПоддерживаются: HTML (messages.html), JSON (result.json) "
         + "или .txt (экспорт TruckoRig).",
        "sync_import_file_too_large": "❌ Файл слишком большой (макс. %1$d МБ)",
        "sync_import_downloading": "⏳ Скачиваю файл %1$s…",
        "sync_import_download_failed": "❌ Ошибка скачивания файла",
        "sync_import_telegram_export_detected": "📄 Обнаружен экспорт Telegram. Анализирую сообщения…",
        "sync_import_html_analyzing": "📄 HTML-файл. Анализирую содержимое…",
        "sync_import_file_name": "• Файл: %1$s",
        "sync_import_files_processed": "• Файлов в этом импорте: %1$d 📁",
        "sync_import_json_analyzing": "📄 JSON-экспорт Telegram. Анализирую сообщения…",
        "sync_import_send_more":
            "Можно отправить ещё файлы (messages2.html, result.json…) или текст.\nФайлов в сессии: "
         + "%1$d · /cancel — отмена",
        "sync_restore_manual_prompt": "🔄 Отправьте старые сообщения с грузами (по одному или " +
            "несколько).\n\nДля выхода: /cancel",
        "sync_restore_manual_added": "✅ Груз #%1$s добавлен: %2$d миль за $%3$s",
        "sync_restore_manual_added_km": "✅ Груз #%1$s добавлен: %2$d км за $%3$s",
        "sync_restore_manual_not_load": "❌ Не похоже на груз. Пропущено.",
        "sync_restore_manual_cancelled": "Режим восстановления отменён.",
        "sync_restore_not_active": "Режим восстановления не активен.",
        "sync_load_missing_fields":
            "📦 Похоже на груз, но не хватает данных: %1$s.\nДошлите файл с этими полями или добавьте "
         + "груз в приложении — там можно дозаполнить вручную.",
        "sync_load_found_ask": "📦 Нашёл: %1$s\nЕщё нет: %2$s\nНапишите недостающее или добавьте груз в приложении.",
        // swiftlint:disable:next line_length
        "sync_load_found_partial":
            "📦 Нашёл: %1$s\nЕщё нет: %2$s\nОтветьте первым недостающим значением — сохраню, когда "
         + "всё будет.",
        "sync_load_undo_done": "Удалил последний груз из этого чата: %1$s",
        "sync_load_undo_none": "В этом чате нет груза, который можно удалить.",
        "sync_load_rate_updated": "Ставка обновлена для %1$s\n%2$s",
        "sync_load_rate_bad": "Напишите /rate и сумму, например /rate 2500",
        // swiftlint:disable:next line_length
        "sync_rate_parts_ask":
            "Итог в документе: $%1$s.\nЛиния + топливо + доп. сборы дают $%2$s.\nСохранить итог "
         + "из документа? Или нажмите «Напишу сам» и пришлите нужную сумму.",
        "sync_teach_start":
            "Пришлите текст rate confirmation. Потом пришлите номер груза и итог так, как они "
         + "напечатаны. Я запомню эти подписи.",
        "sync_teach_ask_trip": "Пришлите номер груза точно как в тексте.",
        "sync_teach_ask_rate": "Пришлите итоговую ставку точно как в тексте, например 2500.00.",
        "sync_teach_saved":
            "Сохранил. В следующий раз документ с «%1$s» и «%2$s» читается по этим подписям. "
         + "Amazon Relay и известные брокеры по-прежнему первые.",
        "sync_teach_miss": "Не нашёл это в тексте. Пришлите ещё раз, как напечатано.",
        "sync_receipt_guess_paycheck": "Распознал: зарплата",
        "sync_receipt_guess_diesel": "Распознал: дизель",
        "sync_receipt_guess_def": "Распознал: DEF",
        "sync_receipt_guess_load": "Распознал: груз",
        "sync_receipt_guess_unknown": "Распознал текст из файла",
        "sync_receipt_ask_type": "Это груз, дизель, DEF или зарплата?",
        "sync_paycheck_confirm_ask": "Зарплата $%1$s — это верная сумма? Сохраню только после подтверждения.",
        "sync_paycheck_confirm_yes": "Да, сохранить",
        "sync_paycheck_confirm_no": "Нет",
        "sync_amount_confirm_ask": "Сохранить $%1$s? Если сумма не та — нажмите другую.",
        "sync_diesel_save_ask": "Сохранить $%1$s?",
        "sync_amount_other_found": "Другие суммы в тексте:",
        "sync_amount_or_type": "Или напишите свою, например 4040.30",
        "sync_amount_type_own": "Напишу сам",
        "sync_amount_type_prompt": "Напишите верную сумму, например 4040.30",
        "sync_amount_type_not_number": "Это не похоже на сумму. Напишите 4040.30 или нажмите Отмена.",
        "sync_paycheck_amount_missing":
            "Похоже на стейтмент, но сумму на руки не нашёл. Пришлите PDF с текстом или напишите "
         + "Grand Total.",
        "sync_receipt_btn_load": "Груз",
        "sync_receipt_btn_diesel": "Дизель",
        "sync_receipt_btn_def": "DEF",
        "sync_receipt_btn_paycheck": "Зарплата",
        "sync_receipt_cancelled": "Не сохранял — отменено.",
        "sync_receipt_expired": "Черновик чека истёк. Пришлите файл ещё раз.",
        "sync_load_needs_review": "⚠️ Груз распознан, но проверьте:\n%1$s\nСохранить " +
            "сейчас (Да) или поправить здесь (Править).",
        "sync_load_review_yes": "Да",
        "sync_load_review_edit": "Править",
        "sync_load_review_dates_hint": "Ничего не сохранено. Проверьте даты и добавьте груз в приложении.",
        "sync_review_flag_rpm_low": "Ставка за милю слишком низкая. Проверьте ставку и мили.",
        "sync_review_flag_rpm_high": "Ставка за милю слишком высокая. Проверьте ставку и мили.",
        "sync_review_flag_revised": "Это исправленный рейт-кон. Сравните с предыдущим.",
        "sync_review_flag_pickup_after_delivery": "Погрузка позже выгрузки. Проверьте даты.",
        "sync_review_flag_stop_order": "Стопы не по порядку времени. Проверьте список.",
        "sync_receipt_need_choice": "Выберите груз, дизель, DEF или зарплату.",
        "sync_receipt_load_parse_failed":
            "Не удалось собрать груз из файла. Пришлите rate confirmation или текст с Rate / "
         + "Miles / адресами.",
        // swiftlint:disable:next line_length
        "sync_receipt_empty_ocr":
            "❓ Не удалось прочитать это как груз. Пришлите чёткий скриншот или текст груза либо "
         + "введите вручную в приложении.",
        "sync_receipt_extract_failed": "Не скачал файл: %1$s",
        "sync_parse_failed": "❓ Не удалось распознать как груз, зарплату или дизель. Отправьте текст с Trip ID " +
            "/ Grand Total / fuel Total. /help — подсказка.",
        "sync_ocr_disabled": "📷 OCR отключён. Скопируйте и отправьте текст груза, платёжки или чека.",
        "sync_doc_not_supported": "📎 Для импорта грузов отправьте HTML-файлы экспорта Telegram (messages.html) " +
            "или /import.\nPDF/DOCX пока не поддерживаются — скопируйте текст или сфотографируйте страницу.",
        // swiftlint:disable:next line_length
        "sync_paycheck_exists": "Зарплата за неделю %1$d уже есть в журнале. Отправьте новую, чтобы добавить ещё одну.",
        "sync_last_paycheck": "✅ Сохранена зарплата $%1$s (неделя %2$d).",
        "sync_duplicate_diesel": "ℹ️ Эта заправка уже есть в журнале. Отправьте новую, чтобы добавить ещё одну.",
        "sync_last_diesel": "✅ Сохранён дизель $%1$s (неделя %2$d).",
        "sync_last_def": "✅ Сохранён DEF $%1$s (неделя %2$d).",
        "sync_diesel_not_found": "🔄 Синхронизация прошла успешно. Новых данных о дизеле не обнаружено (сумма пуста).",
        "sync_paycheck_not_found": "🔄 Синхронизация прошла успешно. Новых данных о зарплате не обнаружено (сумма пуста).",
        "load_added": "✅ Добавлен новый груз: %1$s",
        "load_updated": "🔄 Груз обновлён: %1$s",
        "load_replaced": "🔄 Груз заменён: %1$s",
        "sync_replace_confirm": "⚠️ Груз %1$s уже есть в журнале, но данные отличаются. Заменить его новым?",
        "sync_replace_btn_replace": "Заменить",
        "sync_replace_btn_keep": "Оставить старый",
        "sync_replace_kept": "Старый груз %1$s оставлен. Ничего не изменено.",
        "sync_replace_expired": "Этот вопрос устарел. Пришлите документ ещё раз.",
        "sync_paycheck_save_anyway": "Всё равно сохранить",
        "sync_diesel_sheet_saved": "⛽ Добавлено %1$s заправок из файла",
        "sync_diesel_sheet_no_new": "⛽ Все заправки из этого файла уже есть в журнале.",
        "load_skipped": "⏭️ Пропущен (без изменений): %1$s",
        "changes_detected": "Обнаружены изменения",
        "common_cancel": "Отмена",
        "telegram_export_caption": "📦 Экспорт грузов TruckoRig от %s",
        "sync_edited_message_hint":
            "✏️ Я не применяю правки к уже отправленному сообщению. Пришлите исправленный груз "
         + "или документ ещё раз новым сообщением.",
        "sync_export_failed": "Не удалось отправить экспорт. Попробуйте /export ещё раз.",
        "sync_export_no_loads": "Пока нет грузов для экспорта.",
        "sync_amount_label_deductions": "удержания",
        "sync_amount_label_gross": "гросс",
        "sync_amount_label_loads": "рейсы",
        "sync_import_csv_analyzing": "📊 Анализ CSV…",
        "sync_import_error_generic": "Не удалось импортировать. Попробуйте ещё раз или отправьте другой файл.",
        "sync_import_reason_auto_update_off": "авто-обновление отключено",
        "sync_import_reason_booked": "уже забронирован",
        "sync_import_reason_no_changes": "без изменений",
        "sync_import_reason_suspicious": "подозрительный дубликат",
        "sync_load_typo_again": "Не распознал. Пришлите недостающее (%1$s) ещё раз или /cancel.",
        "sync_maintenance_receipt_in_app": "Чеки ТО добавляйте в приложении, на экране «ТО».",
        "sync_parse_unrecognized":
            "❓ Не удалось прочитать это как груз. Пришлите чёткий скриншот или текст "
            + "груза либо введите вручную в приложении.",
        "sync_receipt_download_failed": "Не удалось скачать файл. Отправьте его снова.",
        "sync_teach_file_unsupported": "Для /teach вставьте подтверждение текстом. На этом шаге файлы не принимаются."
    ]

    public static let fr: [String: String] = [


        "sync_paycheck_invite":
            "💰 Envoyez ici un relevé (photo, PDF ou texte avec Grand Total) pour enregistrer "
            + "une paie.",
        "sync_load_invite": "📦 Transférez ici une rate confirmation (texte, capture ou PDF) "
            + "pour enregistrer un voyage.",
        "sync_welcome":
            "🚛 Bienvenue dans TruckoRig !\nEnvoyez ici une confirmation de tarif (texte, capture "
         + "d’écran ou PDF) pour enregistrer un chargement.\nRéponse en quelques secondes quand "
         + "TruckoRig est ouvert. Quand l’app est fermée, le téléphone peut retarder les vérifications "
         + "en arrière-plan (Telegram garde les messages 24 h).\nTapez /help pour voir toutes "
         + "les commandes.",
"sync_help":
    "📋 Commandes du bot TruckoRig\n\nEnvoyez une confirmation de tarif, un décompte ou "
 + "un reçu de carburant (texte, capture d’écran ou PDF) pour l’enregistrer.\n\n/status "
 + "— enregistrements dans l’application\n/stats — cette semaine\n/load — comment enregistrer "
 + "un chargement\n/paycheck — comment enregistrer un chèque de paie\n/undo — supprimer "
 + "le dernier chargement enregistré par cette discussion\n/rate 2500 — corriger le tarif "
 + "de ce chargement\n/export — envoyer tous les chargements dans un fichier CSV\n/import "
 + "— importation groupée\n/dedup — supprimer les doublons\n/cancel — arrêter l’importation, "
 + "la restauration ou une question en cours\n\nRéponse en quelques secondes quand TruckoRig "
 + "est ouvert. Quand l’app est fermée, le téléphone peut retarder les vérifications "
 + "en arrière-plan (Telegram garde les messages 24 h).",
"sync_status":
    "📊 État TruckoRig :\n• Chargements : %1$d\n• Chèques de paie : %2$d\n• Diesel : %3$d\n\nLe "
 + "bot est connecté. Réponse en quelques secondes quand TruckoRig est ouvert. Quand "
 + "l’app est fermée, le téléphone peut retarder les vérifications en arrière-plan (Telegram "
 + "garde les messages 24 h). Transférez de nouvelles données — je les ajouterai à l’application.",
        "sync_help_load":
            "📦 Transférez ici une confirmation de tarif (texte, capture d’écran ou PDF) pour "
         + "enregistrer un chargement.",
        "sync_help_pay":
            "💰 Envoyez ici un chèque de paie, un décompte ou un reçu de carburant (photo, capture "
         + "d’écran ou PDF) pour l’enregistrer.",
        "sync_processing": "Message reçu. Je le lis.",
        "sync_update_skipped_error": "Message ignoré à cause d'une erreur interne. Veuillez le renvoyer.",
        "sync_chat_not_authorized":
            "Ce bot est déjà associé à une autre conversation. Dissociez-le dans TruckoRig → "
         + "Réglages → Telegram.",
        "sync_link_code_invalid":
            "Code de liaison invalide ou manquant. Ouvrez TruckoRig → Réglages → Bot "
            + "Telegram et touchez « Ouvrir le bot et l'associer ».",
        "sync_chat_pair_required":
            "Pour associer cette conversation, appuyez sur Démarrer dans Telegram ou envoyez "
         + "/start.",
        "sync_unpaired_replayed": "Importé : %1$d message(s) enregistré(s) avant l'association de cette conversation.",
        "sync_no_new_data": "🔄 Connexion établie, mais aucune nouvelle donnée à synchroniser.",
        "sync_stats": "📊 Statistiques:\nVoyages au total : %1$d\nCette semaine : %2$d\nBrut hebdomadaire : " +
            "$%3$s\nMiles hebdomadaires : %4$s",
        "sync_stats_km":
            "📊 Statistiques:\nVoyages au total : %1$d\nCette semaine : %2$d\nBrut hebdomadaire : "
         + "$%3$s\nKilomètres hebdomadaires : %4$s",
        "sync_dedup_running": "🔍 Recherche de doublons dans la base…",
        "sync_dedup_done_title": "🧹 Nettoyage des doublons terminé",
        "sync_dedup_scanned": "• Voyages vérifiés : %1$d",
        "sync_dedup_deleted_loads": "• Voyages retirés : %1$d",
        "sync_dedup_deleted_paychecks": "• Paies retirées : %1$d",
        "sync_dedup_deleted_diesel": "• Entrées de diesel retirées : %1$d",
        "sync_dedup_duration": "• Durée : %1$d ms",
        "sync_dedup_none": "Aucun doublon trouvé ✅",
        "sync_dedup_removed_loads": "Voyages retirés :",
        "sync_import_prompt":
            "📥 Mode importation activé\n\nEnvoyez :\n\n1. Les fichiers HTML d'exportation de Telegram "
         + "Desktop\n   messages.html, messages2.html…\n   (Réglages de la conversation → Exporter "
         + "l'historique → HTML)\n\n2. Une conversation Amazon Relay (texte)\n\n3. Une page HTML "
         + "ou un CSV / une exportation TruckoRig (.txt)\n\nLimite : 100 voyages · fichier max "
         + "10 Mo · délai 30 s\n/cancel — annuler",
        "sync_import_need_command": "Envoyez d'abord /import pour commencer l'importation.",
        "sync_import_empty_message": "❌ Message vide",
        "sync_import_analyzing": "⏳ Analyse du message…",
        "sync_import_progress": "⏳ Importation : %1$d/%2$d (%3$d%%)…",
        "sync_import_cancelled": "❌ Importation annulée",
        "sync_import_and_restore_cancelled": "❌ Importation et restauration annulées",
        "sync_import_too_many": "❌ Trop de voyages : %1$d (maximum %2$d)",
        "sync_import_timeout": "⏱️ Importation interrompue : délai de %1$d s dépassé",
        "sync_import_nothing_found": "❌ Aucun voyage trouvé. Vérifiez le format (Trip ID, Total Rate, PU/DEL).",
        "sync_import_error": "❌ Erreur d'importation : %1$s",
        "sync_import_done_title": "✅ Importation terminée!",
        "sync_import_result_header": "📊 Résultat :",
        "sync_import_found": "• Trouvés : %1$d",
        "sync_import_added": "• Ajoutés : %1$d ✅",
        "sync_import_updated": "• Mis à jour : %1$d 🔄",
        "sync_import_replaced": "• Remplacés : %1$d 🔄",
        "sync_import_skipped": "• Ignorés : %1$d ⏭️",
        "sync_import_failed": "• Erreurs : %1$d ❌",
        "sync_import_duration": "• Durée : %1$d ms",
        "sync_import_added_list": "📋 Voyages ajoutés :",
        "sync_import_added_line": "%1$d. %2$s | %3$s | $%4$.2f",
        "sync_import_more": "…et %1$d voyages de plus",
        "sync_import_skipped_list": "⏭️ Ignorés :",
        "sync_import_failed_list": "❌ Erreurs d'analyse :",
        "sync_import_reason_duplicate": "doublon",
        "sync_import_reason_invalid": "données invalides",
        "sync_import_unsupported_file":
            "❌ Format de fichier non pris en charge.\nPris en charge : HTML (messages.html), JSON "
         + "(result.json) ou .txt (exportation TruckoRig).",
        "sync_import_file_too_large": "❌ Fichier trop volumineux (max %1$d Mo)",
        "sync_import_downloading": "⏳ Téléchargement du fichier %1$s…",
        "sync_import_download_failed": "❌ Erreur de téléchargement du fichier",
        "sync_import_telegram_export_detected": "📄 Exportation Telegram détectée. Analyse des messages…",
        "sync_import_html_analyzing": "📄 Fichier HTML. Analyse du contenu…",
        "sync_import_file_name": "• Fichier : %1$s",
        "sync_import_files_processed": "• Fichiers dans cette importation : %1$d 📁",
        "sync_import_json_analyzing": "📄 Exportation JSON de Telegram. Analyse des messages…",
        "sync_import_send_more":
            "Vous pouvez envoyer d'autres fichiers (messages2.html, result.json…) ou du texte.\nFichiers "
         + "dans la session : %1$d · /cancel — annuler",
        "sync_restore_manual_prompt": "🔄 Envoyez-moi d'anciens messages de voyage (un ou plusieurs).\n\nPour quitter : /cancel",
        "sync_restore_manual_added": "✅ Voyage no %1$s ajouté : %2$d milles pour $%3$s",
        "sync_restore_manual_added_km": "✅ Voyage no %1$s ajouté : %2$d km pour $%3$s",
        "sync_restore_manual_not_load": "❌ Cela ne ressemble pas à un voyage. Ignoré.",
        "sync_restore_manual_cancelled": "Mode restauration annulé.",
        "sync_restore_not_active": "Le mode restauration n'est pas actif.",
        "sync_load_missing_fields":
            "📦 Cela ressemble à un voyage, mais il manque : %1$s.\nEnvoyez un fichier qui contient "
         + "ces champs, ou ajoutez le voyage dans l'app où vous pouvez les remplir.",
        "sync_load_found_ask":
            "📦 Trouvé : %1$s\nManque encore : %2$s\nRépondez avec l'élément manquant, ou ajoutez "
         + "le voyage dans l'app.",
        // swiftlint:disable:next line_length
        "sync_load_found_partial":
            "📦 Trouvé : %1$s\nManque encore : %2$s\nRépondez avec la première valeur manquante, "
         + "j'enregistre quand tout y est.",
        "sync_load_undo_done": "Dernier voyage enregistré par cette conversation retiré : %1$s",
        "sync_load_undo_none": "Cette conversation n'a pas de voyage à retirer.",
        "sync_load_rate_updated": "Taux mis à jour pour %1$s\n%2$s",
        "sync_load_rate_bad": "Envoyez /rate et le montant, par exemple /rate 2500",
        // swiftlint:disable:next line_length
        "sync_rate_parts_ask":
            "Le total du document est $%1$s.\nLigne + carburant + frais annexes donnent $%2$s.\nEnregistrer "
         + "le total du document? Ou touchez « Je vais l'écrire » et envoyez le montant voulu.",
        "sync_teach_start":
            "Envoyez le texte de la rate confirmation. Ensuite, envoyez le numéro de voyage et "
         + "le total tels qu'ils sont imprimés. Je retiendrai ces libellés.",
        "sync_teach_ask_trip": "Envoyez le numéro de voyage exactement comme il apparaît.",
        "sync_teach_ask_rate": "Envoyez le taux total exactement comme il apparaît, par exemple 2500.00.",
        "sync_teach_saved":
            "Enregistré. La prochaine fois, un document avec « %1$s » et « %2$s » utilise ces "
         + "libellés. Amazon Relay et les courtiers connus passent toujours en premier.",
        "sync_teach_miss": "Je n'ai pas trouvé cela dans le texte. Renvoyez-le tel qu'il est imprimé.",
        "sync_receipt_guess_paycheck": "Reconnu : paie",
        "sync_receipt_guess_diesel": "Reconnu : diesel",
        "sync_receipt_guess_def": "Reconnu : DEF",
        "sync_receipt_guess_load": "Reconnu : voyage",
        "sync_receipt_guess_unknown": "Texte lu dans le fichier",
        "sync_receipt_ask_type": "Est-ce un voyage, du diesel, du DEF ou une paie?",
        "sync_paycheck_confirm_ask": "Ce total de paie est-il exact : $%1$s? Il sera enregistré seulement si vous confirmez.",
        "sync_paycheck_confirm_yes": "Oui, enregistrer",
        "sync_paycheck_confirm_no": "Non",
        "sync_amount_confirm_ask": "Enregistrer $%1$s? Touchez un autre montant si celui-ci est incorrect.",
        "sync_diesel_save_ask": "Enregistrer $%1$s?",
        "sync_amount_other_found": "Autres montants trouvés :",
        "sync_amount_or_type": "Ou écrivez le bon nombre, p. ex. 4040.30",
        "sync_amount_type_own": "Je vais l'écrire",
        "sync_amount_type_prompt": "Envoyez le bon montant, p. ex. 4040.30",
        "sync_amount_type_not_number": "Cela ne ressemble pas à un montant. Envoyez 4040.30 ou touchez Annuler.",
        "sync_paycheck_amount_missing":
            "Cela ressemble à un relevé, mais le total net n'a pas été trouvé. Envoyez un PDF "
         + "avec une couche de texte, ou écrivez Grand Total.",
        "sync_receipt_btn_load": "Voyage",
        "sync_receipt_btn_diesel": "Diesel",
        "sync_receipt_btn_def": "DEF",
        "sync_receipt_btn_paycheck": "Paie",
        "sync_receipt_cancelled": "Non enregistré — annulé.",
        "sync_receipt_expired": "Le brouillon a expiré. Renvoyez le fichier.",
        "sync_load_needs_review": "⚠️ Chargement reconnu, mais veuillez vérifier " +
            ":\n%1$s\nEnregistrer maintenant (Oui) ou corriger ici (Modifier).",
        "sync_load_review_yes": "Oui",
        "sync_load_review_edit": "Modifier",
        "sync_load_review_dates_hint": "Rien n'a été enregistré. Vérifiez les dates et " +
            "ajoutez le chargement dans l'application.",
        "sync_review_flag_rpm_low": "Le tarif par mile semble trop bas. Vérifiez le tarif et les miles.",
        "sync_review_flag_rpm_high": "Le tarif par mile semble trop élevé. Vérifiez le tarif et les miles.",
        "sync_review_flag_revised": "Confirmation révisée. Comparez-la avec la précédente.",
        "sync_review_flag_pickup_after_delivery": "Le chargement est après la livraison. Vérifiez les dates.",
        "sync_review_flag_stop_order": "Les arrêts ne sont pas dans l’ordre chronologique. Vérifiez la liste.",
        "sync_receipt_need_choice": "Choisissez voyage, diesel, DEF ou paie.",
        "sync_receipt_load_parse_failed":
            "Impossible de construire un voyage à partir de ce fichier. Envoyez une rate confirmation "
         + "ou un texte avec Rate / Miles / adresses.",
        // swiftlint:disable:next line_length
        "sync_receipt_empty_ocr":
            "❓ Impossible de lire ceci comme un chargement. Envoyez une capture nette ou le texte "
         + "du chargement, ou saisissez-le manuellement dans l'application.",
        "sync_receipt_extract_failed": "Impossible de télécharger le fichier : %1$s",
        "sync_parse_failed":
            "❓ Impossible de reconnaître un voyage, une paie ou du diesel. Envoyez un texte avec "
         + "Trip ID / Grand Total / fuel Total. /help — aide.",
        "sync_ocr_disabled": "📷 OCR désactivé. Copiez et envoyez le texte du voyage, du relevé ou du reçu.",
        "sync_doc_not_supported":
            "📎 Pour importer des voyages, envoyez les fichiers HTML d'exportation Telegram (messages.html) "
         + "ou /import.\nPDF/DOCX pas encore pris en charge — copiez le texte ou photographiez "
         + "la page.",
        // swiftlint:disable:next line_length
        "sync_paycheck_exists":
            "Le chèque de paie de la semaine %1$d est déjà dans le journal. Envoyez-en un nouveau "
         + "pour en ajouter un autre.",
        "sync_last_paycheck": "✅ Paie enregistrée : $%1$s (semaine %2$d).",
        // swiftlint:disable:next line_length
        "sync_duplicate_diesel":
            "ℹ️ Ce plein de diesel est déjà dans le journal. Envoyez-en un nouveau pour en ajouter "
         + "un autre.",
        "sync_last_diesel": "✅ Diesel enregistré : $%1$s (semaine %2$d).",
        "sync_last_def": "✅ DEF enregistré : $%1$s (semaine %2$d).",
        "sync_diesel_not_found": "🔄 Synchronisation réussie. Aucune nouvelle donnée de diesel (montant vide).",
        "sync_paycheck_not_found": "🔄 Synchronisation réussie. Aucune nouvelle donnée de paie (montant vide).",
        "load_added": "✅ Nouveau voyage ajouté : %1$s",
        "load_updated": "🔄 Voyage mis à jour : %1$s",
        "load_replaced": "🔄 Voyage remplacé : %1$s",
        "sync_replace_confirm":
            "⚠️ Le chargement %1$s est déjà dans le journal avec des détails différents. Le remplacer par le nouveau ?",
        "sync_replace_btn_replace": "Remplacer",
        "sync_replace_btn_keep": "Garder l’ancien",
        "sync_replace_kept": "L’ancien chargement %1$s est conservé. Rien n’a changé.",
        "sync_replace_expired": "Cette question a expiré. Renvoyez le document.",
        "sync_paycheck_save_anyway": "Enregistrer quand même",
        "sync_diesel_sheet_saved": "⛽ %1$s pleins ajoutés depuis le fichier",
        "sync_diesel_sheet_no_new": "⛽ Tous les pleins de ce fichier sont déjà dans le journal.",
        "load_skipped": "⏭️ Ignoré (aucun changement) : %1$s",
        "changes_detected": "Changements détectés",
        "common_cancel": "Annuler",
        "telegram_export_caption": "📦 Exportation des chargements TruckoRig du %s",
        "sync_edited_message_hint":
            "✏️ Je n’applique pas les modifications d’un message déjà envoyé. Renvoyez le chargement "
         + "ou le document corrigé dans un nouveau message.",
        "sync_export_failed": "Impossible d’envoyer l’exportation. Réessayez /export.",
        "sync_export_no_loads": "Aucun chargement à exporter pour le moment.",
        "sync_amount_label_deductions": "déductions",
        "sync_amount_label_gross": "brut",
        "sync_amount_label_loads": "chargements",
        "sync_import_csv_analyzing": "📊 Analyse du CSV…",
        "sync_import_error_generic": "L'importation a échoué. Réessayez ou envoyez un autre fichier.",
        "sync_import_reason_auto_update_off": "mise à jour automatique désactivée",
        "sync_import_reason_booked": "déjà réservé",
        "sync_import_reason_no_changes": "aucun changement",
        "sync_import_reason_suspicious": "doublon suspect",
        "sync_load_typo_again": "Pas compris. Renvoyez la donnée manquante (%1$s), ou /cancel.",
        "sync_maintenance_receipt_in_app": "Ajoutez les reçus d'entretien dans l'appli, sur l'écran Entretien.",
        "sync_parse_unrecognized":
            "❓ Impossible de lire ceci comme un chargement. Envoyez une capture nette "
            + "ou le texte du chargement, ou saisissez-le manuellement dans l'application.",
        "sync_receipt_download_failed": "Impossible de télécharger le fichier. Renvoyez-le.",
        "sync_teach_file_unsupported":
            "Pour /teach, collez la confirmation en texte. Les fichiers ne sont pas "
            + "acceptés à cette étape."
    ]

    public static let es: [String: String] = [
        "sync_paycheck_invite":
            "💰 Envía aquí un settlement (foto, PDF o texto con Grand Total) para registrar un pago.",
        "sync_load_invite": "📦 Reenvía aquí una rate confirmation (texto, captura o PDF) para registrar una carga.",
        "sync_welcome":
            "🚛 ¡Bienvenido a TruckoRig!\nEnvía aquí una confirmación de tarifa (texto, captura "
         + "o PDF) para registrar una carga.\nResponde en unos segundos con TruckoRig abierto. "
         + "Con la app cerrada, el teléfono puede retrasar las revisiones en segundo plano (Telegram "
         + "guarda mensajes hasta 24 h).\nEscribe /help para ver todos los comandos.",
        "sync_help":
            "📋 Comandos del bot de TruckoRig\n\nEnvía una confirmación de tarifa, liquidación o "
         + "recibo de combustible (texto, captura o PDF) para guardarlo.\n\n/status — registros "
         + "en la app\n/stats — esta semana\n/load — cómo registrar una carga\n/paycheck — cómo "
         + "registrar un pago\n/undo — quitar la última carga que guardó este chat\n/rate 2500 "
         + "— corregir la tarifa de esa carga\n/export — enviar todas las cargas como archivo "
         + "CSV\n/import — importación masiva\n/dedup — quitar duplicados\n/cancel — detener la "
         + "importación, la restauración o una pregunta pendiente\n\nResponde en unos segundos "
         + "con TruckoRig abierto. Con la app cerrada, el teléfono puede retrasar las revisiones "
         + "en segundo plano (Telegram guarda mensajes hasta 24 h).",
        "sync_status":
            "📊 Estado de TruckoRig:\n• Cargas: %1$d\n• Pagos: %2$d\n• Diésel: %3$d\n\nBot conectado. "
         + "Responde en unos segundos con TruckoRig abierto. Con la app cerrada, el teléfono "
         + "puede retrasar las revisiones en segundo plano (Telegram guarda mensajes hasta 24 "
         + "h). Reenvía datos nuevos: los agregaré a la app.",
        "sync_help_load": "📦 Reenvía aquí una confirmación de tarifa (texto, captura o PDF) para registrar una carga.",
        "sync_help_pay":
            "💰 Envía aquí un pago, liquidación o recibo de combustible (foto, captura o PDF) "
         + "para registrarlo.",
        "sync_processing": "Mensaje recibido. Lo leo ahora.",
        "sync_update_skipped_error": "Mensaje omitido por un error interno. Reenvíalo.",
        "sync_chat_not_authorized":
            "Este bot ya está vinculado a otro chat. Desvincúlalo en TruckoRig → Ajustes "
            + "→ Bot de Telegram.",
        "sync_link_code_invalid":
            "Código de vinculación inválido o faltante. Abre TruckoRig → Ajustes → "
            + "Bot de Telegram y toca 'Abrir bot y emparejar'.",
        "sync_chat_pair_required": "Para vincular este chat, pulsa Iniciar en Telegram o envía /start.",
        "sync_unpaired_replayed": "Se importaron %1$d mensaje(s) guardados antes de vincular este chat.",
        "sync_no_new_data": "🔄 Conexión establecida, pero no se encontraron datos nuevos para sincronizar.",
        "sync_stats":
            "📊 Estadísticas:\nCargas totales: %1$d\nEsta semana: %2$d\nBruto semanal: "
            + "$%3$s\nMillas semanales: %4$s",
        "sync_stats_km":
            "📊 Estadísticas:\nCargas totales: %1$d\nEsta semana: %2$d\nBruto semanal: "
            + "$%3$s\nKilómetros semanales: %4$s",
        "sync_dedup_running": "🔍 Escaneando la base de datos en busca de duplicados…",
        "sync_dedup_done_title": "🧹 Limpieza de duplicados completa",
        "sync_dedup_scanned": "• Cargas escaneadas: %1$d",
        "sync_dedup_deleted_loads": "• Cargas eliminadas: %1$d",
        "sync_dedup_deleted_paychecks": "• Pagos eliminados: %1$d",
        "sync_dedup_deleted_diesel": "• Registros de diésel eliminados: %1$d",
        "sync_dedup_duration": "• Tiempo: %1$d ms",
        "sync_dedup_none": "No se encontraron duplicados ✅",
        "sync_dedup_removed_loads": "Cargas eliminadas:",
        "sync_import_prompt":
            "📥 Modo importación activado\n\nEnvía:\n\n1. Archivos HTML de exportación de "
            + "Telegram Desktop\n   messages.html, messages2.html…\n   (Ajustes del chat "
            + "→ Exportar historial → HTML)\n\n2. Conversación de Amazon Relay (texto)\n\n3. "
            + "Página HTML o CSV / exportación de TruckoRig (.txt)\n\nLímite: 100 cargas "
            + "· archivo máx. 10 MB · tiempo de espera 30 s\n/cancel — cancelar",
        "sync_import_need_command": "Envía /import primero para empezar la importación.",
        "sync_import_empty_message": "❌ Mensaje vacío",
        "sync_import_analyzing": "⏳ Analizando mensaje…",
        "sync_import_progress": "⏳ Importación: %1$d/%2$d (%3$d%%)…",
        "sync_import_cancelled": "❌ Importación cancelada",
        "sync_import_and_restore_cancelled": "❌ Importación y restauración canceladas",
        "sync_import_too_many": "❌ Demasiadas cargas: %1$d (máximo %2$d)",
        "sync_import_timeout": "⏱️ Importación interrumpida: se superó el límite de %1$d s",
        "sync_import_nothing_found": "❌ No se encontraron cargas. Revisa el formato (Trip ID, Total Rate, PU/DEL).",
        "sync_import_error": "❌ Error de importación: %1$s",
        "sync_import_done_title": "✅ ¡Importación completa!",
        "sync_import_result_header": "📊 Resultado:",
        "sync_import_found": "• Encontradas: %1$d",
        "sync_import_added": "• Agregadas: %1$d ✅",
        "sync_import_updated": "• Actualizadas: %1$d 🔄",
        "sync_import_replaced": "• Reemplazadas: %1$d 🔄",
        "sync_import_skipped": "• Omitidas: %1$d ⏭️",
        "sync_import_failed": "• Errores: %1$d ❌",
        "sync_import_duration": "• Tiempo: %1$d ms",
        "sync_import_added_list": "📋 Cargas agregadas:",
        "sync_import_added_line": "%1$d. %2$s | %3$s | $%4$.2f",
        "sync_import_more": "…y %1$d cargas más",
        "sync_import_skipped_list": "⏭️ Omitidas:",
        "sync_import_failed_list": "❌ Errores de análisis:",
        "sync_import_reason_duplicate": "duplicado",
        "sync_import_reason_invalid": "datos no válidos",
        "sync_import_unsupported_file":
            "❌ Formato de archivo no admitido.\nAdmitidos: HTML (messages.html), JSON "
            + "(result.json) o .txt (exportación de TruckoRig).",
        "sync_import_file_too_large": "❌ Archivo demasiado grande (máx. %1$d MB)",
        "sync_import_downloading": "⏳ Descargando archivo %1$s…",
        "sync_import_download_failed": "❌ Error al descargar el archivo",
        "sync_import_telegram_export_detected": "📄 Exportación de Telegram detectada. Analizando mensajes…",
        "sync_import_html_analyzing": "📄 Archivo HTML. Analizando contenido…",
        "sync_import_file_name": "• Archivo: %1$s",
        "sync_import_files_processed": "• Archivos en esta importación: %1$d 📁",
        "sync_import_json_analyzing": "📄 Exportación JSON de Telegram. Analizando mensajes…",
        "sync_import_send_more":
            "Puedes enviar más archivos (messages2.html, result.json…) o texto.\nArchivos "
            + "en la sesión: %1$d · /cancel — cancelar",
        "sync_restore_manual_prompt": "🔄 Envíame mensajes viejos de cargas (uno o varios).\n\nPara salir: /cancel",
        "sync_restore_manual_added": "✅ Carga #%1$s agregada: %2$.0f millas por $%3$s",
        "sync_restore_manual_added_km": "✅ Carga #%1$s añadida: %2$.0f km por $%3$s",
        "sync_restore_manual_not_load": "❌ No parece una carga. Se omite.",
        "sync_restore_manual_cancelled": "Modo restaurar cancelado.",
        "sync_restore_not_active": "El modo restaurar no está activo.",
        "sync_load_missing_fields":
            "📦 Parece una carga, pero falta esto: %1$s.\nEnvía un archivo con esos campos "
            + "o agrega la carga en la app, donde puedes completarlos.",
        "sync_load_found_ask":
            "📦 Encontré: %1$s\nTodavía falta: %2$s\nResponde con el dato que falta o "
            + "agrega la carga en la app.",
        "sync_load_found_partial":
            "📦 Encontrado: %1$s\nTodavía falta: %2$s\nResponde con el primer dato que "
            + "falta y lo guardaré cuando no falte nada.",
        "sync_load_undo_done": "Quité la última carga que guardó este chat: %1$s",
        "sync_load_undo_none": "Este chat no tiene una carga para quitar.",
        "sync_load_rate_updated": "Tarifa actualizada para %1$s\n%2$s",
        "sync_load_rate_bad": "Envía /rate y el monto, por ejemplo /rate 2500",
        "sync_rate_parts_ask":
            "El total del documento es $%1$s.\nLinehaul + combustible + adicionales "
            + "suman $%2$s.\n¿Guardar el total del documento? O toca «Lo escribo» y envía "
            + "el monto que quieras.",
        "sync_teach_start":
            "Envía el texto de la confirmación de tarifa. Después envía el número de "
            + "carga y el total tal como están impresos. Recordaré esas etiquetas.",
        "sync_teach_ask_trip": "Envía el número de carga exactamente como aparece.",
        "sync_teach_ask_rate": "Envía la tarifa total exactamente como aparece, por ejemplo 2500.00.",
        "sync_teach_saved":
            "Guardado. La próxima vez, un documento con \"%1$s\" y \"%2$s\" usa esas etiquetas. "
            + "Amazon Relay y los brokers conocidos siguen primero.",
        "sync_teach_miss": "No encontré eso en el texto. Envíalo otra vez, como está impreso.",
        "sync_receipt_guess_paycheck": "Reconocido: pago",
        "sync_receipt_guess_diesel": "Reconocido: diésel",
        "sync_receipt_guess_def": "Reconocido: DEF",
        "sync_receipt_guess_load": "Reconocido: carga",
        "sync_receipt_guess_unknown": "Texto leído del archivo",
        "sync_receipt_ask_type": "¿Esto es una carga, diésel, DEF o pago?",
        "sync_paycheck_confirm_ask": "¿Es correcto este total del pago: $%1$s? Solo se guardará si lo confirmas.",
        "sync_paycheck_confirm_yes": "Sí, guardar",
        "sync_paycheck_confirm_no": "No",
        "sync_amount_confirm_ask": "¿Guardar $%1$s? Toca otro monto si no es correcto.",
        "sync_diesel_save_ask": "¿Guardar $%1$s?",
        "sync_amount_other_found": "Otros montos que encontré:",
        "sync_amount_or_type": "O escribe el número correcto, p. ej. 4040.30",
        "sync_amount_type_own": "Lo escribo yo",
        "sync_amount_type_prompt": "Envía el monto correcto, p. ej. 4040.30",
        "sync_amount_type_not_number": "Eso no parece un monto. Envía 4040.30 o toca Cancelar.",
        "sync_paycheck_amount_missing":
            "Parece un settlement, pero no se encontró el total neto. Envía un PDF "
            + "con capa de texto o escribe Grand Total.",
        "sync_receipt_btn_load": "Carga",
        "sync_receipt_btn_diesel": "Diésel",
        "sync_receipt_btn_def": "DEF",
        "sync_receipt_btn_paycheck": "Pago",
        "sync_receipt_cancelled": "No se guardó: cancelado.",
        "sync_receipt_expired": "El borrador venció. Envía el archivo de nuevo.",
        "sync_load_needs_review":
            "⚠️ Carga reconocida, pero revísala:\n%1$s\nGuárdala ahora (Sí) o corrígela "
            + "aquí (Editar).",
        "sync_load_review_yes": "Sí",
        "sync_load_review_edit": "Editar",
        "sync_load_review_dates_hint": "No se guardó nada. Revisa las fechas y agrega la carga en la app.",
        "sync_review_flag_rpm_low": "La tarifa por milla parece muy baja. Revisa la tarifa y las millas.",
        "sync_review_flag_rpm_high": "La tarifa por milla parece muy alta. Revisa la tarifa y las millas.",
        "sync_review_flag_revised": "Es una confirmación revisada. Compárala con la anterior.",
        "sync_review_flag_pickup_after_delivery": "La recogida es después de la entrega. Revisa las fechas.",
        "sync_review_flag_stop_order": "Las paradas no están en orden de tiempo. Revisa la lista de paradas.",
        "sync_receipt_need_choice": "Elige carga, diésel, DEF o pago.",
        "sync_receipt_load_parse_failed":
            "No se pudo armar una carga con este archivo. Envía una confirmación de "
            + "tarifa o texto con Rate / Miles / direcciones.",
        "sync_receipt_empty_ocr":
            "❓ No se pudo leer esto como una carga. Envía una captura nítida o el texto de la "
         + "carga, o introdúcela a mano en la app.",
        "sync_receipt_extract_failed": "No se pudo descargar el archivo: %1$s",
        "sync_parse_failed":
            "❓ No se reconoció como carga, pago o diésel. Envía texto con Trip ID / "
            + "Grand Total / fuel Total. /help — consejos.",
        "sync_ocr_disabled": "📷 OCR desactivado. Copia y envía el texto de la carga, settlement o recibo.",
        "sync_doc_not_supported":
            "📎 Para importar cargas, envía los archivos HTML de exportación de Telegram "
            + "(messages.html) o /import.",
        "sync_paycheck_exists": "El pago de la semana %1$d ya está en el diario. Envía uno nuevo para agregar otro.",
        "sync_last_paycheck": "Pago guardado: $%1$s (semana %2$d).",
        "sync_duplicate_diesel": "Esta carga de diésel ya está en el diario. Envía una nueva para agregar otra.",
        "sync_last_diesel": "Diésel guardado: $%1$s (semana %2$d).",
        "sync_last_def": "DEF guardado: $%1$s (semana %2$d).",
        "sync_diesel_not_found": "🔄 Sincronización correcta. No se encontraron datos nuevos de diésel (monto vacío).",
        "sync_paycheck_not_found": "🔄 Sincronización correcta. No se encontraron datos nuevos de pago (monto vacío).",
        "load_added": "✅ Nueva carga agregada: %1$s",
        "load_updated": "🔄 Carga actualizada: %1$s",
        "load_replaced": "🔄 Carga reemplazada: %1$s",
        "sync_replace_confirm":
            "⚠️ La carga %1$s ya está en el diario con datos diferentes. ¿Reemplazarla por la nueva?",
        "sync_replace_btn_replace": "Reemplazar",
        "sync_replace_btn_keep": "Mantener la anterior",
        "sync_replace_kept": "Se mantuvo la carga anterior %1$s. No cambió nada.",
        "sync_replace_expired": "Esta pregunta caducó. Envía el documento de nuevo.",
        "sync_paycheck_save_anyway": "Guardar de todos modos",
        "sync_diesel_sheet_saved": "⛽ Se agregaron %1$s cargas de combustible del archivo",
        "sync_diesel_sheet_no_new": "⛽ Todas las cargas de este archivo ya están en el diario.",
        "load_skipped": "⏭️ Omitida (sin cambios): %1$s",
        "changes_detected": "Se detectaron cambios",
        "common_cancel": "Cancelar",
        "telegram_export_caption": "📦 Exportación de cargas de TruckoRig del %s",
        "sync_edited_message_hint":
            "✏️ No aplico ediciones a un mensaje ya enviado. Envía de nuevo la carga o el documento "
         + "corregido como un mensaje nuevo.",
        "sync_export_failed": "No se pudo enviar la exportación. Intenta /export de nuevo.",
        "sync_export_no_loads": "Todavía no hay cargas para exportar.",
        "sync_amount_label_deductions": "deducciones",
        "sync_amount_label_gross": "bruto",
        "sync_amount_label_loads": "viajes",
        "sync_import_csv_analyzing": "📊 Analizando CSV…",
        "sync_import_error_generic": "La importación falló. Inténtalo de nuevo o envía otro archivo.",
        "sync_import_reason_auto_update_off": "actualización automática desactivada",
        "sync_import_reason_booked": "ya reservado",
        "sync_import_reason_no_changes": "sin cambios",
        "sync_import_reason_suspicious": "duplicado sospechoso",
        "sync_load_typo_again": "No lo entendí. Envía de nuevo el dato que falta (%1$s) o /cancel.",
        "sync_maintenance_receipt_in_app":
            "Agrega los recibos de mantenimiento en la app, en la pantalla Mantenimiento.",
        "sync_parse_unrecognized":
            "❓ No se pudo leer esto como una carga. Envía una captura nítida o el texto "
            + "de la carga, o introdúcela a mano en la app.",
        "sync_receipt_download_failed": "No se pudo descargar el archivo. Envíalo de nuevo.",
        "sync_teach_file_unsupported":
            "Para /teach, pega la confirmación como texto. En este paso no se admiten "
            + "archivos."
    ]
}
