# Подписка TruckoRig Premium в App Store Connect

Инструкция для владельца аккаунта. Код уже ждёт эти продукты; ID должны совпасть **символ в символ**
с `TruckoRig/Domain/Premium/PremiumPolicy.swift`.

| Что | Значение в коде |
|---|---|
| Bundle ID | `com.truckorig` |
| Группа подписок (Reference Name) | `Premium` (Subscription Group ID `22623514`) |
| Месячный продукт (Product ID) | `premium_monthly_subscription` — уже создан |
| Годовой продукт (Product ID) | `premium_yearly_subscription` — создать (раздел 3) |
| Вводное предложение (решение 8.12.2026) | месяц и год — **14 дней бесплатно** (2 недели; раздел 5.2) |
| Пробный период в приложении | 14 дней всё открыто с первого запуска (без App Store, без карты) |
| Цена США, месяц | $4.99 — ввести в App Store Connect, не в коде |
| Цена США, год | $49.99 — ввести в App Store Connect, не в коде |

Цены в приложении не зашиты: экран оплаты показывает `Product.displayPrice` из App Store
(в валюте страны покупателя), эквивалент месяца считает из `price` и `priceFormatStyle`,
а длину пробного периода — из `introductoryOffer`. Если годовой продукт ещё не создан или не
одобрен, приложение просто не показывает выбор «Год».

Версия **1.6.5, сборка 7** сейчас на ревью. Пока она там, продукты и вводные предложения в
App Store Connect не менять: цена $4.99 / $49.99 и пробный период **14 дней на обоих планах**
— после одобрения этой сборки.

## Состояние на 29.11.2026 (со слов владельца; здесь ничего не менялось)

- Группа `Premium`, ID `22623514` — есть.
- `premium_monthly_subscription`: 1 месяц, $2.99, вводное предложение «первый месяц бесплатно».
- Версия iOS **1.0** **отправлена заново** вместе с группой `Premium` и прикреплённой
  `premium_monthly_subscription` — статус **Waiting for Review**.
- Годового продукта пока нет.

Что из этого следует:
1. **Пока 1.0 на ревью, месячную подписку и её вводное предложение не трогайте.** Любая правка
   подписки, которая проверяется вместе с версией, может сбросить её в «Developer Action Needed»
   или вызвать вопросы ревьюера.
2. **Сборка 1.0 обещает «1 месяц бесплатно»** (старые тексты). Если сменить предложение на 14 дней,
   пока в магазине стоит 1.0, покупатель увидит «месяц», а получит 14 дней — это вводит в
   заблуждение (Guideline 3.1.2 / 2.3). Поэтому порядок такой:
   - дождаться одобрения 1.0 (с «1 месяц бесплатно»);
   - собрать следующую версию с кодом из этого PR (длину пробного периода он берёт из StoreKit,
     а если App Store её не вернул — пишет 14 дней и для месяца, и для года);
   - менять вводное предложение месяца на 14 дней (2 недели) **в день выпуска** этой версии (раздел 5.2).
3. Годовой продукт создаётся в той же группе (раздел 3) и уходит на ревью со следующей версией
   (или отдельно — после того, как первая подписка группы одобрена).

## 0. Перед началом

- Нужна роль **Account Holder** или **Admin**.
- В **Business** (раньше «Agreements, Tax, and Banking») должен быть подписан
  **Paid Apps Agreement** и заполнены банк и налоги. Без этого продукты не будут загружаться.

## 1. Группа подписок

1. App Store Connect → **Apps** → **TruckoRig** → слева **Monetization → Subscriptions**.
2. Если группы `Premium` ещё нет: **Subscription Groups → +**, Reference Name: `Premium` → **Create**.
3. В группе: **App Store Localization → +** — добавьте English (U.S.) и Russian:
   - Subscription Group Display Name: `TruckoRig Premium`
   - App Name Display Options: `TruckoRig`

## 2. Месячный продукт (уже создан — только сверить)

`premium_monthly_subscription` уже есть. После ревью 1.6.5 сверьте: 1 Month, $4.99, пробный период 14 дней,
заполнены локализация и Review Information (иначе статус станет Missing Metadata).
Для справки — как он создаётся:

