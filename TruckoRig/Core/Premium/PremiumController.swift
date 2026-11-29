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
    static func reminderBody(trialEnd: Date, price: String?, locale: Locale) -> String {
        let date = DateUtils.mediumDate(trialEnd, locale: locale)
        guard let shown = PremiumPolicy.displayPrice(price) else {
            return String(localized: "premium.reminder.body.noPrice \(date)", locale: locale)
        }
        return String(localized: "premium.reminder.body \(date) \(shown)", locale: locale)
    }
}

/// Premium entitlement, the one-time offer, and the three-day reminder.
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
    /// Saved loads, for the optional «everything open until the 3rd load» mode.
    var loadCountProvider: () -> Int = { 0 }

    /// What the gates check: a real subscription, or (only when `UpsellPolicy.unlockPremiumUntilFirstOffer`
    /// is switched on) a journal with fewer than `UpsellPolicy.firstOfferLoadCount` loads.
    /// Offers, banners and trial reminders look at `subscriptionActive` only.
    var isActive: Bool {
        subscriptionActive
            || isOpenWeek
            || UpsellPolicy.premiumUnlockedByLoads(loadCount: loadCountProvider())
    }

    /// First launch, for the open week (`OpenWeekPolicy.days`). Nil in tests and previews.
    var openWeekStart: Date?

    /// Everything is open in the first week after install.
    var isOpenWeek: Bool {
        _ = revision
        return OpenWeekPolicy.isOpen(start: openWeekStart, now: now())
    }

    /// «Premium открыт ещё N дней» while the week runs and the driver has not subscribed.
    var openWeekDaysLeft: Int? {
        _ = revision
        guard !subscriptionActive else { return nil }
        let left = OpenWeekPolicy.daysLeft(start: openWeekStart, now: now())
        return left > 0 ? left : nil
    }

    /// The one paywall when the open week ends.
    var shouldShowOpenWeekEnd: Bool {
        _ = revision
        guard didRefresh else { return false }
        return OpenWeekPolicy.endOfferDue(
            start: openWeekStart,
            now: now(),
            subscribed: subscriptionActive,
            alreadyShown: UserDefaults.standard.bool(forKey: Self.openWeekEndShownKey)
        )
    }

    static let openWeekEndShownKey = "truckorig.premium.openWeekEndShown"

    func markOpenWeekEndShown() {
        UserDefaults.standard.set(true, forKey: Self.openWeekEndShownKey)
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
            openWeekStart = FirstLaunchStore().ensure()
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

    func displayPrice(for plan: PremiumPlan) -> String? {
        catalog.displayPrice(for: plan)
    }

    func includesFreeMonth(for plan: PremiumPlan) -> Bool {
        catalog.includesFreeMonth(for: plan)
    }

    /// Free-month end StoreKit reported for the active trial, and its purchase id.
    var trialEnd: Date? {
        _ = revision
        return store.read().trialEnd
    }

    var trialPurchaseID: String {
        _ = revision
        return store.read().purchaseID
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
        return PremiumCopy.reminderBody(trialEnd: end, price: state.formattedPrice ?? catalog.displayPrice, locale: localeProvider())
    }

    func observeMaintenanceActions(_ handler: @escaping (String, String) -> Void) {
        notificationDelegate.onMaintenance = handler
    }

    /// The delegate has to exist before a tap on a notification launches the process.
    func installNotificationDelegate() {
        UNUserNotificationCenter.current().delegate = notificationDelegate
    }

    func start() {
        guard listen == nil else { return }
        UNUserNotificationCenter.current().delegate = notificationDelegate
        listen = Task { [weak self] in
            await self?.refresh()
            guard let self else { return }
            for await _ in self.gateway.updates() {
                await self.refresh()
            }
        }
    }

    func refresh() async {
        let loaded = (try? await gateway.loadCatalog()) ?? catalog
        let entitlement = try? await gateway.currentEntitlement()
        await apply(entitlement: entitlement, catalog: loaded, now: now())
    }

    /// Launch and every return to the foreground. Catches refunds and expiries on the next resume.
    func refreshIfStale() async {
        revision += 1 // the open week is time-based: recheck it on every return to the app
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
        } catch {
            purchaseError = String(localized: "premium.purchase.unavailable", locale: localeProvider())
        }
    }

    func restore() async {
        purchaseError = nil
        do {
            try await gateway.restore()
            await refresh()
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
                    body: PremiumCopy.reminderBody(trialEnd: end, price: state.formattedPrice, locale: locale),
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
