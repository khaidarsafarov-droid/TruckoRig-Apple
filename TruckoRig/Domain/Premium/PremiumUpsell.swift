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
    /// Opened from the end-of-trial message.
    case trialEnded
}

/// Which prompts were already shown, per journal.
public struct UpsellRecord: Equatable, Sendable {
    public var lastShownAt: Date?
    /// Keys already shown or dismissed.
    public var handled: Set<String>

    public init(lastShownAt: Date? = nil, handled: Set<String> = []) {
        self.lastShownAt = lastShownAt
        self.handled = handled
    }
}

/// The three in-app touches of the 14-day trial (K S, 29 Nov 2026). Each shows once, inside the
/// app, at the end of an action. No sales push notifications.
public enum TrialTouch: String, CaseIterable, Identifiable, Sendable {
    public var id: String { rawValue }

    /// Day 7, after a load save: first-week recap, «Понятно, работаем дальше».
    case weekRecap
    /// Day 12, on analytics open or a load save: value report, warning and the plan choice.
    case valueReport
    /// First open after day 14: «Бесплатный тест завершён — ваши данные на месте».
    case ended

    public var key: String { "trial.\(rawValue)" }
}

/// What the driver just did; touches only appear after one of these.
public enum TrialTrigger: Sendable {
    case loadSaved
    case analyticsOpened
    case appOpened
}

/// In-app reverse trial: every feature, Premium included, is open for `days` from the first
/// launch. Then the Premium sections turn into blurred teasers; the journal, diesel, pay, backup
/// and the basic goal stay free forever, and entered data is always viewable.
public enum ReverseTrialPolicy {
    /// Length of the in-app trial.
    public static let days = 14
    /// Trial day (1-based) of touch 1 and touch 2.
    public static let weekRecapDay = 7
    public static let valueReportDay = 12

    private static let day: TimeInterval = 24 * 60 * 60

    public static func end(start: Date) -> Date {
        start.addingTimeInterval(TimeInterval(days) * day)
    }

    /// A clock set before the recorded start does not reopen the trial.
    public static func isOpen(start: Date?, now: Date) -> Bool {
        guard let start else { return false }
        return now >= start && now < end(start: start)
    }

    /// 1 on the first day, 14 on the last.
    public static func dayNumber(start: Date, now: Date) -> Int {
        Int((now.timeIntervalSince(start) / day).rounded(.down)) + 1
    }

    /// Whole days left, rounded up: 14 on the first day, 1 on the last, 0 when over.
    public static func daysLeft(start: Date?, now: Date) -> Int {
        guard let start, isOpen(start: start, now: now) else { return 0 }
        let remaining = end(start: start).timeIntervalSince(now)
        return min(days, max(1, Int((remaining / day).rounded(.up))))
    }

    /// The touch to show now, if any. One at a time, each once; a subscriber sees none.
    public static func dueTouch(
        start: Date?,
        now: Date,
        subscribed: Bool,
        shown: Set<TrialTouch>,
        trigger: TrialTrigger
    ) -> TrialTouch? {
        guard let start, !subscribed, now >= start else { return nil }
        if now >= end(start: start) {
            return shown.contains(.ended) ? nil : .ended
        }
        let today = dayNumber(start: start, now: now)
        if today >= valueReportDay, !shown.contains(.valueReport),
           trigger == .loadSaved || trigger == .analyticsOpened {
            return .valueReport
        }
        // A recap that only comes due after day 12 is skipped: the value report covers it.
        if today >= weekRecapDay, today < valueReportDay, !shown.contains(.weekRecap), trigger == .loadSaved {
            return .weekRecap
        }
        return nil
    }

    /// Restoring a backup never moves the trial start later (anti-reset).
    public static func earliest(_ first: Date?, _ second: Date?) -> Date? {
        switch (first, second) {
        case let (lhs?, rhs?): return min(lhs, rhs)
        case let (lhs?, nil): return lhs
        case let (nil, rhs?): return rhs
        case (nil, nil): return nil
        }
    }
}

/// Numbers for the touch texts, from the driver's own journal since the trial started.
public struct TrialValueReport: Equatable, Sendable {
    public var loads: Int
    public var gross: Double
    public var diesel: Double
    public var miles: Double

    public init(loads: Int, gross: Double, diesel: Double, miles: Double) {
        self.loads = loads
        self.gross = gross
        self.diesel = diesel
        self.miles = miles
    }

    public var netAfterDiesel: Double { gross - diesel }

    /// Gross per mile; nil when no miles are on file.
    public var rpm: Double? { miles > 0 ? gross / miles : nil }
}