1. В группе `Premium` → **Subscriptions → Create**.
2. Reference Name: `Premium Monthly`, Product ID: `premium_monthly_subscription`.
3. **Subscription Duration:** 1 Month.
4. **Subscription Prices → Add Subscription Price** → страна United States → **$4.99** →
   App Store сам посчитает остальные страны → **Next → Confirm**.
5. **App Store Localization → +** (English и Russian):
   - Display Name: `TruckoRig Premium`
   - Description: `Telegram import, analytics, map, taxes and export.` /
     `Telegram-бот, аналитика, карта, налоги и выгрузка.`
6. **Review Information:** скриншот экрана оплаты (можно из TestFlight) и заметка для ревью:
   `Open Settings → TruckoRig Premium → Subscribe.`

## 3. Годовой продукт (новое)

1. В **той же** группе `Premium` (ID `22623514`) → **Subscriptions → Create**.
2. Reference Name: `Premium Yearly`, Product ID: `premium_yearly_subscription`.
3. **Subscription Duration:** 1 Year.
4. **Subscription Prices** → United States → **$49.99** → **Next → Confirm**.
5. **App Store Localization** (English и Russian):
   - Display Name: `TruckoRig Premium (yearly)` / `TruckoRig Premium (год)`
   - Description: `All Premium tools, billed once a year.` / `Все функции Premium, оплата раз в год.`
6. **Review Information:** тот же скриншот и заметка.

## 4. Уровни внутри группы (Subscription Levels)

В группе откройте **Edit Subscription Levels** (или перетащите):
- **Уровень 1:** `Premium Yearly`
- **Уровень 2:** `Premium Monthly`

Так переход с месяца на год считается апгрейдом и срабатывает сразу, а с года на месяц —
с конца оплаченного года. Одновременно две подписки у водителя не будет.

## 5. Пробный период: в приложении и в App Store

### 5.1. В приложении (уже в коде, ничего настраивать не надо)

С первого запуска **14 дней открыто всё**, включая Premium, — без карты и без App Store.
Дата первого запуска хранится в Keychain (переживает переустановку) и пишется в бэкап
(`trialStartedAt`); при восстановлении берётся **самая ранняя** дата, так что пробный период не
обнулить. С 15-го дня Premium-разделы показываются размытыми с реальными цифрами водителя и
кнопкой «открыть в Premium». В приложении максимум 3 касания (день 7, день 12, первый запуск после
14-го дня), без рекламных пуш-уведомлений.

### 5.2. В App Store (Introductory Offer): месяц и год — 14 дней

Решение владельца от 8.12.2026: оба плана — 14 дней (2 недели). Здесь только инструкция: в App Store Connect ничего не менялось.
Делать **после одобрения 1.0** и **к выпуску** версии с новыми текстами (см. «Состояние»).
Нужна роль Account Holder, Admin, App Manager или Marketing. Справка Apple: «Set up introductory
offers for auto-renewable subscriptions».

**Месяц — `premium_monthly_subscription`: заменить «1 месяц бесплатно» на 14 дней (2 недели)**

Готовое вводное предложение Apple редактировать не даёт (только дату окончания): длину меняют
новым предложением. Новое предложение с более поздней датой начала само заменяет старое с этой
даты (на страну допускается одно текущее и одно будущее), поэтому старое удалять не обязательно.
1. App Store Connect → **Apps → TruckoRig → Subscriptions** → группа **Premium** →
   **Premium Monthly** (`premium_monthly_subscription`).
2. Раздел **Subscription Prices** → **View all Subscription Pricing** → вкладка
   **Introductory Offers** → **Set Up Introductory Offer** (или **+**).
3. Countries or Regions: **выбрать все** → **Next**.
4. Start Date: **дата выпуска следующей версии** (можно запланировать заранее; «сегодня» — сразу),
   End Date: **No End Date** → **Next**.
5. Type: **Free**, Duration: **2 Weeks** → **Next** → проверить → **Confirm**.
6. Проверьте вкладку: «Free · 1 Month» действует до даты из п. 4, дальше «Free · 2 Weeks · No End
   Date». Кто уже начал бесплатный месяц, доживает его — Apple его не прерывает.
   Если хотите убрать старое предложение вручную: наведите на правый край его строки →
   кнопка **—** → **Delete** (только после того, как новое создано, чтобы не было дня без пробного).

