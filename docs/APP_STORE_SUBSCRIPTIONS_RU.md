# Подписка TruckoRig Premium в App Store Connect

Инструкция для владельца аккаунта. Код уже ждёт эти продукты; ID должны совпасть **символ в символ**
с `TruckoRig/Domain/Premium/PremiumPolicy.swift`.

| Что | Значение в коде |
|---|---|
| Группа подписок (Reference Name) | `Premium` |
| Месячный продукт (Product ID) | `premium_monthly_subscription` |
| Годовой продукт (Product ID) | `premium_yearly_subscription` |
| Вводное предложение | бесплатный 1 месяц (Free Trial) |
| Цена США, месяц | $2.99 |
| Цена США, год | $24.99 |

Цены в приложении не зашиты: экран оплаты показывает `Product.displayPrice` из App Store
(в валюте страны покупателя). Если годовой продукт ещё не создан или не одобрен,
приложение просто не показывает выбор «Год» — ничего не ломается.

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

## 2. Месячный продукт (если ещё не создан)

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

1. В **той же** группе `Premium` → **Subscriptions → Create**.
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

- Новые подписки уходят на проверку **вместе с новой сборкой приложения**: при отправке версии
  в разделе **In-App Purchases and Subscriptions** отметьте `premium_yearly_subscription`
  (и месячный, если он ещё не одобрен).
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

1. Создать `premium_yearly_subscription` в группе `Premium` за $24.99 (раздел 3).
2. Поставить годовой план уровнем 1 (раздел 4).
3. Включить бесплатный месяц на годовом плане (раздел 5).
4. Отметить продукт при следующей отправке версии на ревью (раздел 6).

Публиковать сборку и отправлять на ревью — только по вашему решению.
