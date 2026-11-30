import XCTest
@testable import TruckoRigDomain

final class StoreListingsTests: XCTestCase {

    func testPlayStoreURLUsesPackageName() {
        XCTAssertEqual(
            StoreListings.playStoreHTTPSURL(),
            "https://play.google.com/store/apps/details?id=com.truckorig"
        )
    }

    func testAppStoreURL() {
        XCTAssertNil(StoreListings.appStoreHTTPSURL(appleID: ""))
        XCTAssertNil(StoreListings.appStoreHTTPSURL(appleID: "   "))
        XCTAssertEqual(StoreListings.appStoreHTTPSURL(appleID: "id1234567890"), "https://apps.apple.com/app/id1234567890")
        XCTAssertEqual(StoreListings.appStoreHTTPSURL(), "https://apps.apple.com/app/id6839527734")
    }

    func testShareTextHasBothStoresWhenListed() {
        let both = StoreListings.shareText(
            intro: "TruckoRig",
            androidLabel: "Android:",
            iosLabel: "iPhone:",
            playURL: StoreListings.playStoreHTTPSURL(),
            appStoreURL: StoreListings.appStoreHTTPSURL()
        )
        XCTAssertEqual(
            both,
            "TruckoRig\nAndroid: https://play.google.com/store/apps/details?id=com.truckorig\n"
                + "iPhone: https://apps.apple.com/app/id6839527734"
        )
        XCTAssertTrue(both.contains("iPhone: https://apps.apple.com/app/id6839527734"))
        XCTAssertTrue(both.contains("Android: https://play.google.com/store/apps/details?id=com.truckorig"))

        let playOnly = StoreListings.shareText(
            intro: " ",
            androidLabel: "Android:",
            iosLabel: "iPhone:",
            playURL: "https://play.google.com/store/apps/details?id=com.truckorig",
            appStoreURL: nil
        )
        XCTAssertFalse(playOnly.contains("iPhone:"))
        XCTAssertEqual(playOnly, "Android: https://play.google.com/store/apps/details?id=com.truckorig")
    }
}
