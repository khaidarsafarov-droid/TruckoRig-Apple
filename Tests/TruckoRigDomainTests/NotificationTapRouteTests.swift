import XCTest
@testable import TruckoRigDomain

final class NotificationTapRouteTests: XCTestCase {
    func testKnownIdentifiersRoute() {
        let id = UUID()
        XCTAssertEqual(NotificationTapRoute.route(for: "truckorig.trial.reminder"), .trial)
        XCTAssertEqual(NotificationTapRoute.route(for: "maint.oil"), .maintenance(taskID: "oil"))
        XCTAssertEqual(NotificationTapRoute.route(for: SmartNotificationCopy.paycheckIdentifier), .addPaycheck)
        XCTAssertEqual(NotificationTapRoute.route(for: SmartNotificationCopy.dieselIdentifier), .addDiesel)
        XCTAssertEqual(NotificationTapRoute.route(for: "pickup-\(id.uuidString)"), .load(id))
    }

    func testUnknownOrBrokenIdentifiersDoNothing() {
        XCTAssertNil(NotificationTapRoute.route(for: "maint."))
        XCTAssertNil(NotificationTapRoute.route(for: "pickup-not-a-uuid"))
        XCTAssertNil(NotificationTapRoute.route(for: SmartNotificationCopy.maintenanceIdentifier))
        XCTAssertNil(NotificationTapRoute.route(for: ""))
    }
}
