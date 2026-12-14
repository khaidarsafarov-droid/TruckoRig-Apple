import SwiftUI
import UIKit
import XCTest
@testable import TruckoRig

/// Scratch: renders the production phone shell (three tabs, Journal selected) with seeded loads.
/// Writes PNGs to Documents/home-review-shots; the scratch workflow uploads them.
@MainActor
final class HomeReviewScreenshotTests: XCTestCase {

    private let shotDirectoryName = "home-review-shots"

    override func tearDown() {
        AppLocale.apply(.system)
        super.tearDown()
    }

    func testCaptureHomeScreens() async throws {
        for dark in [false, true] {
            let tag = dark ? "dark" : "light"
            let populated = try await makeAppState(seeded: true)
            try await capture(shell(populated), size: CGSize(width: 393, height: 852), dark: dark, name: "ios-home-populated-\(tag)")
            if dark {
                let tall = try await makeAppState(seeded: true)
                try await capture(shell(tall), size: CGSize(width: 393, height: 1500), dark: true, name: "ios-home-populated-tall-dark")
            }
            let empty = try await makeAppState(seeded: false)
            try await capture(shell(empty), size: CGSize(width: 393, height: 852), dark: dark, name: "ios-home-empty-\(tag)")
        }
    }

    private func shell(_ state: AppState) -> some View {
        MainTabView(profilePath: .constant([]))
            .environment(state)
            .environment(\.cabinReduceMotion, true)
            .environment(\.locale, Locale(identifier: "en"))
    }

    private func makeAppState(seeded: Bool) async throws -> AppState {
        let database = try AppDatabase.ephemeral()
        let scope = AccountScope.user("homeshots\(seeded ? "a" : "b")")
        let defaults = try isolatedDefaults("com.truckorig.homeshots.\(seeded ? "a" : "b")")
        let settings = AppSettings(scope: scope, defaults: defaults, widgetDefaults: defaults)
        settings.language = .english
        if seeded {
            settings.weeklyGoal = 8_000
            // Make today the fourth day of the trucking week so the hero shows a believable week.
            let cal = Calendar.current
            let today = Date()
            let fourthBack = cal.date(byAdding: .day, value: -3, to: today)!
            let weekday = cal.component(.weekday, from: fourthBack)
            settings.weekStart = WeekStartDay.allCases[weekday - 1]
            let repository = LoadRepository(database: database, week: settings.truckingWeek)
            func day(_ back: Int) -> Date {
                let d = cal.date(byAdding: .day, value: -back, to: today)!
                return cal.date(bySettingHour: 12, minute: 0, second: 0, of: d)!
            }
            func stops(_ a: (String, String, String, String), _ b: (String, String, String, String)) -> [StopDraft] {
                [
                    StopDraft(type: .pickup, stopNumber: 1, fullAddress: "\(a.0), \(a.1), \(a.2) \(a.3)", city: a.1, state: a.2, zip: a.3),
                    StopDraft(type: .delivery, stopNumber: 2, fullAddress: "\(b.0), \(b.1), \(b.2) \(b.3)", city: b.1, state: b.2, zip: b.3),
                ]
            }
            _ = try repository.create(LoadDraft(tripId: "T-114820", date: day(0), totalRate: 1_850, totalMiles: 560,
                stops: stops(("4200 Alum Creek Dr", "Columbus", "OH", "43207"), ("1500 Fulton Industrial Blvd", "Atlanta", "GA", "30336")),
                deadheadMiles: 40, rawMessage: "Trip ID: T-114820 Total Rate: 1850 Pu-address Del-address"))
            _ = try repository.create(LoadDraft(tripId: "T-114655", date: day(1), totalRate: 1_420, totalMiles: 430,
                stops: stops(("100 Rutherford Rd", "Harrisburg", "PA", "17111"), ("3880 Groveport Rd", "Columbus", "OH", "43207")),
                rawMessage: "Trip ID: T-114655 Total Rate: 1420 Pu-address Del-address"))
            _ = try repository.create(LoadDraft(tripId: "T-114301", date: day(2), totalRate: 780, totalMiles: 190,
                stops: stops(("300 Doremus Ave", "Newark", "NJ", "07105"), ("7000 Paxton St", "Harrisburg", "PA", "17111")),
                isDispute: true, deadheadMiles: 25, rawMessage: "Trip ID: T-114301 Total Rate: 780 Pu-address Del-address"))
            _ = try repository.create(LoadDraft(tripId: "T-113977", date: day(3), totalRate: 2_300, totalMiles: 790,
                stops: stops(("2501 W 35th St", "Chicago", "IL", "60632"), ("1 Port Newark Blvd", "Newark", "NJ", "07114")),
                isDispute: true, disputeCompleted: true, rawMessage: "Trip ID: T-113977 Total Rate: 2300 Pu-address Del-address"))
            let cancelled = try repository.create(LoadDraft(tripId: "T-113870", date: day(3), totalRate: 600, totalMiles: 300,
                stops: stops(("1500 Mack Blvd", "Allentown", "PA", "18109"), ("1500 Mack Blvd", "Allentown", "PA", "18109")),
                rawMessage: "Trip ID: T-113870 Total Rate: 600 Pu-address Del-address"))
            try repository.cancel(cancelled, tonu: 175)
            _ = try repository.create(LoadDraft(tripId: "T-112940", date: day(9), totalRate: 1_980, totalMiles: 610,
                stops: stops(("900 Hwy 80 E", "Dallas", "TX", "75201"), ("2100 Airways Blvd", "Memphis", "TN", "38114")),
                rawMessage: "Trip ID: T-112940 Total Rate: 1980 Pu-address Del-address"))
            try database.save(DriverProfile(name: "Mike Dawson", weeklyGoal: 8_000))
        }
        let persistence = PersistenceController(database: database, scope: scope)
        let premiumDefaults = try isolatedDefaults("com.truckorig.homeshots.premium")
        let premium = PremiumController(inactiveStore: PremiumLocalStore(defaults: premiumDefaults))
        return AppState(persistence: persistence, settings: settings, premium: premium, loadsCatalog: true)
    }

    private func capture<V: View>(_ view: V, size: CGSize, dark: Bool, name: String) async throws {
        let style: UIUserInterfaceStyle = dark ? .dark : .light
        let host = UIHostingController(rootView: view.frame(width: size.width, height: size.height))
        host.overrideUserInterfaceStyle = style
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: .zero)
        window.overrideUserInterfaceStyle = style
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        UIView.setAnimationsEnabled(false)
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        try await Task.sleep(nanoseconds: 1_500_000_000)
        window.makeKeyAndVisible()
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        let data = try XCTUnwrap(image.pngData())
        XCTAssertGreaterThan(data.count, 1_000, "\(name) rendered an empty image")
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(shotDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent("\(name).png"), options: .atomic)
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func isolatedDefaults(_ name: String) throws -> UserDefaults {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }
}
