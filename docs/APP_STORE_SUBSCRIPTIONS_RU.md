# Подписка TruckoRig Premium в App Store Connect

Инструкция для владельца аккаунта. Код уже ждёт эти продукты; ID должны совпасть **символ в символ**
с `TruckoRig/Domain/Premium/PremiumPolicy.swift`.

| Что | Значение в коде |
|---|---|
| Bundle ID | `com.truckorig` |
| Группа подписок (Reference Name) | `Premium` (Subscription Group ID `22623514`) |
| Месячный продукт (Product ID) | `premium_monthly_subscription` — уже создан |
| Годовой продукт (Product ID) | `premium_yearly_subscription` — создать (раздел 3) |
| Вводное предложение (сейчас в ASC) | месяц: бесплатный 1 месяц. **Предложено:** месяц — 7 дней или без пробного; год — 14 или 30 дней (раздел 5, только после вашего «да») |
| Пробный период в приложении | 14 дней всё открыто с первого запуска (без App Store, без карты) |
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

## 5. Пробный период: в приложении и в App Store

### 5.1. В приложении (уже в коде, ничего настраивать не надо)

С первого запуска **14 дней открыто всё**, включая Premium, — без карты и без App Store.
Дата первого запуска хранится в Keychain (переживает переустановку) и пишется в бэкап
(`trialStartedAt`); при восстановлении берётся **самая ранняя** дата, так что пробный период не
обнулить. С 15-го дня Premium-разделы показываются размытыми с реальными цифрами водителя и
кнопкой «открыть в Premium». В приложении максимум 3 касания (день 7, день 12, первый запуск после
14-го дня), без рекламных пуш-уведомлений.

### 5.2. В App Store (Introductory Offer) — предложение, ничего не менялось

Поскольку 14 дней водитель уже получил в приложении, длинный бесплатный период в App Store
дублирует его. Предлагаемая схема (**включать только после вашего «да»**):
- **Месяц** (`premium_monthly_subscription`): **7 дней бесплатно** или **без пробного**.
  Сейчас там стоит «первый месяц бесплатно» — его нужно заменить или удалить.
- **Год** (`premium_yearly_subscription`): **14 или 30 дней бесплатно** — склоняет к годовому плану.

Как поменять у месячного продукта:
1. **Monetization → Subscriptions → Premium → Premium Monthly**.
2. **Subscription Prices → View all Subscription Pricing → Introductory Offers**.
3. У текущего предложения «Free, 1 Month» нажмите на него → **End Offer** (или поставьте
   End date: сегодня). Действующие пробные периоды у уже подписавшихся не прервутся.
4. Если выбрали 7 дней: **Set Up Introductory Offer** → Countries: **All** → Start date: сегодня,
   End date: **No End Date** → Type: **Free** → Duration: **1 Week** → **Next → Confirm**.
   Если выбрали «без пробного» — шаг 4 пропустите.

Как включить у годового продукта (после его создания, раздел 3):
1. **Premium Yearly → Subscription Prices → View all Subscription Pricing → Introductory Offers →
   Set Up Introductory Offer**.
2. Countries: **All**, Start date: сегодня, End date: **No End Date**.
3. Type: **Free**, Duration: **2 Weeks** (14 дней) или **1 Month** (30 дней) → **Next → Confirm**.

Важно:
- Apple даёт вводное предложение **один раз на группу**: кто уже брал пробный период на одном
  плане, на другом его не получит. Приложение это видит само (`introductoryOffer`) и не обещает
  пробный период тому, кому он не положен.
- Цены и сроки в приложении не зашиты: суммы берутся из `Product.displayPrice`. Но надписи
  кнопок «первый месяц бесплатно» (`premium.subscribe*`, `premium.legal.*`) рассчитаны на месяц:
  если выберете 7 дней / 14 дней / без пробного, скажите — поправлю тексты отдельным PR
  до отправки версии.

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
  (в нём оба продукта, $2.99 и $24.99, бесплатный месяц — локальный тестовый файл, на App Store не влияет).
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
4. Решить пробный период в App Store (раздел 5.2): месяц — 7 дней или без пробного;
   год — 14 или 30 дней. Поменять в ASC только после вашего решения; тексты кнопок я подгоню.
5. При отправке версии с этим кодом прикрепить **оба** продукта:
   `premium_monthly_subscription` и `premium_yearly_subscription` (раздел 6).

Публиковать сборку и отправлять на ревью — только по вашему решению.
