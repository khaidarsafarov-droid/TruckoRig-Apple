# TruckoRig для iOS

Нативный iOS-порт Android-приложения [TruckoRig / MyFinance](https://github.com/khaidarsafarov-droid/MyFinance) —
журнала дальнобойщика: рейсы, зарплата, дизель, ТО, фото и сканы документов.

Данные живут на телефоне. Облачного сервера, Supabase и REST-синхронизации в этом клиенте нет.

| | |
|---|---|
| Язык | Swift 5.9+ |
| UI | SwiftUI, iOS 17+ |
| База | GRDB + SQLCipher, ключ в Keychain |
| Данные | Только на телефоне, без логина |
| Карты | Google Maps SDK for iOS 11.4.0 |
| OCR | Vision (`VNRecognizeTextRequest`, ru + en) |
| Локализация | String Catalog (`.xcstrings`): английский, русский, испанский и французский для каждой строки |

## Только доллары США

Журнал ведётся в долларах США при любом регионе телефона: водитель в России всё равно считает
американские расчёты. Суммы форматирует `USMoneyFormat` (локаль `en_US`, `USD`), курсов валют и
выбора валюты нет. Мили и километры переключаются отдельно (`MeasurementSystem`); отчёты, виджет и
ответы Telegram остаются на английском, а в экранах приложения подписи берутся из каталога строк.
Даты форматируют кэшированные `DateFormatter` (`DateFormatCache`, `DateUtils`).

## Как открыть

```bash
open TruckoRig.xcodeproj
```

Проект собирается схемой `TruckoRig` (iOS 17+). Перед запуском на устройстве укажите свою
`DEVELOPMENT_TEAM` и включите App Groups (`group.com.truckorig`).

Шрифты лежат в репозитории: DM Sans для латиницы и Roboto как запасной для кириллицы
(у DM Sans нет кириллицы, и на Android русский текст рисуется Roboto). Лицензии — OFL и Apache,
см. [`TruckoRig/Resources/DM-Sans/README.md`](TruckoRig/Resources/DM-Sans/README.md).

## Тесты доменного слоя

Вся бизнес-логика (парсер Relay, недельная математика, калькуляторы цели и RPM) лежит в
`TruckoRig/Domain` и не зависит ни от SwiftUI, ни от базы. Поэтому её можно собрать и
прогнать без Xcode — хоть на Linux-раннере:

```bash
swift test
```

Доменные тесты: парсинг реальных сообщений Relay, определение года по истории чата, недельные
границы на стыке лет, статусы темпа, дедуп Trip ID, CSV round-trip, напоминание за три дня до конца
бесплатного периода App Store, снапшот виджета, deep link `truckorig://`, файл бэкапа в формате Android v2
(Gson, BOM, отказ от более новой схемы), Telegram Bot API (токен, long poll,
привязка чата, команды, импорт экспорта, чеки) и карта (штаты отправления, рейтинг RPM,
периоды, полигоны GeoJSON).

Шифрование, Keychain и одноразовый перенос из SwiftData проверяются целью `TruckoRigTests` на
симуляторе. Workflow `.github/workflows/macos.yml` на бесплатном `macos-latest` собирает приложение
без команды разработчика и вшивает `keychain-access-groups` (`Tools/SimulatorHost.entitlements`)
в секцию `__entitlements` хоста, как Xcode для симулятора, чтобы тесты пароля базы и токена бота
реально выполнялись.
Пропуск этих тестов валит job. Тот же job гоняет `TruckoRigUITests` на iPhone, включая сохранение
рейса, и пишет сводку code coverage в summary. Проверки идут на каждый push и pull request в `main`.
Какие status checks владелец включает как обязательные — в
[docs/CI_REQUIRED_CHECKS.md](docs/CI_REQUIRED_CHECKS.md). Linux-workflow по-прежнему гоняет доменные
тесты, файл проекта, каталог строк и SwiftLint.

Установка на iPhone с Windows и бесплатным Apple ID: [docs/SIDELOAD_RU.md](docs/SIDELOAD_RU.md).
Workflow **Sideload IPA** собирает пакет на pull request и по кнопке Run workflow, а неподписанный `.ipa` выкладывает только после push в `main`. Имя артефакта — `TruckoRig-unsigned-ipa-<sha коммита>`.

## TestFlight

Для выкладки нужен платный [Apple Developer Program](https://developer.apple.com/programs/)
($99 в год). Mac не нужен. Пошаговый список с Windows, идентификаторы и имена секретов:
[docs/RELEASE_SECRETS_RU.md](docs/RELEASE_SECRETS_RU.md).

Workflow `.github/workflows/testflight.yml` не запускается на pull request. Его стартуют
вручную или тегом `v*`. Если нет секрета Apple, job падает до подписи и пишет только имя
секрета. Номер сборки — `github.run_number`. Без `GOOGLE_MAPS_API_KEY` job предупреждает
и продолжает сборку: холст карты остаётся пустым.

Release-сборка подписывается Team ID из секрета `APPLE_TEAM_ID` (файл
`Config/Signing.local.xcconfig`, в git не входит). В ней остаются iCloud Documents
(`iCloud.com.truckorig`), App Group `group.com.truckorig`, виджет `com.truckorig.widget`
и расширение «Поделиться» `com.truckorig.share`.
Премиум в Release закрыт. Неподписанный Sideload IPA этих возможностей не содержит.

## Структура

```
TruckoRig/
├── App/          TruckoRigApp, AppState (composition root), RootView
├── Core/
│   ├── Models/         сущности журнала + производные поля
│   ├── Persistence/    SQLCipher (GRDB), репозитории, JSON-бэкап, мост к виджету
│   ├── Theme/          палитра Midnight & Gold, DM Sans + Roboto, soft UI
│   └── Utils/          даты, форматтеры, OCR, локация фото, логи
├── Domain/       чистая логика: парсеры, калькуляторы, модели (без UI и БД)
├── Features/     по экрану на папку, у каждого — @Observable ViewModel
├── Shared/       переиспользуемые компоненты
└── Resources/    Assets, Localizable.xcstrings, Info.plist, entitlements

TruckoRigWidget/  виджет недельной цели
Tools/            генератор и валидатор Xcode-проекта
Tests/            тесты доменного слоя (SwiftPM, Linux)
TruckoRigTests/   тесты шифрования и миграции (XCTest, симулятор)
```

## Ключевые инварианты

Это то, что нельзя сломать при доработках — каждый пункт закрыт кодом и/или тестом.

1. **Local-first.** Любая мутация сразу пишется в зашифрованную базу. Всё идёт через
   `LoadRepository` / `FinanceRepository` / `MediaRepository`, напрямую из View в базу никто не пишет.
2. **Дедуп по Trip ID.** `LoadRepository.create` отклоняет уже существующий `tripId` ошибкой
   `duplicateTripId`, UI показывает алерт. Relay пересылает один и тот же рейс десятки раз.
3. **`parsedAt` неизменяем.** Ставится один раз при создании; при редактировании меняется только
   `updatedAt`. При восстановлении из бэкапа `parsedAt` тоже не переписывается.
4. **Один локальный магазин.** База — `TruckoRig_local.sqlite` (SQLCipher, 256-битный пароль в
   Keychain, `AfterFirstUnlockThisDeviceOnly`). Логина нет: журнал открывается сразу. Если на
   телефоне остался файл от старого Sign in with Apple, он один раз переезжает в
   `TruckoRig_local.store`, а тот один раз копируется в зашифрованную базу и затем удаляется
   вместе с любым старым `.premigration`. Пароль с телефона не уезжает; перенос журнала — JSON-бэкап.
5. **Валидация парсера.** Рейс принимается, только если есть Trip ID, Total Rate > 0 и хотя бы
   один адрес PU или DEL. Иначе возвращается типизированная ошибка, и пользователь видит, чего
   именно не хватило.
6. **Недельная цель.** Активные дни = длительность от первого PU до окончания (override водителя
   или последний DEL), округление вверх, минимум 1 день. Для закрытых недель `dailyTargetNeeded`
   равен нулю, а не «весь остаток за один день».
7. **Виджет.** Обновляется сразу после сохранения/удаления рейса и после смены недельной цели
   через App Group `group.com.truckorig`. Расширение не открывает SQLCipher и не получает ключ:
   приложение заранее считает неделю теми же `GoalMoneyMath` / `WeeklyGoalCalculator` и кладёт
   в группу только готовые числа. Кнопки Камера, Сканер и Дизель открывают приложение по
   `truckorig://`.

## Бэкап

В Settings: «Создать файл бэкапа» и «Восстановить из файла». Файл — тот же JSON, что Android
пишет вручную: `TruckoRig_Backup_yyyyMMdd_HHmmss.json`, схема 2 (грузы, зарплаты, дизель, ТО и
настройки). Обмен через Files (`fileExporter` / `fileImporter`). Восстановление заменяет журнал.
Если на телефоне есть правки новее `exportedAt` файла, приложение спрашивает ещё раз. Файл новее
поддерживаемой схемы не принимается. UTF-8 BOM в начале файла снимается. Старый
`.truckorig.json` (снапшот аккаунта) этим импортом не читается.

Фото и сканы, привязанные к грузам, которых нет в файле, удаляются. Остальные медиафайлы остаются.
Токен Telegram в файл не попадает.

iCloud Drive хранит тот же JSON: `TruckoRig_Backup_<account>.json` в контейнере
`iCloud.com.truckorig`. Фото и сканы лежат рядом, отдельными файлами в `Media/<account>/`,
со своим `manifest.json`. В JSON они не входят, схема остаётся Android v2. Файл, удалённый
на телефоне, из iCloud сам не стирается и при восстановлении скачивается снова; убрать копию
можно только в приложении «Файлы». Тяжёлая выгрузка идёт фоновой задачей и ждёт зарядку, а
при включённом «Только по Wi-Fi» — ещё и Wi-Fi. Токен и секреты не выгружаются. CloudKit нет.

## Telegram

В Настройках → Telegram бот: токен от @BotFather, проверка `getMe`, привязка чата ссылкой
`https://t.me/<бот>?start=<код>`. Кнопка «Открыть BotFather» сначала пробует `tg://resolve?domain=BotFather`,
затем `https://t.me/BotFather`. Токен на экране не показывается и в бэкап не попадает.

Бот принимает тот же текст, что Android: рейс Relay, зарплату, дизель и DEF (с кнопками суммы),
`/start` `/help` `/status` `/stats` `/dedup` `/import` `/cancel` `/restore` `/undo` `/rate` `/teach`,
HTML/JSON-экспорт Telegram. Потяните журнал вниз — ответ «Синхронизация Telegram запущена», если токен сохранён.

## Карты

Экран «Карта» повторяет Android: средний RPM по штату отправления за неделю, месяц или год,
полигоны штатов, легенда, чипы, сброс и полноэкранный режим. Ключ Maps SDK for iOS в репозиторий
не коммитится. Без ключа проект собирается, а вместо карты показывается «Maps key not configured»
(«Ключ карт не настроен»).

1. В [Google Cloud Console](https://console.cloud.google.com/) откройте APIs & Services → Library и включите **Maps SDK for iOS**.
2. APIs & Services → Credentials → Create credentials → API key.
3. Ограничьте ключ: Application restrictions → **iOS apps**, bundle id `com.truckorig`. API restrictions — Maps SDK for iOS.
4. Скопируйте `Config/Secrets.example.xcconfig` в `Config/Secrets.xcconfig`. Этот файл в `.gitignore`.
5. Впишите ключ одной строкой: `GOOGLE_MAPS_API_KEY = ваш_ключ`
6. Пересоберите приложение. `Config/Maps.xcconfig` подставляет значение в `Info.plist` (`GMSApiKey`). Пустая строка — это нормальный режим CI.

Не коммитьте `Config/Secrets.xcconfig` и не вставляйте ключ в `project.pbxproj`.

Геолокация для карты не запрашивается — как на Android. Строка `NSLocationWhenInUseUsageDescription`
уже есть и относится к месту съёмки фото, не к карте.

## Осознанные отличия от Android-версии

Это не упущения, а решения; если нужно иначе — поменять несложно.

- **Даты вместо миллисекунд.** Там, где в Room лежали `Long` (`firstPuMillis`, `lastDelMillis`),
  здесь `Date?` (`firstPickupAt`, `lastDeliveryAt`). Значение то же, тип идиоматичный для Swift.
- **Часовой пояс остановки учитывается.** Relay печатает `07/06 08:00 EDT`. Мы разбираем и
  аббревиатуру пояса тоже, поэтому длительность PU→DEL корректна при пересечении поясов. При этом
  день рейса берётся ровно тот, что напечатан (`localDay`), а не пересчитанный в пояс телефона, —
  иначе рейс «прыгал» бы между неделями при переезде водителя.
- **Неделя не ISO.** Как и в Android: неделя начинается с воскресенья (настраивается),
  неделя №1 — та, в которую попадает 1 января. Номера недель совпадают с Android для того же рейса.
- **Без Tesseract.** Vision распознаёт русский и английский на устройстве; вторая OCR-библиотека
  добавила бы десятки мегабайт ради того же результата.
- **Файл бэкапа — JSON Android v2.** Имя `TruckoRig_Backup_yyyyMMdd_HHmmss.json`. Внутри грузы,
  зарплаты, дизель, ТО и настройки, без байтов фото, сканов и чеков и без токена бота. В iCloud
  байты фото и сканов лежат отдельными файлами рядом с JSON, не внутри него. `accountId`
  локального журнала — `local_dev`, как у Android без входа. Файл чужого аккаунта не применяется.
  Google Drive с iOS снят: нет Google Sign-In, `GIDClientID`, схемы OAuth и фоновой задачи
  `com.truckorig.drive-sync`. Кодек, сопоставление журнала и правила конфликта переименованы в
  `Backup*` и ими пользуется iCloud Drive. Ktor и Supabase не используются. Экспорт для
  бухгалтера — книга Excel (.xlsx) с теми же листами, колонками и итогами, что Android SpreadsheetML.
  Список прочих расходов остаётся CSV, как в Android.
- **Telegram — бот на телефоне.** Токен от @BotFather вводится в Настройках или на последнем
  шаге первого запуска и лежит в Keychain (`com.truckorig.telegram-bot-token`). Приложение само
  ходит в `https://api.telegram.org` через `URLSession`: `getMe`, имя TruckoRig, команды, меню,
  фото, long poll `getUpdates` (25 с, `message` и `callback_query`). Серверного inbox, webhook и
  Ktor нет. Пока приложение на экране, опрос идёт в цикле; в фоне — `BGProcessingTask`
  `com.truckorig.telegram-sync` (сеть, не чаще раза в 15 минут) и догон при следующем открытии.
  Постоянного уведомления, как у Android foreground service, нет. Раздел в Настройках закрыт
  Premium, как вход в экран бота на Android; сам опрос стартует, если токен уже сохранён.
  PDF и DOCX бот не читает (та же строка, что на Android). Подписи `/teach` запоминаются, но
  шаблоны брокера в разбор Relay не подставляются. Подтверждение «rate part» не перенесено.
- **Чеки.** Дизель, зарплата и ТО читают фото через Vision (ru + en) и те же разборщики текста,
  что Android. Стоянка, весы и мойка хранят фото чека без распознавания — как в Android.
- **Камера в симуляторе.** Если камеры нет, кнопка «Фото» открывает библиотеку снимков.
- **Отзыв.** Экран «Что улучшить» собирает то же письмо (`mailto:truckorig@gmail.com`) и не
  отправляет его сам. В подписи строка системы — `iOS`, а не `Android`.
- **Дизель.** Поля одометра и штата, уже бывшие в iOS, сохранены: Android-модель заправки их не
  требует, но существующие строки из них не выбрасываются.
- **Карта.** Та же географическая эффективность, что на Android: штат отправления, периоды
  7 / 30 / 365 дней, тап по полигону, чипы шести штатов с наибольшим гроссом, сброс (в сессии
  показывает все штаты, в хранилище пустая строка, при следующем запуске снова Kentucky),
  камера `39.5, -98.35`, зум карточки 4 и полного экрана 3.5, без поворота и наклона.
  Маршрутов рейса, пинов фото, АЗС, кластеров и «моего местоположения» нет — их нет и на
  Android-карте. Имена штатов английские (`USStates` и Puerto Rico): Android в этой подписи
  держит русский каталог даже для английской локали. Кнопки «+» и «−» свои: у Maps SDK for iOS
  нет системных zoom controls. `equipmentType` и deadhead читаются из extras бэкапа, если
  они записаны; в агрегате штата типы техники смешиваются, как на Android. `MapStateMetrics`
  (штат назначения) перенесён и покрыт тестами, отдельного экрана у него нет. Кнопка карты на
  карточке рейса убрана. Экран закрыт Premium. Пока ключ не задан, списки под картой остаются,
  а холст заменяется текстом.

## Xcode-проект генерируется

`TruckoRig.xcodeproj/project.pbxproj` собирается скриптом из дерева файлов, чтобы добавление
Swift-файла не превращалось в ручную правку pbxproj и конфликты при мерже:

```bash
python3 Tools/generate_xcodeproj.py   # после добавления/переименования файлов
python3 Tools/validate_pbxproj.py     # проверка ссылок и структуры, без Xcode
python3 Tools/check_strings.py        # ключи в коде против каталога строк
swiftlint lint --strict               # новые замечания сверх swiftlint-baseline.json
```

Виджет собирает общий с приложением набор файлов (снапшот цели, deep link, тема, форматтеры) —
список в `WIDGET_SHARED_SOURCES` в генераторе. SQLCipher в расширение не попадает.

Манифест приватности (`PrivacyInfo.xcprivacy`) лежит в приложении, виджете и расширении
«Поделиться». Трекинга нет, список собранных типов пуст: журнал, фото, имя, адрес и ставки
разработчику не отправляются. Копия в iCloud — закрытый контейнер iCloud Drive этого Apple ID,
файл запечатывается на телефоне. `UserDefaults` объявлен причиной `CA92.1` (только свои
настройки). Размер файла внутри контейнера приложения и расширения «Поделиться» — `C617.1`.
Maps SDK for iOS 11.4.0 прикладывает свой манифест: когда карта открыта, Google получает
диагностику (сбои и производительность), идентификатор устройства, «другие данные» и
взаимодействие с продуктом. Ответы App Privacy в App Store Connect должны совпадать с этим
манифестом SDK, а не с «Data Not Collected». Пока нет `GOOGLE_MAPS_API_KEY`, карта не
запускается, но манифест SDK всё равно входит в отчёт архива. `ITSAppUsesNonExemptEncryption`
стоит `false`: шифрование стандартное и защищает журнал водителя (ECCN 5D992). Основание и то,
что владелец отвечает в App Store Connect, — в [docs/EXPORT_COMPLIANCE.md](docs/EXPORT_COMPLIANCE.md).
Ключ в plist снимает вопросник с каждой сборки, но не заменяет запись в App Information.

## Локализация

Все строки — в `TruckoRig/Resources/Localizable.xcstrings` (английский, русский, испанский и французский; испанский не ограничен Premium). Суммы остаются в долларах США при любом языке.
Ключи в коде литеральные, а `Tools/check_strings.py` в CI сверяет каталог с кодом: пропущенный
перевод, осиротевший ключ или несовпадение числа `%@`/`%lld` между языками валят проверку.
Доменный слой локализации не знает: ошибки — типизированные значения, а их текст живёт в
`Shared/Components/DomainMessages.swift`.

Локальная подписка для отладки — `TruckoRig/Resources/Premium.storekit` (группа `Premium`,
`premium_monthly_subscription` и `premium_yearly_subscription`). Файл для Xcode задаёт $4.99 и
$49.99 и вводные 7 и 14 дней; на экран эти числа не зашиты. Длину приложение берёт из StoreKit
`introductoryOffer`, при отсутствии — 7 и 14 дней. Цену на экранах берём только из StoreKit
(`Product.displayPrice`, `price` и `priceFormatStyle`); годовой план
скрыт, если App Store его не вернул. Как завести продукты в App Store Connect —
[docs/APP_STORE_SUBSCRIPTIONS_RU.md](docs/APP_STORE_SUBSCRIPTIONS_RU.md). Схема `TruckoRig`
подхватывает этот файл. Кадры 06 и 07 для App Store лежат в `store/app-store/` и
собираются `python3 Tools/render_app_store_screenshots.py`.
