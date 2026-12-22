import SwiftUI

/// Compact fixed home top bar (about 56 pt): tools menu, brand and the on-device lock on the left,
/// search on the right. Replaces the three-line scrolling header so load cards start higher.
struct JournalHomeHeader: View {
    var showsTools = false
    var onSearch: () -> Void
    var onShare: () -> Void = {}
    var onTool: (JournalTool) -> Void = { _ in }
    var onSettings: () -> Void = {}
    var onPrivacy: () -> Void = {}

    var body: some View {
        HStack(spacing: 6) {
            if showsTools {
                JournalToolsMenu(onTool: onTool, onSettings: onSettings)
            }
            Text("home.brand")
                .font(.appTitle)
                .foregroundStyle(Color.forestText)
                .lineLimit(1)
                .allowsHitTesting(false)
            Button(action: onPrivacy) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.brandGoldInk)
                    .frame(width: 30, height: 30)
                    .background(Color.forestSurfaceMuted, in: Circle())
                    .minimumHitTarget()
            }
            .accessibilityLabel("home.privacy")
            .buttonStyle(.borderless)
            .accessibilityHint("screen.privacy")
            .accessibilityIdentifier("qa.journal.privacy")
            Spacer(minLength: 8)
            Button(action: onSearch) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.forestText)
                    .minimumHitTarget()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("home.cd.search")
            .accessibilityIdentifier("qa.journal.search")
            Button(action: onShare) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.forestText)
                    .minimumHitTarget()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("journal.share")
            .accessibilityIdentifier("journal.share")
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

/// Gold "Add load" button floating at the bottom right, in the thumb zone (Android FAB parity).
/// Keeps the journal.addLoad identifier the UI tests use.
struct JournalAddLoadButton: View {
    var action: () -> Void
    /// Collapsed to a 56x56 "+" circle once the list is scrolled down (Android FAB parity).
    var collapsed = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: collapsed ? 22 : 17, weight: .semibold))
                if !collapsed {
                    Text("journal.addLoad")
                        .font(.appBodyMedium)
                        .lineLimit(1)
                        .transition(.opacity)
                }
            }
            .foregroundStyle(Color.forestOnPrimary)
            .padding(.horizontal, collapsed ? 0 : 20)
            .frame(minWidth: 56, minHeight: 56)
                .background(Color.forestPrimary, in: Capsule())
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        }
        .buttonStyle(.cabinPress)
        .accessibilityIdentifier("journal.addLoad")
        .accessibilityLabel("journal.addLoad")
        .animation(.easeInOut(duration: 0.2), value: collapsed)
    }
}

/// Scroll offset of the journal list, used to collapse the add button.
struct JournalScrollOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

