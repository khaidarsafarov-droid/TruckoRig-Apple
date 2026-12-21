import SwiftUI
import UserNotifications

/// Goal tab: how the week is going and what it takes to close the gap.
struct WeeklyGoalView: View {

    @Environment(AppState.self) private var appState

    private var loads: [Load] { appState.catalog.loads }
    @State private var viewModel = WeeklyGoalViewModel()
    @AppStorage(GoalPlanKeys.viewMode) private var viewModeRaw = GoalViewMode.gross.rawValue
    @AppStorage(GoalPlanKeys.fixedCosts) private var fixedCosts: Double = 0
    @State private var fixedCostsDraft = ""
    @AppStorage(GoalPlanKeys.offDays) private var offDaysRaw = ""
    @State private var expandedDay: Date?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var contentWidth: CGFloat = 0

    /// Two columns only when the window really has room, not just a regular size class.
    private var usesColumns: Bool {
        sizeClass == .regular && contentWidth >= PadLayout.twoColumnMinWidth
    }
    @State private var showPaywall = false

    /// Active store subscription, including its introductory free trial (`PremiumController.isActive`).
    /// Free keeps the goal, ring, amount left and the week numbers; the planning tools are teased.
    private var goalUnlocked: Bool { appState.premium.isActive }

    private var calendar: TruckingWeek { appState.settings.truckingWeek }

    private var offDays: Set<Date> { GoalOffDays.parse(offDaysRaw, calendar: calendar.calendar) }

    /// Week progress with the schedule and per-day need on work days (days off / 34h resets excluded).
    private var progress: WeeklyGoalProgress {
        let base = viewModel.progress(
            loads: loads,
            target: appState.settings.weeklyGoal,
            calendar: calendar,
            locale: AppLocale.locale
        )
        guard let start = calendar.startDate(of: WeekRef(weekNumber: base.weekNumber, year: base.year)),
              viewModel.isCurrentWeek(in: calendar) else { return base }
        return GoalWorkDays.adjust(base, start: start, today: Date(), off: offDays, calendar: calendar.calendar)
    }

