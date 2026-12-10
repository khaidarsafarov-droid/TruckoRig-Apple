import UserNotifications
import XCTest
@testable import TruckoRig

@MainActor
final class TrialReminderControllerTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private var notifications: FakeTrialNotifications!
    private var controller: PremiumController!
    private let trialEnd = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    override func setUp() async throws {
        suiteName = "com.truckorig.premium.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        notifications = FakeTrialNotifications()
        controller = PremiumController(
            gateway: FakePremiumGateway(),
            notifications: notifications,
            store: PremiumLocalStore(defaults: defaults)
        )
        controller.calendar = calendar
        controller.localeProvider = { Locale(identifier: "en") }
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
        controller = nil
        defaults = nil
    }

    func testTransactionListenerStartsBeforeTheFirstRefreshReturns() async {
        let gateway = OrderingPremiumGateway()
        let local = PremiumController(
            gateway: gateway,
            notifications: notifications,
            store: PremiumLocalStore(defaults: defaults)
        )
        local.start()
        for _ in 0..<40 where !gateway.catalogReturned {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(gateway.catalogReturned)
        XCTAssertTrue(
            gateway.updatesStartedBeforeCatalogReturned,
            "Transaction.updates must be iterating before the first refresh returns"
        )
    }

    func testTrialOfferStaysOffUntilTheStoreConfirmsIt() async {
        XCTAssertFalse(controller.includesFreeMonth)
        XCTAssertFalse(controller.includesFreeMonth(for: .annual))
    }

    func testDoesNotScheduleWithoutPermission() async {
        notifications.permission = .denied
        await controller.apply(
            entitlement: trialEntitlement(),
            catalog: PremiumCatalog(displayPrice: "$2.99", includesFreeMonth: true),
            now: trialEnd.addingTimeInterval(-10 * 86_400)
        )
        XCTAssertTrue(notifications.added.isEmpty)
        XCTAssertEqual(notifications.authorizationRequests, 0)
    }

    func testRestoreWithoutASubscriptionSaysSo() async {
        let local = PremiumController(
            gateway: FakePremiumGateway(),
            notifications: notifications,
            store: PremiumLocalStore(defaults: defaults)
        )
        local.localeProvider = { Locale(identifier: "en") }
        await local.restore()
        XCTAssertFalse(local.subscriptionActive)
        XCTAssertEqual(local.purchaseError, "No active subscription found for this Apple ID.")
    }

    func testPendingPurchaseExplainsTheWait() async {
        let gateway = FakePremiumGateway()
        gateway.purchaseOutcome = .pending
        let store = PremiumLocalStore(defaults: defaults)
        let local = PremiumController(
            gateway: gateway,
            notifications: notifications,
            store: store
        )
        local.localeProvider = { Locale(identifier: "en") }
        await local.purchase()
        XCTAssertFalse(local.subscriptionActive)
        XCTAssertFalse(store.wasOfferHandled())
        let pending = "Your subscription is pending approval in the App Store. "
            + "Access will unlock automatically once approved."
        XCTAssertEqual(local.purchaseError, pending)
    }

    func testDoesNotScheduleWhenThePromptIsDeclined() async {
        notifications.permission = .notDetermined
        notifications.grant = false
        await controller.apply(
            entitlement: trialEntitlement(),
            catalog: PremiumCatalog(displayPrice: "$2.99", includesFreeMonth: true),
            now: trialEnd.addingTimeInterval(-10 * 86_400)
        )
        XCTAssertEqual(notifications.authorizationRequests, 1)
        XCTAssertTrue(notifications.added.isEmpty)
    }

    func testSchedulesOneCalendarNotificationPerPurchase() async {
        notifications.permission = .authorized
        let now = trialEnd.addingTimeInterval(-10 * 86_400)
        let catalog = PremiumCatalog(displayPrice: "2,99 €", includesFreeMonth: true)
        await controller.apply(entitlement: trialEntitlement(), catalog: catalog, now: now)
        await controller.apply(entitlement: trialEntitlement(), catalog: catalog, now: now)

        XCTAssertEqual(notifications.added.count, 1)
        let request = notifications.added[0]
        XCTAssertEqual(request.id, "truckorig.trial.1001")
        XCTAssertFalse(request.repeats)
        let trigger = TrialReminderPolicy.triggerDate(trialEnd: trialEnd)
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: trigger)
        XCTAssertEqual(request.components.year, parts.year)
        XCTAssertEqual(request.components.month, parts.month)
        XCTAssertEqual(request.components.day, parts.day)
        XCTAssertEqual(request.components.hour, parts.hour)
        XCTAssertEqual(request.components.minute, parts.minute)
        XCTAssertTrue(request.body.contains("2,99 €"))
        XCTAssertFalse(request.body.contains("Google Play"))
    }

    func testCancelsTheNotificationWhenTheTrialEnds() async {
        notifications.permission = .authorized
        await controller.apply(
            entitlement: trialEntitlement(),
            catalog: PremiumCatalog(displayPrice: "$2.99", includesFreeMonth: true),
            now: trialEnd.addingTimeInterval(-10 * 86_400)
        )
        XCTAssertEqual(notifications.added.count, 1)

        await controller.apply(
            entitlement: trialEntitlement(),
            catalog: PremiumCatalog(displayPrice: "$2.99", includesFreeMonth: true),
            now: trialEnd
        )
        XCTAssertEqual(notifications.removed, ["truckorig.trial.1001"])
        XCTAssertFalse(controller.shouldShowBanner)
    }

    func testCancelsTheNotificationWhenTheSubscriptionEnds() async {
        notifications.permission = .authorized
        await controller.apply(
            entitlement: trialEntitlement(),
            catalog: PremiumCatalog(displayPrice: "$2.99", includesFreeMonth: true),
            now: trialEnd.addingTimeInterval(-24 * 60 * 60)
        )
        await controller.apply(
            entitlement: nil,
            catalog: PremiumCatalog(displayPrice: "$2.99", includesFreeMonth: true),
            now: trialEnd.addingTimeInterval(-24 * 60 * 60)
        )
        XCTAssertEqual(notifications.removed, ["truckorig.trial.1001"])
        XCTAssertFalse(controller.isActive)
    }

    func testBannerDismissDoesNotCancelTheNotification() async {
        notifications.permission = .authorized
        controller.now = { self.trialEnd.addingTimeInterval(-24 * 60 * 60) }
        await controller.apply(
            entitlement: trialEntitlement(),
            catalog: PremiumCatalog(displayPrice: "$2.99", includesFreeMonth: true),
            now: controller.now()
        )
        XCTAssertTrue(controller.shouldShowBanner)
        let removedBefore = notifications.removed.count
        controller.dismissBanner()
        XCTAssertFalse(controller.shouldShowBanner)
        XCTAssertEqual(notifications.removed.count, removedBefore)
        XCTAssertEqual(notifications.added.count, 1)
    }

    func testFreshInstallWithNoSubscriptionIsNotPremium() async {
        let key = "truckorig.premium.firstLaunchAt"
        let prior = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key)
        defer {
            if let prior {
                UserDefaults.standard.set(prior, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        let fresh = PremiumController(
            gateway: FakePremiumGateway(),
            notifications: FakeTrialNotifications(),
            store: PremiumLocalStore(defaults: defaults)
        )
        fresh.prepareForLaunch()
        XCTAssertFalse(fresh.subscriptionActive)
        XCTAssertFalse(fresh.isActive)
        await fresh.apply(
            entitlement: nil,
            catalog: PremiumCatalog(displayPrice: nil, includesFreeMonth: true),
            now: Date()
        )
        XCTAssertFalse(fresh.isActive)
        XCTAssertFalse(fresh.subscriptionActive)
    }

    func testFirstRunIsShownOnce() async {
        await controller.apply(
            entitlement: nil,
            catalog: PremiumCatalog(displayPrice: nil, includesFreeMonth: true),
            now: Date()
        )
        XCTAssertTrue(controller.shouldShowFirstRun)
        controller.declineFirstRun()
        XCTAssertFalse(controller.shouldShowFirstRun)
    }

    func testCalendarTriggerDoesNotRepeat() {
        var components = DateComponents()
        components.year = 2026
        components.month = 2
        components.day = 25
        components.hour = 0
        components.minute = 0
        let trigger = TrialNotificationTrigger.calendar(matching: components)
        XCTAssertFalse(trigger.repeats)
        XCTAssertEqual(trigger.dateComponents.day, 25)
        XCTAssertEqual(trigger.dateComponents.month, 2)
    }

    private func trialEntitlement() -> PremiumEntitlement {
        PremiumEntitlement(
            isActive: true,
            purchaseID: "1001",
            facts: SubscriptionPeriodFacts(
                isEntitled: true,
                introductoryFreeTrial: true,
                transactionExpiration: trialEnd,
                renewalDate: trialEnd
            ),
            displayPrice: "$2.99"
        )
    }

    func testSecondPurchaseWhileTheFirstIsOpenIsIgnored() async {
        let gateway = HoldingPremiumGateway()
        let local = PremiumController(
            gateway: gateway,
            notifications: notifications,
            store: PremiumLocalStore(defaults: defaults)
        )
        let first = Task { await local.purchase() }
        for _ in 0..<50 where gateway.purchases == 0 {
            await Task.yield()
        }
        await local.purchase()
        XCTAssertEqual(gateway.purchases, 1)
        XCTAssertTrue(local.isPurchasing)
        gateway.release()
        await first.value
        XCTAssertFalse(local.isPurchasing)
    }
}

/// Purchase stays suspended until `release()`, so a second tap can be observed.
@MainActor
final class HoldingPremiumGateway: PremiumGateway {
    private var resume: (() -> Void)?
    private(set) var purchases = 0

    func loadCatalog() async throws -> PremiumCatalog {
        PremiumCatalog(displayPrice: nil, includesFreeMonth: false)
    }

    func currentEntitlement() async throws -> PremiumEntitlement? { nil }

    func purchase() async throws -> PremiumPurchaseOutcome {
        try await purchase(plan: .monthly)
    }

    func purchase(plan: PremiumPlan) async throws -> PremiumPurchaseOutcome {
        purchases += 1
        await withCheckedContinuation { continuation in
            resume = { continuation.resume() }
        }
        return .cancelled
    }

    func release() {
        resume?()
        resume = nil
    }

    func restore() async throws {}

    func showManageSubscriptions() async {}

    func updates() -> AsyncStream<Void> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }
}

