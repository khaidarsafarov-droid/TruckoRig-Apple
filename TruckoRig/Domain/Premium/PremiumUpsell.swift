import Foundation

/// Where the driver opened the paywall. The matching benefit moves to the top and the headline
/// speaks to that tool. Same entry points as Android `PaywallEntry`.
public enum PaywallEntry: String, CaseIterable, Equatable, Identifiable, Sendable {
    public var id: String { rawValue }

    case general
    case telegram
    case map
    case analytics
    case tax
    case scanner
    case camera
    case export
    case goal
    /// The one paywall when the first-week open period ends.
    case openWeekEnd
}

/// Soft sales moments. Each one is shown at most once per its period, and never two within
/// `UpsellPolicy.minimumGap`, so the journal does not turn into an ad board.
public enum UpsellMoment: String, CaseIterable, Equatable, Sendable {
    /// First-launch offer, moved to after the first saved load.
    case firstLoad
    /// Last day of the trucking week: week totals and a soft link to analytics.
    case weekClose
    /// Third diesel receipt: the tax estimate can already use the fuel.
    case dieselReceipts
    /// Day 25 of the free month: what the month already did for the driver.
    case trialValue
}

public struct UpsellRecord: Equatable, Sendable {
    public var lastShownAt: Date?
    /// `moment:period` keys already shown or dismissed.
    public var handled: Set<String>

    public init(lastShownAt: Date? = nil, handled: Set<String> = []) {
        self.lastShownAt = lastShownAt
        self.handled = handled
    }
}

public enum UpsellPolicy {
    /// Two soft prompts are at least this far apart.
    public static let minimumGap: TimeInterval = 3 * 24 * 60 * 60

    /// Diesel receipts needed before the tax hint.
    public static let dieselReceiptThreshold = 3

    /// The week-close card shows from this hour on the last day of the trucking week.
    public static let weekCloseHour = 15

    public static func key(_ moment: UpsellMoment, period: String = "once") -> String {
        "\(moment.rawValue):\(period)"
    }

    /// Rate limit shared by every moment. A clock set back never blocks forever.
    public static func gapAllows(_ record: UpsellRecord, now: Date) -> Bool {
        guard let last = record.lastShownAt, last <= now else { return true }
        return now.timeIntervalSince(last) >= minimumGap
    }

    /// Saved loads before the first Premium offer. One constant for every first-upsell check.
    public static let firstOfferLoadCount = 3

    /// When true, every Premium feature is open until the driver saves `firstOfferLoadCount` loads.
    /// Off for now (K S, 29 Nov 2026); flip to `true` to turn it on.
    public static let unlockPremiumUntilFirstOffer = false

    public static func premiumUnlockedByLoads(loadCount: Int, enabled: Bool = unlockPremiumUntilFirstOffer) -> Bool {
        enabled && loadCount < firstOfferLoadCount
    }

    /// The first-run offer waits for the 3rd saved load: an almost empty journal gets no sales pitch.
    public static func firstLoadOfferDue(loadCount: Int, subscribed: Bool, offerAlreadyHandled: Bool) -> Bool {
        loadCount >= firstOfferLoadCount && PremiumPolicy.shouldPromptForSubscription(
            subscribed: subscribed,
            offerAlreadyHandled: offerAlreadyHandled
        )
    }

    /// Last day of the week (Saturday for a Sunday week), afternoon or later, with gross on the board.
    public static func weekCloseDue(
        now: Date,
        weekEnd: Date,
        calendar: Calendar,
        weekGross: Double,
        weekKey: String,
        premiumActive: Bool,
        record: UpsellRecord
    ) -> Bool {
        guard !premiumActive, weekGross > 0 else { return false }
        guard calendar.isDate(now, inSameDayAs: weekEnd) else { return false }
        guard calendar.component(.hour, from: now) >= weekCloseHour else { return false }
        guard !record.handled.contains(key(.weekClose, period: weekKey)) else { return false }
        return gapAllows(record, now: now)
    }

    /// Once, after the third diesel receipt.
    public static func dieselHintDue(
        dieselCount: Int,
        premiumActive: Bool,
        record: UpsellRecord,
        now: Date
    ) -> Bool {
        guard !premiumActive, dieselCount >= dieselReceiptThreshold else { return false }
        guard !record.handled.contains(key(.dieselReceipts)) else { return false }
        return gapAllows(record, now: now)
    }

    /// Marks a moment handled (shown, tapped or closed) and restarts the gap.
    public static func recordShown(_ record: UpsellRecord, key: String, now: Date) -> UpsellRecord {
        var next = record
        next.handled.insert(key)
        next.lastShownAt = now
        return next
    }
}

/// Day 25 of a 30-day free month: five days before StoreKit's trial end, until the
/// three-day reminder takes over. Uses only the end date StoreKit reported.
public enum TrialValuePolicy {
    public static let lead: TimeInterval = 5 * 24 * 60 * 60

    public static func due(
        premiumActive: Bool,
        trialEnd: Date?,
        now: Date,
        dismissed: Bool
    ) -> Bool {
        guard premiumActive, !dismissed, let trialEnd else { return false }
        let opens = trialEnd.addingTimeInterval(-lead)
        let reminder = TrialReminderPolicy.triggerDate(trialEnd: trialEnd)
        return now >= opens && now < reminder
    }
}

/// What the free month already did, from the journal. Shown on the day-25 card.
public struct TrialValueSummary: Equatable, Sendable {
    public var loads: Int
    public var gross: Double
    public var dieselReceipts: Int

    public init(loads: Int, gross: Double, dieselReceipts: Int) {
        self.loads = loads
        self.gross = gross
        self.dieselReceipts = dieselReceipts
    }

    public var isEmpty: Bool { loads == 0 && dieselReceipts == 0 }
}

/// Every Premium feature is open for the first days after the first install, then Premium is
/// gated with soft teasers. The start date survives a reinstall (Keychain on iOS).
public enum OpenWeekPolicy {
    /// Length of the open period after the first launch.
    public static let days = 7

    public static func end(start: Date) -> Date {
        start.addingTimeInterval(TimeInterval(days) * 24 * 60 * 60)
    }

    /// A clock set before the recorded start does not reopen the week.
    public static func isOpen(start: Date?, now: Date) -> Bool {
        guard let start else { return false }
        return now >= start && now < end(start: start)
    }

    /// Whole days left, rounded up: 7 on the first day, 1 on the last.
    public static func daysLeft(start: Date?, now: Date) -> Int {
        guard let start, isOpen(start: start, now: now) else { return 0 }
        let remaining = end(start: start).timeIntervalSince(now)
        return min(days, max(1, Int((remaining / (24 * 60 * 60)).rounded(.up))))
    }

    /// One paywall when the open week is over, for drivers who did not subscribe.
    public static func endOfferDue(start: Date?, now: Date, subscribed: Bool, alreadyShown: Bool) -> Bool {
        guard let start, !subscribed, !alreadyShown else { return false }
        return now >= end(start: start)
    }
}
