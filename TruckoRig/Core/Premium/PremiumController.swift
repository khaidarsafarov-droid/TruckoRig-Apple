import Foundation
import Observation
import UserNotifications

enum PremiumCopy {
    static func locale(for language: AppLanguage) -> Locale {
        if let identifier = language.localeIdentifier {
            return Locale(identifier: identifier)
        }
        return .autoupdatingCurrent
    }

    /// No StoreKit price means no number in the text, never a hardcoded US price.
    /// The period follows the plan, so a yearly trial never reads «в месяц».
    static func reminderBody(trialEnd: Date, price: String?, plan: PremiumPlan? = nil, locale: Locale) -> String {
        let date = DateUtils.mediumDate(trialEnd, locale: locale)
        guard let shown = PremiumPolicy.displayPrice(price) else {
            return String(localized: "premium.reminder.body.noPrice \(date)", locale: locale)
        }
        let perPeriod = plan == .annual
            ? String(localized: "premium.plan.perYear \(shown)", locale: locale)
            : String(localized: "premium.plan.perMonth \(shown)", locale: locale)
        return String(localized: "premium.reminder.body \(date) \(perPeriod)", locale: locale)
    }
}

/// Premium entitlement, the one-time offer, and the reminder two days before the store trial ends.
@MainActor
@Observable
final class PremiumController {
    private let gateway: any PremiumGateway
    private let notifications: any TrialNotificationCenter
    private let store: PremiumLocalStore
    private let notificationDelegate = TrialNotificationDelegate()
    /// First catalog read. Independent of the transaction listener so a slow product list
    /// cannot delay `transaction.finish()`.
    private var refreshTask: Task<Void, Never>?
    private var updatesTask: Task<Void, Never>?

    #if SIDELOAD
    private(set) var subscriptionActive = true
    #else
    private(set) var subscriptionActive = false
    #endif
    private(set) var didRefresh = false
    /// What the gates check: an active store subscription, including its introductory free trial.
    /// A first-launch date left by the old on-device trial does not grant Premium.
    var isActive: Bool {
        PremiumPolicy.isPremium(storeSubscriptionActive: subscriptionActive)
    }

    private(set) var catalog = PremiumCatalog(displayPrice: nil, includesFreeMonth: false)
    private(set) var purchaseError: String?
    /// True while a purchase or restore sheet is in flight. A second tap is ignored.
    private(set) var isPurchasing = false
    private(set) var revision = 0
    /// Plan of the active subscription, when StoreKit said which one.
    private(set) var activePlan: PremiumPlan?
    /// False once the driver turned auto-renew off in the App Store (Android isAutoRenewing, GB-138 6.4).
    private(set) var autoRenews = true
    /// Last time StoreKit answered. In memory only: a new launch always asks again.
    private(set) var lastCheck: Date?

    var now: () -> Date = Date.init
    var calendar = Calendar.current
    var localeProvider: () -> Locale = { .autoupdatingCurrent }
    /// Quiet hours (enabled, start hour, end hour). The trial reminder moves out of them (GB-138 7.9).
    /// Quiet window in minutes from midnight.
    var quietHoursProvider: () -> (enabled: Bool, start: Int, end: Int) = {
        (false, QuietHours.defaultStartMinutes, QuietHours.defaultEndMinutes)
    }

    init(
        gateway: any PremiumGateway,
        notifications: any TrialNotificationCenter,
        store: PremiumLocalStore
    ) {
        self.gateway = gateway
        self.notifications = notifications
        self.store = store
        notificationDelegate.onOpen = { [weak self] in
            Task { @MainActor in
                await self?.manage()
            }
        }
    }

    /// StoreKit-backed controller used by the running app.
    /// UI tests use a local stand-in: xcodebuild does not attach the StoreKit file on this simulator.
    convenience init() {
        if UITestLaunch.isEnabled {
            self.init(
                gateway: UITestPremiumGateway(),
                notifications: SystemTrialNotificationCenter(),
                store: PremiumLocalStore.standard()
            )
        } else {
            self.init(
                gateway: StoreKitPremiumGateway(),
                notifications: SystemTrialNotificationCenter(),
                store: PremiumLocalStore.standard()
            )
        }
        prepareForLaunch()
    }

    /// Launch setup that does not ask StoreKit. The old first-launch key is left where it is.
    func prepareForLaunch() {
        if UITestLaunch.isEnabled {
            markOfferHandled()
            return
        }
        #if !SIDELOAD
        subscriptionActive = store.cachedEntitled()
        #endif
    }

    /// Does not start StoreKit. Previews and storage tests use this.
    convenience init(inactiveStore: PremiumLocalStore? = nil) {
        let defaults = UserDefaults(suiteName: "com.truckorig.premium.inactive") ?? .standard
        self.init(
            gateway: InactivePremiumGateway(),
            notifications: SystemTrialNotificationCenter(),
            store: inactiveStore ?? PremiumLocalStore(defaults: defaults)
        )
    }