/// Records whether `updates()` is iterated before `loadCatalog()` returns.
final class OrderProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var catalogDidReturn = false
    private var listenerBeforeReturn = false

    var catalogReturned: Bool {
        lock.lock()
        defer { lock.unlock() }
        return catalogDidReturn
    }

    var updatesStartedBeforeCatalogReturned: Bool {
        lock.lock()
        defer { lock.unlock() }
        return listenerBeforeReturn
    }

    func markCatalogReturned() {
        lock.lock()
        catalogDidReturn = true
        lock.unlock()
    }

    func markListenerIfCatalogPending() {
        lock.lock()
        if !catalogDidReturn { listenerBeforeReturn = true }
        lock.unlock()
    }
}

@MainActor
final class OrderingPremiumGateway: PremiumGateway {
    let probe = OrderProbe()

    var catalogReturned: Bool { probe.catalogReturned }
    var updatesStartedBeforeCatalogReturned: Bool { probe.updatesStartedBeforeCatalogReturned }

    func loadCatalog() async throws -> PremiumCatalog {
        try await Task.sleep(nanoseconds: 80_000_000)
        probe.markCatalogReturned()
        return PremiumCatalog(displayPrice: nil, includesFreeMonth: false)
    }

    func currentEntitlement() async throws -> PremiumEntitlement? { nil }