**Год — `premium_yearly_subscription`: 14 дней бесплатно** (после создания продукта, раздел 3)
1. **Apps → TruckoRig → Subscriptions → Premium → Premium Yearly** (`premium_yearly_subscription`).
2. **Subscription Prices** → **View all Subscription Pricing** → **Introductory Offers** →
   **Set Up Introductory Offer**.
3. Countries or Regions: **выбрать все** → **Next**.
4. Start Date: **сегодня** (или дата выпуска версии), End Date: **No End Date** → **Next**.
5. Type: **Free**, Duration: **2 Weeks** → **Next** → проверить → **Confirm**.

Что важно знать:
- Вводное предложение Apple даёт **один раз на группу**: кто уже брал пробный период на месяце,
  на годе его не получит (и наоборот). Приложение спрашивает StoreKit
  (`isEligibleForIntroOffer`) и не обещает пробный период тому, кому он не положен.
- Длина пробного периода в текстах приложения берётся из StoreKit
  (`Product.subscription.introductoryOffer`: период × количество). Если App Store её не вернул,
  приложение пишет 14 дней и для месяца, и для года. Цены — только `Product.displayPrice`.
- Напоминание о конце пробного периода приходит за 2 дня до конца (14 дней — на 12-й день),
  с ценой и периодом выбранного плана («/ мес» или «/ год»). Это не реклама,
  а предупреждение перед списанием. Касание дня 12 у пробного периода внутри приложения
  (без покупки) остаётся отдельно.
- Локальный файл `TruckoRig/Resources/Premium.storekit` уже настроен так же (P2W на обоих планах) — только для
  проверки в Xcode, на App Store он не влияет.

## 6. Отправка на ревью

- Новые подписки уходят на проверку **вместе с версией приложения**: на странице версии в разделе
  **In-App Purchases and Subscriptions** нажмите **Select In-App Purchases or Subscriptions** и
  отметьте `premium_monthly_subscription` и `premium_yearly_subscription`.
- 1.0 уже отправлена с группой `Premium` и месячной подпиской (Waiting for Review). Годовой
  прикрепите к следующей версии — см. «Состояние» выше.
- После первого одобрения следующие подписки этой группы можно отправлять и отдельно от версии.
- Статус продукта должен быть **Ready to Submit**. Если он **Missing Metadata** — не хватает
  локализации, цены или скриншота для ревью.

## 7. Проверка без публикации

- **В Xcode:** схема `TruckoRig` уже использует `TruckoRig/Resources/Premium.storekit`
  (в нём оба продукта, $4.99 и $49.99, пробный период 14 дней на обоих — локальный тестовый файл, на App Store не влияет).
- **Sandbox:** App Store Connect → **Users and Access → Sandbox → Test Accounts → +**.
  На iPhone: Настройки → App Store → Sandbox Account. В TestFlight-сборке оплата не списывается.
- Что проверить: на экране оплаты две карточки «Месяц» и «Год», цены из App Store,
  «Год» с пометкой экономии; после покупки Premium включается сразу; после возврата
  (Sandbox → Clear Purchase History или refund) Premium выключается при следующем открытии
  приложения.

## Что сделать владельцу

1. Дождаться одобрения 1.6.5 (сборка 7). Пока она на ревью, подписку и цены не менять.
2. Создать `premium_yearly_subscription` в группе `Premium` (ID `22623514`) за $49.99 (раздел 3),
   если его ещё нет, и выставить месячную цену $4.99.
3. Поставить годовой план уровнем 1, месячный — уровнем 2 (раздел 4).
4. В день выпуска следующей версии (с новыми текстами): месяц и год — 14 дней (2 недели) вместо
   1 месяца на месячном плане (раздел 5.2).
5. При отправке версии с этим кодом прикрепить **оба** продукта:
   `premium_monthly_subscription` и `premium_yearly_subscription` (раздел 6).

Публиковать сборку и отправлять на ревью — только по вашему решению.