    var body: some View {
        @Bindable var model = viewModel
        let progress = progress

        ScrollView {
            if usesColumns {
                // iPad: goal and helpers on the left, the day plan and week numbers on the right.
                VStack(spacing: Spacing.section) {
                    weekSwitcher
                    HStack(alignment: .top, spacing: Spacing.section) {
                        VStack(spacing: Spacing.section) { goalSections(progress) }
                            .frame(maxWidth: .infinity, alignment: .top)
                        VStack(spacing: Spacing.section) {
                            planSection(progress)
                            breakdownCard(progress)
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
                .padding(Spacing.standard)
            } else {
                LazyVStack(spacing: Spacing.section) {
                    weekSwitcher
                    goalSections(progress)
                    planSection(progress)
                    breakdownCard(progress)
                }
                .padding(Spacing.standard)
            }
        }
        .forestBackground()
        .cabinEntranceScope()
        // The offer field uses a decimal pad, which has no Return key: Done / drag / tap-away must close it.
        .keyboardDismissable()
        .sheet(isPresented: $showPaywall) {
            PremiumPaywallSheet(entry: .goal, onClose: { showPaywall = false })
                .environment(appState)
        }
        .navigationTitle("tab.goal")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("goal.edit", action: startEditing)
                    .accessibilityIdentifier("qa.goal.edit")
            }
        }
        .sheet(isPresented: $model.isEditingGoal) {
            GoalEditorView(
                draft: $model.goalDraft,
                errorKey: $model.goalError,
                suggestions: suggestedGoals,
                fixedCostsDraft: $fixedCostsDraft,
                fixedCostsLocked: !goalUnlocked,
                onUnlockFixedCosts: { showPaywall = true }
            ) { newGoal, costs in
                appState.setWeeklyGoal(newGoal)
                if goalUnlocked {
                    fixedCosts = costs
                }
                // Re-plans the Thursday / Saturday reminders with the new goal and switch.
                WidgetBridge.publishWeek(
                    loads: appState.catalog.loads,
                    finance: appState.catalog.financeRecords(week: appState.settings.truckingWeek),
                    settings: appState.settings,
                    premium: goalUnlocked
                )
            }
        }
        // The widget reads a precomputed snapshot, not the encrypted journal. Republish the
        // current week when this screen recomputes it.
        .task(id: progress) {
            if viewModel.isCurrentWeek(in: calendar) {
                if progress.paceStatus == .goalMet,
                   FeedbackManager.goalReachedIfNew(
                    weekNumber: progress.weekNumber,
                    year: progress.year,
                    goalAmount: progress.targetAmount
                   ) {
                    appState.noteCabinWin(.goalReached)
                }
                WidgetBridge.publishWeek(
                    loads: appState.catalog.loads,
                    finance: appState.catalog.financeRecords(week: appState.settings.truckingWeek),
                    settings: appState.settings,
                    premium: goalUnlocked
                )
            }
        }
    }

    // MARK: - Sections

    /// Hero, schedule and load helper, or the empty state when no goal is set.
    @ViewBuilder
    private func goalSections(_ progress: WeeklyGoalProgress) -> some View {
        if progress.targetAmount > 0 {
            let header = goalUnlocked ? headerProgress(progress) : progress
            GoalHeroCard(
                progress: header,
                measurement: appState.settings.measurementSystem,
                onEdit: startEditing,
                basis: goalUnlocked ? heroBasis(progress) : nil,
                streakWeeks: goalUnlocked ? GoalPlanTools.streak(metNewestFirst: pastWeeksMet(progress)) : 0,
                premium: goalUnlocked
            )
            .cabinStagger(index: 0, id: "goalHero")
            if goalUnlocked {
                paceCard(header)
                historyCard(progress)
            }
            // Loads are gross, so the helper works on the gross remainder.
            if goalUnlocked, showsLoadNeed(progress) {
                GoalLoadNeedCard(
                    remaining: progress.remainingAmount,
                    workDaysLeft: progress.daysRemainingInWeek,
                    weekRate: GoalHeadline.ratePerMile(
                        gross: progress.currentGross,
                        miles: progress.totalMiles
                    ),
                    measurement: appState.settings.measurementSystem
                )
            }
        } else {
            GoalEmptyCard(
                progress: progress,
                suggestions: suggestedGoals,
                lastWeekGross: lastWeekGross,
                measurement: appState.settings.measurementSystem,
                onPick: { appState.setWeeklyGoal($0) },
                onCustom: startEditing
            )
        }
    }

    /// Day plan for Premium; on the free plan the same card under the teaser. No prompt opens by itself.
    @ViewBuilder
    private func planSection(_ progress: WeeklyGoalProgress) -> some View {
        if goalUnlocked || progress.targetAmount <= 0 {
            dayPlanCard(progress)
        } else {
            GoalPremiumTeaser(onOpen: { showPaywall = true }) {
                dayPlanCard(progress)
            }
        }
    }

    private var weekSwitcher: some View {
        HStack {
            Button {
                expandedDay = nil
                viewModel.step(-1, in: calendar)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .accessibilityLabel("goal.previousWeek")

            Spacer()

            VStack(spacing: 2) {
                Text(progress.weekLabel)
                    .font(.appHeadline)
                if !viewModel.isCurrentWeek(in: calendar) {
                    Button("goal.backToCurrent") {
                        expandedDay = nil
                        viewModel.resetToCurrentWeek()
                    }
                        .font(.appCaption)
                }
            }

            Spacer()

            Button {
                expandedDay = nil
                viewModel.step(1, in: calendar)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(minWidth: 48, minHeight: 48)
            }
            .accessibilityLabel("goal.nextWeek")
            .disabled(viewModel.isCurrentWeek(in: calendar))
        }
        .foregroundStyle(Color.forestPrimary)
    }

    // MARK: - Gross / after diesel

    private var viewMode: Binding<GoalViewMode> {
        Binding(
            get: { GoalViewMode(saved: viewModeRaw) },
            set: { viewModeRaw = $0.rawValue }
        )
    }

    /// Fuel bought in the goal's week (same trucking week as the loads), by fill date.
    private func weekDiesel(_ progress: WeeklyGoalProgress) -> Double {
        let ref = WeekRef(weekNumber: progress.weekNumber, year: progress.year)
        return appState.catalog.diesel
            .filter { calendar.week(for: $0.fillDate.noon(in: calendar.calendar.timeZone)) == ref }
            .reduce(0) { $0 + $1.totalCost }
    }

    /// Est. Operating Net of the goal's week, from the shared finance engine.
    private func weekNet(_ progress: WeeklyGoalProgress) -> Double {
        let ref = WeekRef(weekNumber: progress.weekNumber, year: progress.year)
        guard let start = calendar.startDate(of: ref) else { return progress.currentGross }
        let first = FinanceDate.of(date: start, zone: calendar.calendar.timeZone)
        let window = FinanceWindow(start: first, end: first.adding(days: 6))
        let records = appState.catalog.financeRecords(week: calendar)
        return Double(FinanceMetrics.totals(records, window).estOperatingNetCents) / 100
    }

    /// The header and pace switch basis; the day plan stays on gross (it is built from loads).
    private func headerProgress(_ progress: WeeklyGoalProgress) -> WeeklyGoalProgress {
        switch viewMode.wrappedValue {
        case .gross: return progress
        case .afterDiesel: return GoalNetMath.afterDiesel(progress, weekDiesel: weekDiesel(progress))
        case .afterAllCosts: return GoalNetMath.afterAllCosts(progress, weekNet: weekNet(progress))
        }
    }

    private func heroBasis(_ progress: WeeklyGoalProgress) -> GoalHeroBasis {
        GoalHeroBasis(
            mode: viewMode,
            weekDiesel: weekDiesel(progress),
            fixedCosts: fixedCosts,
            grossProgress: progress,
            weekNet: viewMode.wrappedValue == .afterAllCosts ? weekNet(progress) : nil
        )
    }

    private func startEditing() {
        fixedCostsDraft = fixedCosts > 0 ? WeeklyGoalInput.format(fixedCosts) : ""
        viewModel.goalDraft = WeeklyGoalInput.format(appState.settings.weeklyGoal)
        viewModel.goalError = nil
        viewModel.isEditingGoal = true
    }

    private func paceCard(_ progress: WeeklyGoalProgress) -> some View {
        SoftCard {
            SectionHeader(title: "goal.pace")
            if GoalHeadline.isGoalMet(progress) {
                // Goal met: no "$0 needed" or negative numbers, just the surplus and the pace.
                HStack {
                    StatTile(
                        title: "goal.overGoal",
                        value: "+" + Formatters.money(GoalHeadline.overGoal(progress)),
                        tint: .brandGoldInk
                    )
                    StatTile(title: "goal.avgPerDay", value: Formatters.money(GoalHeadline.averagePerDay(progress)))
                }
            } else {
                paceTiles(progress)
            }
            Text("goal.pace.hint")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
    }

    private func paceTiles(_ progress: WeeklyGoalProgress) -> some View {
        HStack {
            StatTile(
                title: "goal.dailyNeeded",
                value: progress.dailyTargetNeeded > 0 ? Formatters.money(progress.dailyTargetNeeded) : "—"
            )
            StatTile(
                title: "goal.actualDaily",
                value: progress.actualDailyYield > 0 ? Formatters.money(progress.actualDailyYield) : "—",
                tint: progress.paceStatus.tint
            )
            StatTile(title: "goal.daysLeft", value: "\(progress.daysRemainingInWeek)")
        }
    }

    private func dayPlanCard(_ progress: WeeklyGoalProgress) -> some View {
        let plan = viewModel.dayPlan(loads: loads, progress: progress, calendar: calendar, off: offDays)
        return SoftCard {
            HStack {
                Text("goal.day.plan")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                Spacer()
                if !GoalHeadline.isGoalMet(progress) {
                    Text(String(localized: "goal.days.left.chip \(progress.daysRemainingInWeek)"))
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.brandGoldInk)
                }
            }
            let mode = DayPlanMode(progress)
            if mode == .plan {
                Text(normLine(plan))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            ForEach(plan.rows, id: \.date) { row in
                let isOff = offDays.contains(row.date)
                Button {
                    expandedDay = expandedDay == row.date ? nil : row.date
                } label: {
                    if isOff && row.gross.cents == 0 {
                        offDayRow(row)
                    } else {
                        dayPlanRow(row, mode: mode)
                    }
                }
                .buttonStyle(.plain)
                if expandedDay == row.date {
                    GoalDayLoadsPanel(loads: loadsOn(row.date), isOff: isOff) {
                        toggleOff(row.date)
                    }
                }
            }
            if plan.needsReconcile {
                let days = USMoneyFormat.currency(plan.daysGross)
                let week = USMoneyFormat.currency(plan.reportedGross)
                Text(String(localized: "goal.day.plan.reconcile \(days) \(week)"))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
    }

    /// "Daily norm (goal ÷ 7)", or ÷ work days once days off are marked.
    private func normLine(_ plan: DayPlan) -> String {
        let norm = USMoneyFormat.currency(plan.dailyNorm)
        guard plan.workDays < 7 else { return String(localized: "goal.day.plan.norm \(norm)") }
        return String(localized: "goal.day.plan.normWork \(plan.workDays) \(norm)")
    }

    private func dayPlanRow(_ row: DayPlanRow, mode: DayPlanMode) -> some View {
        let future = row.status == .future
        let booked = row.status == .futureBooked
        let today = row.status == .today
        // With the goal met or not set there is nothing left to plan: open future days show "—".
        let openFuture = future && mode != .plan
        let amount = openFuture ? "—" : USMoneyFormat.currency(future ? row.needed.dollars : row.gross.dollars)
        let caption: String
        if booked && mode == .noGoal {
            caption = String(localized: "goal.day.factOnly")
        } else if booked {
            caption = String(localized: "goal.day.byLoad \(row.planPercent)")
        } else if openFuture {
            caption = mode == .goalMet ? String(localized: "goal.day.closed") : ""
        } else if future {
            caption = String(localized: "goal.day.needed")
        } else if mode == .noGoal {
            caption = String(localized: "goal.day.factOnly")
        } else {
            caption = String(localized: "goal.day.fact \(row.planPercent)")
        }
        return HStack(spacing: 12) {
            dayMark(row)
            VStack(alignment: .leading, spacing: 2) {
                Text(dayName(row.date))
                    .font(.appCallout)
                    .foregroundStyle(Color.forestText)
                Text(today ? String(localized: "goal.day.today \(dayDate(row.date))") : dayDate(row.date))
                    .font(.appCaption)
                    .foregroundStyle(today ? Color.forestPrimary : Color.forestTextSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(amount)
                    .font(.appHeadline)
                    .foregroundStyle(booked || future ? Color.forestTextSecondary : Color.forestText)
                Text(caption)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            Image(systemName: expandedDay == row.date ? "chevron.up" : "chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.forestTextSecondary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    /// A day marked off or a 34h reset: moon mark, no amount, not counted in the plan.
    private func offDayRow(_ row: DayPlanRow) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "moon.zzz.fill")
                .foregroundStyle(Color.forestTextSecondary)
                .frame(width: 28, height: 28)
                .accessibilityLabel(Text("goal.day.off.cd"))
            VStack(alignment: .leading, spacing: 2) {
                Text(dayName(row.date))
                    .font(.appCallout)
                    .foregroundStyle(Color.forestText)
                Text(dayDate(row.date))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("—")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                Text("goal.day.off")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            Image(systemName: expandedDay == row.date ? "chevron.up" : "chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.forestTextSecondary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private func showsLoadNeed(_ progress: WeeklyGoalProgress) -> Bool {
        progress.remainingAmount > 0 && progress.daysRemainingInWeek > 0 && viewModel.isCurrentWeek(in: calendar)
    }

    private func toggleOff(_ date: Date) {
        offDaysRaw = GoalOffDays.toggling(date, in: offDaysRaw, today: Date(), calendar: calendar.calendar)
    }

    /// Loads that put money on `date`: pickup through finish.
    private func loadsOn(_ date: Date) -> [Load] {
        let cal = calendar.calendar
        let day = cal.startOfDay(for: date)
        return loads.filter { load in
            cal.startOfDay(for: load.date) <= day && day <= cal.startOfDay(for: load.effectiveFinishDate)
        }
        .sorted { $0.totalRate > $1.totalRate }
    }

    /// Closed weeks before this one, newest first, judged against the current goal (streak chip).
    private func pastWeeksMet(_ progress: WeeklyGoalProgress) -> [Bool] {
        let ref = WeekRef(weekNumber: progress.weekNumber, year: progress.year)
        return (1...6).map { back in
            let week = calendar.shift(ref, by: -back)
            return weekGross(week) >= progress.targetAmount && progress.targetAmount > 0
        }
    }

    private func weekGross(_ week: WeekRef) -> Double {
        loads.filter { $0.weekNumber == week.weekNumber && $0.year == week.year }.reduce(0) { $0 + $1.totalRate }
    }

    private func dayMark(_ row: DayPlanRow) -> some View {
        let label: String
        switch row.status {
        case .today: label = String(localized: "goal.day.today.cd")
        case .pastMet: label = String(localized: "goal.day.met.cd")
        case .pastMissed: label = String(localized: "goal.day.missed.cd")
        case .future: label = String(localized: "goal.day.future.cd")
        case .futureBooked: label = String(localized: "goal.day.booked.cd")
        }
        return Image(systemName: markSymbol(row.status))
            // A short day is not an error: neutral mark, gold for days that hit the plan.
            .foregroundStyle(row.status == .pastMissed ? Color.forestTextSecondary : Color.brandGoldInk)
            .frame(width: 28, height: 28)
            .accessibilityLabel(label)
    }

    private func markSymbol(_ status: DayPlanRow.Status) -> String {
        switch status {
        case .pastMet: return "checkmark.circle.fill"
        case .pastMissed: return "minus.circle"
        case .today: return "circle.circle"
        case .future: return "circle"
        case .futureBooked: return "circle.dashed.inset.filled"
        }
    }

    private var suggestedGoals: [Double] {
        SuggestedWeeklyGoals.amounts(closedWeekGross: lastWeekGross)
    }

    private var lastWeekGross: Double {
        let previous = appState.settings.truckingWeek.previousWeek()
        return loads
            .filter { $0.weekNumber == previous.weekNumber && $0.year == previous.year }
            .reduce(0) { $0 + $1.totalRate }
    }

    private func dayName(_ date: Date) -> String {
        DateUtils.string(
            date,
            format: "EEEE",
            locale: AppLocale.locale,
            calendar: appState.settings.truckingWeek.calendar
        )
    }

    private func dayDate(_ date: Date) -> String {
        let formatted = DateUtils.string(
            date,
            format: "d MMM",
            locale: AppLocale.locale,
            calendar: appState.settings.truckingWeek.calendar
        )
        return formatted.replacingOccurrences(of: ".", with: "").lowercased(with: AppLocale.locale)
    }

    /// Closed weeks before this one, newest first, with a check when they cleared the current goal.
    @ViewBuilder
    private func historyCard(_ progress: WeeklyGoalProgress) -> some View {
        let records = closedWeeks(progress)
        if GoalWeekHistory.showsCard(records) {
            SoftCard {
                SectionHeader(title: "goal.history.title")
                if let change = weekChange(progress) {
                    Text(String(localized: "goal.history.vsLast \(change)"))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                ForEach(records, id: \.week) { record in
                    HStack(spacing: 8) {
                        Text(record.label)
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        if record.met {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(Color.forestSuccess)
                                .accessibilityLabel("goal.status.met")
                        }
                        Text(Formatters.money(record.gross))
                            .font(.appBodyMedium)
                            .foregroundStyle(Color.forestText)
                    }
                }
            }
        }
    }

    private func closedWeeks(_ progress: WeeklyGoalProgress) -> [GoalWeekRecord] {
        let ref = WeekRef(weekNumber: progress.weekNumber, year: progress.year)
        var grossByWeek: [WeekRef: Double] = [:]
        for load in loads {
            let week = WeekRef(weekNumber: load.weekNumber, year: load.year)
            grossByWeek[week, default: 0] += load.totalRate
        }
        let formatter = WeekLabelFormatter(week: calendar, locale: AppLocale.locale)
        return GoalWeekHistory.records(
            grossByWeek: grossByWeek,
            current: ref,
            target: progress.targetAmount,
            calendar: calendar,
            label: { formatter.shortLabel(for: $0) }
        )
    }

    /// "+12%" / "−47%" against the week before.
    private func weekChange(_ progress: WeeklyGoalProgress) -> String? {
        let ref = WeekRef(weekNumber: progress.weekNumber, year: progress.year)
        let previous = weekGross(calendar.shift(ref, by: -1))
        let change = GoalPlanTools.changePercent(current: progress.currentGross, previous: previous)
        guard let pct = change else { return nil }
        return pct > 0 ? "+\(pct)%" : "\(pct)%"
    }

    private func breakdownCard(_ progress: WeeklyGoalProgress) -> some View {
        SoftCard {
            SectionHeader(title: "goal.week")
            HStack {
                StatTile(title: "stat.loads", value: "\(progress.loadsCount)")
                StatTile(
                    title: UnitCopy.distanceStat(appState.settings.measurementSystem),
                    value: Formatters.miles(progress.totalMiles, system: appState.settings.measurementSystem)
                )
                StatTile(title: "stat.daysActive", value: progress.totalActiveDays.formatted(.number.precision(.fractionLength(1)).locale(AppLocale.locale)))
            }
            HStack {
                StatTile(title: "goal.remaining", value: Formatters.money(progress.remainingAmount))
                StatTile(title: "goal.expectedByNow", value: Formatters.money(progress.expectedGrossByNow))
            }
        }
    }
}

/// Progress ring with a pace tick and, when fixed costs are set, a breakeven dot.
struct GoalProgressRing: View {
    let progress: WeeklyGoalProgress
    /// Share of the goal where weekly fixed costs (plus diesel, in gross mode) sit.
    var breakevenFraction: Double?
    @Environment(\.cabinReduceMotion) private var reduceMotion

    private var expectedFraction: Double {
        // No schedule marker once the goal is met or when there is no goal.
        guard progress.targetAmount > 0, !GoalHeadline.isGoalMet(progress) else { return 0 }
        return min(1, progress.expectedGrossByNow / progress.targetAmount)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.forestSurfaceMuted, lineWidth: 14)

            Circle()
                .trim(from: 0, to: progress.progressFraction)
                .stroke(
                    AngularGradient(colors: [Color.goldStart, Color.goldEnd], center: .center),
                    style: StrokeStyle(lineWidth: 14, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: progress.progressFraction)

            if expectedFraction > 0 {
                Circle()
                    .trim(from: max(0, expectedFraction - 0.004), to: min(1, expectedFraction + 0.004))
                    .stroke(Color.forestText, style: StrokeStyle(lineWidth: 18, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }

            if let fraction = breakevenFraction, fraction > 0 {
                GeometryReader { geo in
                    let side = min(geo.size.width, geo.size.height)
                    let radius = side / 2 - 7
                    let angle = (-90 + fraction * 360) * Double.pi / 180
                    Circle()
                        .stroke(Color.brandGold, lineWidth: 2)
                        .background(Circle().fill(Color.forestCard))
                        .frame(width: 12, height: 12)
                        .position(
                            x: geo.size.width / 2 + CGFloat(cos(angle)) * radius,
                            y: geo.size.height / 2 + CGFloat(sin(angle)) * radius
                        )
                }
                .accessibilityHidden(true)
            }

            VStack(spacing: 0) {
                Text(percentText)
                    .font(.appNumber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: 92)
                Text("goal.complete")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("goal.a11y.progress \(percentText)"))
    }

    /// The ring stops at a full circle. The label stays at 99 until the goal is actually reached,
    /// then keeps going: 100%, 130%, 1000%.
    private var percentText: String {
        let label = GoalPercentLabel.display(rawPercent: progress.progressPercent)
        return Formatters.percent(Double(label) / 100)
    }
}

/// Sheet for setting the weekly gross target, including Android's suggestion chips.
struct GoalEditorView: View {
    @Binding var draft: String
    @Binding var errorKey: String?
    var suggestions: [Double]
    @Binding var fixedCostsDraft: String
    var fixedCostsLocked = false
    var onUnlockFixedCosts: () -> Void = {}
    let onSave: (Double, Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var detent: PresentationDetent = .medium
    @AppStorage(GoalPlanKeys.nudges) private var nudgesOn = true
    @FocusState private var focus: String?

    private var focusBinding: Binding<String?> {
        Binding(get: { focus }, set: { focus = $0 })
    }

    var body: some View {
        NavigationStack {
            FocusedForm(focus: $focus) {
                SoftTextField(
                    title: "goal.target",
                    text: $draft,
                    keyboard: .decimalPad,
                    fieldID: "qa.goal.amount"
                )
                    .keyboardFocus(KeyboardField.goalTarget, in: focusBinding)
                Text("goal.target.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                if !suggestions.isEmpty {
                    Text("goal.pick")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                    HStack {
                        ForEach(suggestions.prefix(3), id: \.self) { amount in
                            Button(SuggestedWeeklyGoals.chip(amount)) {
                                draft = WeeklyGoalInput.format(amount)
                                errorKey = nil
                            }
                            .buttonStyle(.softSecondary)
                        }
                    }
                }
                if fixedCostsLocked {
                    Button {
                        dismiss()
                        onUnlockFixedCosts()
                    } label: {
                        Label("goal.fixedCosts", systemImage: "lock.fill")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.brandGoldInk)
                } else {
                    SoftTextField(title: "goal.fixedCosts", text: $fixedCostsDraft, keyboard: .decimalPad)
                        .keyboardFocus(KeyboardField.goalFixedCosts, in: focusBinding)
                    Text("goal.fixedCosts.hint")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                Toggle("goal.nudges.toggle", isOn: $nudgesOn)
                    .tint(Color.brandGold)
                    .foregroundStyle(Color.forestText)
                    .frame(minHeight: 48)
                Text("goal.nudges.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                if errorKey != nil {
                    Text("goal.error.amount")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestError)
                }
            }
            .navigationTitle("goal.edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.save") { save() }
                        .accessibilityIdentifier("qa.form.save")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
            .onChange(of: nudgesOn) { _, isOn in
                if !isOn {
                    UNUserNotificationCenter.current()
                        .removePendingNotificationRequests(withIdentifiers: GoalNudgeCenter.identifiers)
                }
            }
            .onChange(of: fixedCostsDraft) { _, newValue in
                let sanitized = WeeklyGoalInput.sanitize(newValue)
                if sanitized != newValue {
                    fixedCostsDraft = sanitized
                }
            }
            .onChange(of: draft) { _, newValue in
                let sanitized = WeeklyGoalInput.sanitize(newValue)
                if sanitized != newValue {
                    draft = sanitized
                }
                errorKey = nil
            }
            .onChange(of: focus) { _, newValue in
                detent = KeyboardSheetDetent.resolved(resting: .medium, fieldFocused: newValue != nil)
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
    }

    private func save() {
        guard let amount = WeeklyGoalInput.parseGoalAmount(draft) else {
            errorKey = "goal.error.amount"
            return
        }
        let costs: Double
        if fixedCostsLocked {
            costs = 0
        } else {
            let trimmed = fixedCostsDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                costs = 0
            } else if let parsed = WeeklyGoalInput.parseGoalAmount(trimmed) {
                costs = parsed
            } else {
                errorKey = "goal.error.amount"
                return
            }
        }
        onSave(amount, costs)
        dismiss()
    }
}

/// What the day plan can promise: a plan, facts only (no goal), or nothing left (goal met).
enum DayPlanMode {
    case plan
    case noGoal
    case goalMet

    init(_ progress: WeeklyGoalProgress) {
        if progress.targetAmount <= 0 {
            self = .noGoal
        } else if GoalHeadline.isGoalMet(progress) {
            self = .goalMet
        } else {
            self = .plan
        }
    }
}

/// Goal-screen options stored on the device (not part of the journal backup yet).
enum GoalPlanKeys {
    static let viewMode = "truckorig.goalPlan.viewMode"
    static let fixedCosts = "truckorig.goalPlan.fixedCosts"
    static let offDays = "truckorig.goalPlan.offDays"
    static let nudges = "truckorig.goalPlan.nudges"

    /// Thursday / Saturday reminders, on unless the driver turned them off in the goal editor.
    static var nudgesEnabled: Bool {
        UserDefaults.standard.object(forKey: nudges) as? Bool ?? true
    }
}