    func purchase() async throws -> PremiumPurchaseOutcome { .cancelled }

    func restore() async throws {}

    func showManageSubscriptions() async {}

    func updates() -> AsyncStream<Void> {
        let probe = probe
        return AsyncStream<Void> { continuation in
            probe.markListenerIfCatalogPending()
            continuation.finish()
        }
    }
}

@MainActor
final class FakeTrialNotifications: TrialNotificationCenter {
    var permission: TrialNotificationPermission = .notDetermined
    var grant = true
    var authorizationRequests = 0
    var added: [(id: String, body: String, components: DateComponents, repeats: Bool)] = []
    var removed: [String] = []

    func authorization() async -> TrialNotificationPermission { permission }

    func requestAuthorization() async -> Bool {
        authorizationRequests += 1
        permission = grant ? .authorized : .denied
        return grant
    }

    func add(
        id: String,
        title: String,
        body: String,
        actionTitle: String,
        components: DateComponents
    ) async throws {
        let trigger = TrialNotificationTrigger.calendar(matching: components)
        added.append((id, body, components, trigger.repeats))
    }

    func remove(identifiers: [String]) {
        removed.append(contentsOf: identifiers)
    }
}

@MainActor
final class FakePremiumGateway: PremiumGateway {
    var purchaseOutcome: PremiumPurchaseOutcome = .cancelled

    func loadCatalog() async throws -> PremiumCatalog {
        PremiumCatalog(displayPrice: "$2.99", includesFreeMonth: true)
    }

    func currentEntitlement() async throws -> PremiumEntitlement? { nil }

    func purchase() async throws -> PremiumPurchaseOutcome { purchaseOutcome }

    func restore() async throws {}

    func showManageSubscriptions() async {}

    func updates() -> AsyncStream<Void> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }
}