    /// Monthly price from StoreKit, or `nil`. Never a hardcoded catalog price.
    var displayPrice: String? {
        PremiumPolicy.displayPrice(catalog.displayPrice)
    }

    /// Annual price from StoreKit. `nil` hides the annual choice.
    var annualDisplayPrice: String? {
        catalog.offersAnnual ? catalog.displayPrice(for: .annual) : nil
    }

    var annualSavingsPercent: Int? {
        catalog.annualSavingsPercent
    }

    /// Yearly price divided by 12, already formatted by StoreKit. `nil` hides the line.
    var annualPerMonthDisplayPrice: String? {
        PremiumPolicy.displayPrice(catalog.annualPerMonthDisplayPrice)
    }

    /// How much the year saves, already formatted by StoreKit. Nil hides it.
    var annualSavingsDisplayPrice: String? {
        PremiumPolicy.displayPrice(catalog.annualSavingsDisplayPrice)
    }

    func displayPrice(for plan: PremiumPlan) -> String? {
        catalog.displayPrice(for: plan)
    }

    func includesFreeMonth(for plan: PremiumPlan) -> Bool {
        catalog.includesFreeMonth(for: plan)
    }

    func trialLength(for plan: PremiumPlan) -> StoreTrialLength {
        catalog.trialLength(for: plan)
    }

    var includesFreeMonth: Bool {
        catalog.includesFreeMonth
    }

    var shouldShowFirstRun: Bool {
        _ = revision
        guard didRefresh else { return false }
        return PremiumPolicy.shouldPromptForSubscription(
            subscribed: subscriptionActive,
            offerAlreadyHandled: store.wasOfferHandled()
        )
    }

    var shouldShowBanner: Bool {
        _ = revision
        let decision = TrialReminderPolicy.decide(
            premiumActive: subscriptionActive,
            state: store.read(),
            now: now()
        )
        return decision.showBanner
    }

    var reminderText: String {
        let state = store.read()
        guard let end = state.trialEnd else { return "" }
        return PremiumCopy.reminderBody(
            trialEnd: end,
            price: state.formattedPrice ?? activePlan.flatMap { catalog.displayPrice(for: $0) } ?? catalog.displayPrice,
            plan: activePlan,
            locale: localeProvider()
        )
    }

    func observeGoalTaps(_ handler: @escaping () -> Void) {
        notificationDelegate.onGoal = handler
    }

    func observeMaintenanceActions(_ handler: @escaping (String, String) -> Void) {
        notificationDelegate.onMaintenance = handler
    }

    func observeNotificationRoutes(_ handler: @escaping (NotificationTapRoute) -> Void) {
        notificationDelegate.onRoute = handler
    }

    /// The delegate has to exist before a tap on a notification launches the process.
    func installNotificationDelegate() {
        UNUserNotificationCenter.current().delegate = notificationDelegate
    }

    func start() {
        guard refreshTask == nil, updatesTask == nil else { return }
        UNUserNotificationCenter.current().delegate = notificationDelegate
        refreshTask = Task { [weak self] in
            await self?.refresh()
        }
        updatesTask = Task { [weak self] in
            guard let self else { return }
            for await _ in self.gateway.updates() {
                await self.refresh()
            }
        }
    }

    func refresh() async {
        // Catalog and entitlement are asked together, and the catalog gets a short deadline so an
        // offline launch is not stuck waiting for the product list (GB-138 6.1).
        async let entitlementRead = gateway.currentEntitlement()
        async let catalogRead = loadCatalogWithDeadline()
        do {
            let entitlement = try await entitlementRead
            let loaded = await catalogRead ?? catalog
            await apply(entitlement: entitlement, catalog: loaded, now: now())
        } catch {
            if let loaded = await catalogRead { catalog = loaded }
            // The store did not answer. Keep the last confirmed entitlement.
            subscriptionActive = store.cachedEntitled()
            didRefresh = true
            lastCheck = now()
            revision += 1
        }
    }

    /// Product list with a deadline so offline refresh can finish from on-device entitlements.
    private func loadCatalogWithDeadline(seconds: Double = 5) async -> PremiumCatalog? {
        await withTaskGroup(of: PremiumCatalog?.self) { group in
            group.addTask { try? await self.gateway.loadCatalog() }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? nil
        }
    }

    /// Launch and every return to the foreground. Catches refunds and expiries on the next resume.
    func refreshIfStale() async {
        revision += 1 // the store-trial reminder is time-based: recheck the banner on every return
        guard refreshTask != nil || updatesTask != nil else { return }
        guard PremiumPolicy.shouldRefreshOnForeground(now: now(), lastCheck: lastCheck) else { return }
        await refresh()
    }

