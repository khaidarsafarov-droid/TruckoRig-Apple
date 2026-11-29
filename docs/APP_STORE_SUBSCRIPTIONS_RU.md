# Подписка TruckoRig Premium в App Store Connect

Инструкция для владельца аккаунта. Код уже ждёт эти продукты; ID должны совпасть **символ в символ**
с `TruckoRig/Domain/Premium/PremiumPolicy.swift`.

| Что | Значение в коде |
|---|---|
| Bundle ID | `com.truckorig` |
| Группа подписок (Reference Name) | `Premium` (Subscription Group ID `22623514`) |
| Месячный продукт (Product ID) | `premium_monthly_subscription` — уже создан |
| Годовой продукт (Product ID) | `premium_yearly_subscription` — создать (раздел 3) |
| Вводное предложение | бесплатный 1 месяц (Free Trial) |
| Цена США, месяц | $2.99 |
| Цена США, год | $24.99 |

Цены в приложении не зашиты: экран оплаты показывает `Product.displayPrice` из App Store
(в валюте страны покупателя). Если годовой продукт ещё не создан или не одобрен,
приложение просто не показывает выбор «Год» — ничего не ломается.

## Состояние на 29.11.2026 (проверено, ничего не менялось)

- Группа `Premium`, ID `22623514` — есть.
- `premium_monthly_subscription`: 1 месяц, $2.99, вводное предложение «первый месяц бесплатно»,
  статус **Prepare for Submission**.
- Месячная подписка **не прикреплена** к версии iOS **1.0**, которая сейчас
  **Waiting for Review** (сборка 5 / 1.6.0).
- Годового продукта нет.

Что это значит: первую подписку Apple проверяет только вместе с версией приложения. Пока она не
прикреплена, у ревьюера и у покупателей StoreKit не вернёт продукт — экран оплаты покажет кнопку
без цены, купить будет нельзя. Варианты (решать вам):
1. **Оставить 1.0 как есть** и прикрепить подписки к следующей версии (с этим кодом).
   Риск: ревьюер 1.0 может увидеть неработающую покупку и отклонить (Guideline 2.1).
2. **Отозвать 1.0 с ревью** (версия → **Remove from Review**), в разделе
   **In-App Purchases and Subscriptions** отметить `premium_monthly_subscription`
   (и годовой, если уже создан) и отправить заново. Очередь ревью начнётся сначала.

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

`premium_monthly_subscription` уже есть. Сверьте: 1 Month, $2.99, бесплатный первый месяц,
заполнены локализация и Review Information (иначе статус станет Missing Metadata).
Для справки — как он создаётся:

1. В группе `Premium` → **Subscriptions → Create**.
2. Reference Name: `Premium Monthly`, Product ID: `premium_monthly_subscription`.
3. **Subscription Duration:** 1 Month.
4. **Subscription Prices → Add Subscription Price** → страна United States → **$2.99** →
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
4. **Subscription Prices** → United States → **$24.99** → **Next → Confirm**.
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

## 5. Бесплатный месяц (Introductory Offer)

Для **каждого** продукта: продукт → **Subscription Prices → View all Subscription Pricing →
Introductory Offers → Set Up Introductory Offer**:
- Countries: все (All).
- Start date: сегодня, End date: **No End Date**.
- Type: **Free**, Duration: **1 Month**.

Apple даёт вводное предложение один раз на группу: кто уже брал бесплатный месяц на одном
плане, на другом его не получит. Приложение это видит само (`introductoryOffer`) и меняет
надпись кнопки.

> Gemini советовал 14 дней для месяца и 1 месяц для года. Сейчас в коде и в текстах
> «1 месяц бесплатно» для обоих — так проще и честно. Если решите сделать 14 дней на месяц,
> скажите: нужно поменять тексты (`premium.subscribe*`, `premium.legal.*`).

## 6. Отправка на ревью

- Новые подписки уходят на проверку **вместе с версией приложения**: на странице версии в разделе
  **In-App Purchases and Subscriptions** нажмите **Select In-App Purchases or Subscriptions** и
  отметьте `premium_monthly_subscription` и `premium_yearly_subscription`.
- Сейчас месячный **не прикреплён** к 1.0 (Waiting for Review) — см. «Состояние» выше.
- После первого одобрения следующие подписки этой группы можно отправлять и отдельно от версии.
- Статус продукта должен быть **Ready to Submit**. Если он **Missing Metadata** — не хватает
  локализации, цены или скриншота для ревью.

## 7. Проверка без публикации

- **В Xcode:** схема `TruckoRig` уже использует `TruckoRig/Resources/Premium.storekit`
  (в нём оба продукта, $2.99 и $24.99, бесплатный месяц).
- **Sandbox:** App Store Connect → **Users and Access → Sandbox → Test Accounts → +**.
  На iPhone: Настройки → App Store → Sandbox Account. В TestFlight-сборке оплата не списывается.
- Что проверить: на экране оплаты две карточки «Месяц» и «Год», цены из App Store,
  «Год» с пометкой экономии; после покупки Premium включается сразу; после возврата
  (Sandbox → Clear Purchase History или refund) Premium выключается при следующем открытии
  приложения.

## Что сделать владельцу

1. Решить судьбу 1.0: оставить или отозвать и отправить заново с подпиской (раздел «Состояние»).
2. Создать `premium_yearly_subscription` в группе `Premium` (ID `22623514`) за $24.99 (раздел 3).
3. Поставить годовой план уровнем 1, месячный — уровнем 2 (раздел 4).
4. Включить бесплатный месяц на годовом плане (раздел 5).
5. При отправке версии с этим кодом прикрепить **оба** продукта:
   `premium_monthly_subscription` и `premium_yearly_subscription` (раздел 6).

Публиковать сборку и отправлять на ревью — только по вашему решению.
