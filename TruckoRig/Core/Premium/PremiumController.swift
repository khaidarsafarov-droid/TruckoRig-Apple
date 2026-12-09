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
    private var listen: Task<Void, Never>?

    #if SIDELOAD
    private(set) var subscriptionActive = true
    #else
    private(set) var subscriptionActive = false
    #endif
    private(set) var didRefresh = false
    /// What the gates check: a real subscription, or the 14-day in-app trial.
    /// Banners and store-trial reminders look at `subscriptionActive` only.
    var isActive: Bool {
        subscriptionActive || isInAppTrial
    }

    /// First launch (Keychain), the start of the in-app trial. Nil in tests and previews.
    var trialStart: Date?

    /// Every feature is open for `ReverseTrialPolicy.days` after the first launch.
    var isInAppTrial: Bool {
        _ = revision
        return ReverseTrialPolicy.isOpen(start: trialStart, now: now())
    }

    /// Passive badge «Premium: осталось N дн.» on the Premium screen.
    var trialDaysLeft: Int? {
        _ = revision
        guard !subscriptionActive else { return nil }
        let left = ReverseTrialPolicy.daysLeft(start: trialStart, now: now())
        return left > 0 ? left : nil
    }

    /// Trial start as epoch millis, for the backup file.
    var trialStartMillis: Int64? {
        trialStart.map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) }
    }

    func adoptEarlierTrialStart(millis: Int64) {
        guard millis > 0 else { return }
        adoptEarlierTrialStart(Date(timeIntervalSince1970: TimeInterval(millis) / 1000))
    }

    /// A restored backup can only move the start earlier, and the Keychain follows.
    /// Without a recorded start (tests, previews) nothing changes.
    func adoptEarlierTrialStart(_ candidate: Date?) {
        guard trialStart != nil else { return }
        guard let earliest = ReverseTrialPolicy.earliest(trialStart, candidate), earliest != trialStart else { return }
        trialStart = earliest
        FirstLaunchStore().lower(to: earliest)
        revision += 1
    }

    private(set) var catalog = PremiumCatalog(displayPrice: nil, includesFreeMonth: true)
    private(set) var purchaseError: String?
    private(set) var revision = 0
    /// Plan of the active subscription, when StoreKit said which one.
    private(set) var activePlan: PremiumPlan?
    /// Last time StoreKit answered. In memory only: a new launch always asks again.
    private(set) var lastCheck: Date?

    var now: () -> Date = Date.init
    var calendar = Calendar.current
    var localeProvider: () -> Locale = { .autoupdatingCurrent }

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
    convenience init() {
        self.init(
            gateway: StoreKitPremiumGateway(),
            notifications: SystemTrialNotificationCenter(),
            store: PremiumLocalStore.standard()
        )
        if UITestLaunch.isEnabled {
            markOfferHandled()
        } else {
            trialStart = FirstLaunchStore().ensure()
            #if !SIDELOAD
            subscriptionActive = store.cachedEntitled()
            #endif
        }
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
        guard listen == nil else { return }
        UNUserNotificationCenter.current().delegate = notificationDelegate
        listen = Task { [weak self] in
            guard let self else { return }
            // The transaction listener has to be running before the first catalog call returns,
            // so an unfinished transaction can be finished without waiting on Product.products.
            let updates = self.gateway.updates()
            async let firstRefresh: Void = self.refresh()
            var sawUpdate = false
            for await _ in updates {
                if !sawUpdate {
                    _ = await firstRefresh
                    sawUpdate = true
                }
                await self.refresh()
            }
            if !sawUpdate {
                _ = await firstRefresh
            }
        }
    }

    func refresh() async {
        let loaded = (try? await gateway.loadCatalog()) ?? catalog
        do {
            let entitlement = try await gateway.currentEntitlement()
            await apply(entitlement: entitlement, catalog: loaded, now: now())
        } catch {
            // The store did not answer. Keep the last confirmed entitlement.
            subscriptionActive = store.cachedEntitled()
            didRefresh = true
            lastCheck = now()
            revision += 1
        }
    }

    /// Launch and every return to the foreground. Catches refunds and expiries on the next resume.
    func refreshIfStale() async {
        revision += 1 // the in-app trial is time-based: recheck it on every return to the app
        guard listen != nil else { return }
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
            await cancelPendingReminder()
            store.clearActiveTrial()
        }
        revision += 1
        await syncReminder(now: now)
        #endif
    }

    func purchase(plan: PremiumPlan = .monthly) async {
        purchaseError = nil
        do {
            switch try await gateway.purchase(plan: plan) {
            case .success, .pending:
                markOfferHandled()
                await refresh()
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
        purchaseError = nil
        do {
            try await gateway.restore()
            await refresh()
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
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: trigger)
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