/// Current-week card: gross, goal ring, weekday dots, RPM / miles / loads.
struct HomeWeekHeroCard: View {
    let weekNumber: Int
    let rangeCaption: String
    let gross: Double
    let goal: Double
    let percent: Double
    let rpmText: String
    let milesText: String
    var measurementSystem: MeasurementSystem = .miles
    let loadCount: Int
    /// Caption for a period other than the current week ("Last week", "All loads"); nil shows the week chip.
    var periodTitle: String?
    /// Shows the gold "Set goal" capsule when the current week has no goal yet.
    var onSetGoal: (() -> Void)?
    /// Week Est. Operating Net; nil hides the line (no cost records this week).
    var estNet: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: periodTitle ?? String(localized: "home.week.chip \(weekNumber) \(rangeCaption)"))
                .font(.appCallout)
                .foregroundStyle(Color.heroTextMuted)

            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(USMoneyFormat.currency(gross))
                        .font(.appNumberLarge)
                        .foregroundStyle(Color.heroText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if goal <= 0, let onSetGoal {
                        Button(action: onSetGoal) {
                            Label("home.goal.set", systemImage: "target")
                                .font(.appCaptionMedium)
                                .foregroundStyle(Color.goldOnGold)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.brandGold, in: Capsule())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("qa.hero.setGoal")
                    }
                    if goal > 0 {
                        Text(String(localized: "home.week.ofGoal \(USMoneyFormat.currency(goal))"))
                            .font(.appCallout)
                            .foregroundStyle(Color.heroTextMuted)
                    }
                    if let estNet {
                        Text(String(localized: "home.week.estNet \(USMoneyFormat.currency(estNet))"))
                            .font(.appCallout)
                            .foregroundStyle(Color.heroTextMuted)
                            .accessibilityIdentifier("hero.estNet")
                    }
                }
                Spacer(minLength: 8)
                if goal > 0 {
                    goalRing
                        .accessibilityLabel(
                            String(localized: "home.goal.percent \(GoalPercentLabel.display(rawPercent: percent))")
                        )
                }
            }
            .padding(.top, 8)

            HStack(alignment: .top) {
                heroStat(UnitCopy.homeRate(measurementSystem), rpmText)
                Spacer()
                heroStat(UnitCopy.homeDistance(measurementSystem), milesText)
                Spacer()
                heroStat("home.stat.loads", "\(loadCount)")
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HeroGradient())
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        // VoiceOver reads the week, earned, goal and percent as one card (Android C11).
        .accessibilityElement(children: .combine)
    }

    private var goalRing: some View {
        ZStack {
            Circle()
                .stroke(Color.heroText.opacity(0.28), lineWidth: 8)
            Circle()
                .trim(from: 0, to: min(1, max(0, percent) / 100))
                .stroke(Color.heroText, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(percentText)
                    .font(widgetNumber)
                    .foregroundStyle(Color.heroText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: 64)
            }
        }
        .frame(width: 76, height: 76)
    }

    /// Locale percent (French «0 %»). 99.6% stays 99% until the goal is reached; 130% still shows.
    private var percentText: String {
        let label = GoalPercentLabel.display(rawPercent: percent)
        let fraction = Double(label) / 100
        return fraction.formatted(.percent.precision(.fractionLength(0)).locale(AppLocale.locale))
    }

    private var widgetNumber: Font { Font(AppFont.uiFont(.bold, size: 16)) }

    private func heroStat(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.appCaption)
                .foregroundStyle(Color.heroTextMuted)
            Text(value)
                .font(.appBodyMedium)
                .foregroundStyle(Color.heroText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

/// Journal row from Android `LoadCardOptionC`: dark date band, amount, route, facts.
struct JournalLoadCard: View {
    let load: Load
    var thresholds: RPMThresholds = .default
    var onCamera: () -> Void
    var onScan: () -> Void
    /// Two-line card for long journals: header band and one line with amount, route and chevron.
    var compact = false

    @Environment(AppState.self) private var appState
    @Environment(\.locale) private var locale

    private var system: MeasurementSystem { appState.settings.measurementSystem }

    /// Android `rpmTier`: under the red line is Low, under the green line is OK, otherwise Good.
    private var rpmLevel: RPMBand {
        guard !load.isCancelled, load.drivenMiles > 0 else { return .unknown }
        let rpm = load.totalRate / load.drivenMiles
        if rpm < thresholds.minProfit { return .low }
        if rpm < thresholds.targetProfit { return .acceptable }
        return .good
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if compact {
                compactBody
            } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    Text(USMoneyFormat.currency(load.totalRate))
                        .font(.appNumberLarge)
                        .foregroundStyle(Color.forestText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Spacer(minLength: 8)
                    HStack(spacing: 4) {
                        iconButton(
                            "camera",
                            label: "load.card.camera",
                            identifier: "qa.load.camera",
                            action: onCamera
                        )
                        iconButton(
                            "doc.viewfinder",
                            label: "load.card.scanner",
                            identifier: "qa.load.scanner",
                            action: onScan
                        )
                    }
                }
                if appState.highlightedLoadIDs.contains(load.id) {
                    Text("share.badge.new")
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.goldOnGold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.brandGold, in: Capsule())
                }
                route
                facts
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color.forestCard)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            if appState.highlightedLoadIDs.contains(load.id) {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.brandGoldInk, lineWidth: 2)
            }
        }
        .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
        // Red bar on the left edge marks an active dispute.
        .overlay(alignment: .leading) {
            if load.isCancelled {
                Rectangle()
                    .fill(Color.forestWarning)
                    .frame(width: 3)
            } else if load.isActiveDispute {
                Rectangle()
                    .fill(Color.forestError)
                    .frame(width: 3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        // VoiceOver: one summary for the card; camera and scanner stay separate actions.
        .accessibilityElement(children: .contain)
    }

    private var compactBody: some View {
        HStack(spacing: 10) {
            Text(USMoneyFormat.currency(load.totalRate))
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
                .lineLimit(1)
            Text(verbatim: "\(load.pointA?.nonEmpty ?? "—") → \(load.pointB?.nonEmpty ?? "—")")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.forestTextSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.forestCard)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(headerText)
                .font(.appCaptionMedium)
                .foregroundStyle(Color.heroText)
                .lineLimit(1)
            Spacer(minLength: 4)
            statusChip
            if rpmLevel != .unknown {
                Text(rpmBadge)
                    .font(.appCaptionMedium)
                    .foregroundStyle(rpmForeground)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(rpmBackground, in: Capsule())
                    .accessibilityLabel(Text(rpmLevelName) + Text(verbatim: ", ") + Text(rpmBadge))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HeroGradient())
    }

    /// Status chip in the header band: amber "Cancelled · TONU", red "In dispute", slate "Dispute resolved".
    @ViewBuilder
    private var statusChip: some View {
        if load.isCancelled {
            LoadCancelledBadge(tonu: load.totalRate)
        } else if load.isActiveDispute {
            Label("load.dispute", systemImage: "exclamationmark.triangle.fill")
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestError)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.dangerContainer, in: Capsule())
                .accessibilityIdentifier("qa.load.dispute.active")
        } else if load.isDispute && load.disputeCompleted {
            Label("load.dispute.completed", systemImage: "checkmark")
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestTextSecondary)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.forestSurfaceMuted, in: Capsule())
                .accessibilityIdentifier("qa.load.dispute.resolved")
        }
    }

    private var headerText: String {
        let date = journalDate(load.date, locale: locale)
        let trip = load.tripId.hasPrefix("#") ? load.tripId : "#\(load.tripId)"
        return "\(date) · \(trip)"
    }

    private var distanceFact: String {
        let shown = USMoneyFormat.number(MeasurementUnits.displayDistance(load.totalMiles, system: system))
        if system == .kilometers {
            return String(localized: "load.card.kilometers \(shown)")
        }
        return String(localized: "load.card.miles \(shown)")
    }

    private var rpmForeground: Color {
        switch rpmLevel {
        case .good: return .forestSuccess
        case .acceptable: return .forestWarning
        case .low, .unknown: return .forestError
        }
    }

    private var rpmBackground: Color {
        switch rpmLevel {
        case .good: return .successContainer
        case .acceptable: return .warningContainer
        case .low, .unknown: return .dangerContainer
        }
    }

    private var rpmLevelName: LocalizedStringKey {
        switch rpmLevel {
        case .good: return "rpm.level.good"
        case .acceptable: return "rpm.level.ok"
        case .low, .unknown: return "rpm.level.low"
        }
    }

    private var rpmBadge: String {
        let shown = MeasurementUnits.displayPerDistance(load.ratePerMile, system: system)
        let amount = String(format: "%.2f", locale: Locale(identifier: "en_US"), shown)
        if system == .kilometers {
            return String(localized: "load.card.perKilometer \(amount)")
        }
        return String(localized: "load.card.rpm \(amount)")
    }

    private var route: some View {
        let origin = load.pointA?.nonEmpty ?? "—"
        let destination = load.pointB?.nonEmpty ?? "—"
        return HStack(alignment: .center, spacing: 10) {
            VStack(spacing: 2) {
                Circle()
                    .stroke(Color.forestPrimary, lineWidth: 2)
                    .frame(width: 10, height: 10)
                Rectangle()
                    .fill(Color.forestPrimary.opacity(0.35))
                    .frame(width: 2, height: 28)
                Circle()
                    .fill(Color.forestPrimary)
                    .frame(width: 10, height: 10)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(origin)
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
                    .lineLimit(1)
                Text(destination)
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.forestTextSecondary)
        }
    }

    private var facts: some View {
        let stops = load.stopCount > 0 ? load.stopCount : load.puCount + load.delCount
        return HStack(spacing: 10) {
            fact("mappin", distanceFact, Color.forestPrimary)
            if stops > 0 {
                fact("flag", stopsPhrase(stops, locale: locale), Color.forestWarning)
            }
            if let days = durationText {
                fact("clock", days, Color.forestSecondary)
            }
            Spacer(minLength: 4)
            sourceTag
        }
    }

    /// "2d" when the load lasted at least a day (contract: "600 mi · 2 stops · 2d").
    private var durationText: String? {
        let days = Int(load.durationDays.rounded())
        guard days >= 1, !load.isCancelled else { return nil }
        return String(localized: "load.card.daysShort \(days)")
    }

    private var sourceTag: some View {
        let source = LoadSourceTag.detect(tripId: load.tripId, rawMessage: load.rawMessage)
        let title: LocalizedStringKey
        let foreground: Color
        let background: AnyShapeStyle
        switch source {
        case .relay:
            title = "load.source.relay"
            foreground = Color.forestPrimary
            background = AnyShapeStyle(Color.forestSurfaceMuted)
        case .manual:
            title = "load.source.manual"
            foreground = Color.forestSuccess
            background = AnyShapeStyle(Color.successContainer)
        case .broker:
            title = "load.source.broker"
            foreground = Color.forestWarning
            background = AnyShapeStyle(Color.warningContainer)
        }
        return Text(title)
            .font(.appCaptionMedium)
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(background, in: Capsule())
    }

    private func fact(_ symbol: String, _ text: String, _ tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .lineLimit(1)
        }
    }

    private func iconButton(
        _ symbol: String,
        label: LocalizedStringKey,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.forestSecondary)
                .frame(width: 40, height: 40)
                .background(Color.forestSurfaceMuted, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .minimumHitTarget()
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

private func journalDate(_ date: Date, locale: Locale) -> String {
    DateUtils.weekdayShortDay(date, locale: locale)
}

private func stopsPhrase(_ count: Int, locale: Locale) -> String {
    // French agrees on 0/1 versus the rest. English and Russian keep the one/few/many split.
    if locale.language.languageCode?.identifier == "fr" {
        if count == 0 || count == 1 {
            return String(localized: "load.card.stops.one \(count)", locale: locale)
        }
        return String(localized: "load.card.stops.many \(count)", locale: locale)
    }
    let mod10 = count % 10
    let mod100 = count % 100
    if mod10 == 1 && mod100 != 11 {
        return String(localized: "load.card.stops.one \(count)", locale: locale)
    }
    if (2...4).contains(mod10) && !(12...14).contains(mod100) {
        return String(localized: "load.card.stops.few \(count)", locale: locale)
    }
    return String(localized: "load.card.stops.many \(count)", locale: locale)
}

/// Home captions with a capitalized month ("Dec 11 – Dec 17"). The shared widget caption keeps its own casing.
enum JournalMonthCase {
    static func caption(start: Date, end: Date, calendar: Calendar, locale: Locale) -> String {
        let raw = SplitWeekRange.homeCaption(start: start, end: end, calendar: calendar, locale: locale)
        return raw.split(separator: " ", omittingEmptySubsequences: false).map { part -> String in
            guard let first = part.first, first.isLetter else { return String(part) }
            return String(part).localizedCapitalized
        }.joined(separator: " ")
    }
}

/// One compact row of four quick actions under the summary (contract section 1, item 4):
/// Diesel, Expense, Scan, Paycheck, same order as the Android home quick actions.
struct JournalQuickActionStrip: View {
    var onTool: (JournalTool) -> Void

    private let items: [(JournalTool, String, LocalizedStringKey)] = [
        (.diesel, "fuelpump", "home.quick.diesel"),
        (.expenses, "receipt", "home.quick.expense"),
        (.scanner, "doc.viewfinder", "home.quick.scan"),
        (.paycheck, "banknote", "home.quick.paycheck"),
    ]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(items, id: \.0) { tool, symbol, title in
                Button {
                    onTool(tool)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Color.brandGoldInk)
                        Text(title)
                            .font(.appCaptionMedium)
                            .foregroundStyle(Color.forestText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(Color.forestCard, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.forestSeparator, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("qa.quick.\(tool.rawValue)")
            }
        }
    }
}