    func apply(entitlement: PremiumEntitlement?, catalog: PremiumCatalog, now: Date) async {
        #if SIDELOAD
        self.catalog = catalog
        didRefresh = true
        lastCheck = now
        subscriptionActive = true
        revision += 1
        SmartFileQuota.publishPremium(true, defaults: SmartFileQuota.appGroupDefaults() ?? .standard)
        return
        #else
        self.catalog = catalog
        didRefresh = true
        lastCheck = now
        // Price of the plan the driver is on (monthly or annual), as StoreKit formats it.
        let price = entitlement?.plan.flatMap { catalog.displayPrice(for: $0) }
            ?? catalog.displayPrice
            ?? entitlement?.displayPrice
        if let entitlement, entitlement.isActive {
            subscriptionActive = true
            store.setCachedEntitled(true)
            activePlan = entitlement.plan
            autoRenews = entitlement.willAutoRenew
            markOfferHandled()
            let trialEnd = StoreKitTrialEnd.date(from: entitlement.facts)
            if let trialEnd, now < trialEnd {
                store.recordTrial(purchaseID: entitlement.purchaseID, trialEnd: trialEnd, price: price)
            } else {
                await cancelPendingReminder()
                store.clearActiveTrial()
            }
        } else {
            subscriptionActive = false
            store.setCachedEntitled(false)
            activePlan = nil
            autoRenews = true
            await cancelPendingReminder()
            store.clearActiveTrial()
        }
        revision += 1
        SmartFileQuota.publishPremium(
            isActive,
            defaults: SmartFileQuota.appGroupDefaults() ?? .standard
        )
        await syncReminder(now: now)
        #endif
    }

    func purchase(plan: PremiumPlan = .monthly) async {
        guard !isPurchasing else { return }
        isPurchasing = true
        defer { isPurchasing = false }
        purchaseError = nil
        do {
            switch try await gateway.purchase(plan: plan) {
            case .success:
                markOfferHandled()
                await refresh()
            case .pending:
                purchaseError = String(localized: "premium.purchase.pending", locale: localeProvider())
            case .cancelled:
                break
            case .unavailable:
                purchaseError = String(localized: "premium.purchase.unavailable", locale: localeProvider())
            }
        } catch is CancellationError {
            return
        } catch {
            purchaseError = String(localized: "premium.purchase.unavailable", locale: localeProvider())
        }
    }

    func restore() async {
        guard !isPurchasing else { return }
        isPurchasing = true
        defer { isPurchasing = false }
        purchaseError = nil
        do {
            try await gateway.restore()
            await refresh()
            if !subscriptionActive {
                purchaseError = String(localized: "premium.restore.empty", locale: localeProvider())
            }
        } catch is CancellationError {
            return
        } catch {
            purchaseError = String(localized: "premium.purchase.unavailable", locale: localeProvider())
        }
    }

    func manage() async {
        await gateway.showManageSubscriptions()
    }

    func declineFirstRun() {
        markOfferHandled()
    }

    func dismissBanner() {
        store.dismissBanner(store.read().purchaseID)
        revision += 1
    }

    func clearPurchaseError() {
        purchaseError = nil
    }

    private func markOfferHandled() {
        guard !store.wasOfferHandled() else { return }
        store.markOfferHandled()
        revision += 1
    }

    private func syncReminder(now: Date) async {
        let state = store.read()
        let decision = TrialReminderPolicy.decide(premiumActive: subscriptionActive, state: state, now: now)
        switch decision.work {
        case .cancel:
            await cancelPendingReminder()
            store.markScheduled(nil)
        case .keep:
            break
        case .enqueue:
            guard let trigger = decision.triggerAt, let end = state.trialEnd else { return }
            let granted = await permissionGranted()
            guard granted else { return }
            let locale = localeProvider()
            let quiet = quietHoursProvider()
            let fireAt = QuietHours.adjustedFireDate(
                trigger, startMinutes: quiet.start, endMinutes: quiet.end, enabled: quiet.enabled, calendar: calendar
            ) ?? trigger
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireAt)
            do {
                try await notifications.add(
                    id: PremiumReminder.notificationID(purchaseID: state.purchaseID),
                    title: String(localized: "premium.reminder.title", locale: locale),
                    body: PremiumCopy.reminderBody(
                        trialEnd: end,
                        price: activePlan.flatMap { catalog.displayPrice(for: $0) } ?? state.formattedPrice,
                        plan: activePlan,
                        locale: locale
                    ),
                    actionTitle: String(localized: "settings.premium.manage", locale: locale),
                    components: components
                )
                store.markScheduled(trigger)
                if decision.postNotification {
                    store.markNotified(state.purchaseID)
                }
            } catch {
                store.markScheduled(nil)
            }
        }
    }

    private func permissionGranted() async -> Bool {
        if UITestLaunch.suppressesSystemPrompts { return false }
        switch await notifications.authorization() {
        case .authorized:
            return true
        case .denied:
            return false
        case .notDetermined:
            return await notifications.requestAuthorization()
        }
    }

    private func cancelPendingReminder() async {
        let purchaseID = store.read().purchaseID
        guard !purchaseID.isEmpty else { return }
        notifications.remove(identifiers: [PremiumReminder.notificationID(purchaseID: purchaseID)])
    }
}
