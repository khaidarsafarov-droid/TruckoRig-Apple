import SwiftUI

/// Home screen: week card, then every trip, newest week first.
struct JournalView: View {

    @Environment(AppState.self) private var appState

    private var loads: [Load] {
        let all = appState.catalog.loads
        guard let undoLoad else { return all }
        return all.filter { $0.id != undoLoad.id }
    }

    @State private var viewModel = JournalViewModel()
    @State private var isAddingLoad = false
    @State private var isSearching = false
    @State private var tool: JournalTool?
    /// Settings, opened from the last item of the journal menu (moved from Profile).
    @State private var isShowingSettings = false
    @State private var cameraLoad: Load?
    @State private var scannerLoad: Load?
    @State private var syncNotice: String?
    @State private var paywallEntry: PaywallEntry?
    @State private var showSurvey = false
    @State private var isChoosingShareFormat = false
    /// Period report "Include maintenance" toggle. ON by default.
    @AppStorage("periodReport.includeMaintenance") private var reportIncludesMaintenance = true
    @State private var isShowingCalendar = false
    @State private var shareActivity: PeriodReportActivity?
    @State private var pdfPreview: PDFPreviewItem?
    /// Shown while the period report is built, so a slow PDF doesn't look like a dead tap (Android C8).
    @State private var isPreparingReport = false
    /// iPad split view. The phone list uses `NavigationLink` instead.
    @State private var selectedLoadID: UUID?
    /// Phone: the load opened from a card button (a Button keeps the list from adding a second chevron).
    @State private var openedLoad: Load?
    @State private var isShowingPrivacy = false
    @AppStorage("checklistDismissed") private var checklistDismissed = false
    /// Swipe delete with Undo: the load is hidden at once and really deleted when the Undo banner closes.
    @State private var undoLoad: Load?
    @State private var undoTask: Task<Void, Never>?
    @State private var connectivity = JournalConnectivity()
    /// True while a pull-to-refresh sync runs.
    @State private var isSyncing = false
    /// Load whose delete failed; the banner offers Retry (contract section 4).
    @State private var deleteFailedLoad: Load?
    /// Compact cards choice, remembered (Android "Compact cards" toggle).
    @AppStorage("compactCards") private var compactCardsPreferred = false
    @State private var isSettingGoal = false
    @State private var fabCollapsed = false
    @State private var goalDraft = ""
    @State private var goalError: String?
    @State private var goalFixedCostsDraft = ""
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.suppressesJournalSplit) private var suppressesJournalSplit
    @Environment(\.cabinReduceMotion) private var reduceMotion

    private var showsSplit: Bool { horizontalSizeClass == .regular && !suppressesJournalSplit }
    /// iPad sidebar: list and load side by side in the sidebar's detail column (no nested split).
    /// The list beside the detail only when the detail column is wide enough; a portrait iPad pushes the load.
    private var showsInlineSplit: Bool {
        horizontalSizeClass == .regular && suppressesJournalSplit
            && journalWidth >= PadLayout.listDetailMinWidth
    }
    @State private var journalWidth: CGFloat = PadLayout.listDetailMinWidth

    private var selectedLoad: Load? {
        guard let selectedLoadID else { return nil }
        return loads.first(where: { $0.id == selectedLoadID })
    }

    private var sections: [JournalSection] {
        viewModel.sections(from: loads, week: appState.settings.truckingWeek, locale: AppLocale.locale)
    }

    /// Compact two-line cards once the journal is long (contract section 3, 200+ loads).
    private var usesCompactCards: Bool { showsCompactToggle && compactCardsPreferred }

    /// The compact toggle appears once the journal has more than 20 loads.
    private func openGoalEditor() {
        goalDraft = ""
        goalError = nil
        isSettingGoal = true
    }

    private var previousWeekGross: Double {
        let week = appState.settings.truckingWeek
        let previous = week.previousWeek()
        let weekLoads = appState.catalog.loads.filter {
            $0.weekNumber == previous.weekNumber && $0.year == previous.year
        }
        return LoadTotals.of(weekLoads.map(\.summary)).totalRate
    }

    private var showsCompactToggle: Bool { appState.catalog.loads.count > 20 }
    private var profileHasName: Bool {
        !(appState.catalog.profile?.name ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    private var currentWeek: WeekRef {
        appState.settings.truckingWeek.currentWeek()
    }

    var body: some View {
        journalLayout
            .readsContainerWidth($journalWidth)
    }

    @ViewBuilder
    private var journalLayout: some View {
        if showsSplit {
            NavigationSplitView {
                journalList
            } detail: {
                if let selectedLoadID, let load = loads.first(where: { $0.id == selectedLoadID }) {
                    LoadDetailView(load: load)
                } else {
                    ContentUnavailableView {
                        Label("journal.select.title", systemImage: "list.bullet.rectangle")
                    } description: {
                        Text("journal.select.message")
                    }
                }
            }
            .navigationSplitViewStyle(.balanced)
        } else if showsInlineSplit {
            HStack(spacing: 0) {
                journalList
                    .frame(minWidth: 320, idealWidth: 400, maxWidth: 440)
                Divider()
                inlineDetail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            journalList
        }
    }

    @ViewBuilder
    private var inlineDetail: some View {
        if let load = selectedLoad {
            LoadDetailView(load: load)
                .id(load.id)
        } else {
            ContentUnavailableView {
                Label("journal.select.title", systemImage: "list.bullet.rectangle")
            } description: {
                Text("journal.select.message")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .forestBackground()
        }
    }

    /// Top of the journal: compact bar and the summary card (split out so the List type-checks quickly).
    @ViewBuilder
    private func homeTopSection(grouped: [JournalSection]) -> some View {
        Section {
            JournalHomeHeader(
                showsTools: horizontalSizeClass != .regular,
                onSearch: {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                        isSearching.toggle()
                    }
                    if !isSearching { viewModel.searchText = "" }
                },
                onShare: { isChoosingShareFormat = true },
                onTool: { tool = $0 },
                onSettings: { isShowingSettings = true },
                onPrivacy: { isShowingPrivacy = true }
            )
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 4, trailing: 12))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)

            if !loads.isEmpty && !grouped.isEmpty {
                weekHero(visible: grouped.flatMap(\.loads))
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
    }

    @ViewBuilder
    private var journalList: some View {
        if appState.catalog.hasLoadedOnce {
            loadedJournalList
        } else {
            ScrollView {
                JournalLoadingSkeleton()
                    .padding(16)
            }
            .forestBackground()
            // iPad keeps the bar so portrait still has the system sidebar button (GB-138 8.3).
            .toolbar(horizontalSizeClass == .regular ? .automatic : .hidden, for: .navigationBar)
        }
    }

    private var loadedJournalList: some View {
        let grouped = sections
        @Bindable var model = viewModel

        return ScrollViewReader { proxy in
        List {
            homeTopSection(grouped: grouped)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(
                            key: JournalScrollOffsetKey.self,
                            value: proxy.frame(in: .named("journalScroll")).minY
                        )
                    }
                )

            if !loads.isEmpty {
                JournalQuickActionStrip(onTool: { tool = $0 })
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            if !loads.isEmpty && !checklistDismissed {
                let banner = ActivationChecklistBanner(
                    profileComplete: profileHasName,
                    hasGoal: appState.settings.weeklyGoal > 0,
                    hasDiesel: !appState.catalog.diesel.isEmpty,
                    onClose: { checklistDismissed = true }
                )
                if !banner.isComplete {
                    banner
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }

            if loads.isEmpty && !checklistDismissed {
                ActivationChecklistCard(
                    profileComplete: profileHasName,
                    hasGoal: appState.settings.weeklyGoal > 0,
                    hasDiesel: !appState.catalog.diesel.isEmpty,
                    onClose: { checklistDismissed = true }
                )
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            if showSurvey {
                Day7SurveyBanner(
                    onSubscribe: { paywallEntry = .general },
                    onEnough: {
                        var record = Day7SurveyStore(scope: appState.persistence.scope).load(now: Date())
                        record = Day7SurveyPolicy.optOut(record)
                        Day7SurveyStore(scope: appState.persistence.scope).save(record)
                        showSurvey = false
                    }
                )
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            if isSyncing {
                JournalStatusBanner(kind: .syncing)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            if connectivity.isOffline {
                JournalStatusBanner(kind: .offline)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            if isSearching {
                journalSearch
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            journalFilter
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

            if showsCompactToggle && !grouped.isEmpty {
                compactToggle
                    .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            ForEach(grouped) { section in
                Section {
                    ForEach(Array(section.loads.enumerated()), id: \.element.id) { index, load in
                        journalLoadRow(load, index: index)
                    }
                } header: {
                    // Multi-week views (This month, All loads, ranges) show every week header;
                    // the current-week view already has the summary card.
                    if section.week != currentWeek || !selectionIsCurrentWeek {
                        WeekHeaderView(section: section)
                    }
                }
            }

            if loads.isEmpty {
                emptyState
            } else if grouped.isEmpty {
                noResultsState
            }
        }
        .coordinateSpace(name: "journalScroll")
        .onPreferenceChange(JournalScrollOffsetKey.self) { offset in
            // Android collapses after 48 dp of scroll.
            let collapsed = offset < -48
            if collapsed != fabCollapsed { fabCollapsed = collapsed }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.interactively)
        .sensoryFeedback(.selection, trigger: viewModel.filter)
        .scrollContentBackground(.hidden)
        .overlay {
            if isPreparingReport {
                ProgressView("journal.share.preparing")
                    .tint(Color.forestAccent)
                    .foregroundStyle(Color.forestText)
                    .padding(Spacing.standard)
                    .background(Color.forestCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityIdentifier("journal.share.preparing")
            }
        }
        // Room under the last card so the floating add button and the tab bar never cover it.
        .contentMargins(.bottom, loads.isEmpty ? 24 : 96, for: .scrollContent)
        // iPad sidebar shows the journal as one column; stop cards stretching across 13 inches.
        .padReadable()
        .forestBackground()
        .cabinEntranceScope()
        .cabinResultsReveal(id: "\(viewModel.filter)-\(viewModel.searchText)")
        .refreshable {
            isSyncing = true
            let notice = await appState.telegram.pullToRefresh()
            isSyncing = false
            syncNotice = notice
        }
        .overlay(alignment: .bottom) {
            if let failed = deleteFailedLoad {
                HStack(spacing: 16) {
                    Text("home.delete.failed")
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.heroText)
                    Button("settings.premium.retry") {
                        deleteFailedLoad = nil
                        performDelete(failed)
                    }
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.brandGold)
                    .accessibilityIdentifier("qa.journal.retryDelete")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.forestPrimary, in: Capsule())
                .padding(.bottom, 84)
                .accessibilityIdentifier("qa.journal.deleteFailedBanner")
            } else if let undoLoad {
                HStack(spacing: 16) {
                    Text(verbatim: String(localized: "home.deleted.snackbar \(undoLoad.tripId)"))
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.heroText)
                        .lineLimit(1)
                    Button("action.undo") {
                        undoTask?.cancel()
                        undoTask = nil
                        self.undoLoad = nil
                    }
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.brandGold)
                    .accessibilityIdentifier("qa.journal.undoDelete")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.forestPrimary, in: Capsule())
                .padding(.bottom, 84)
                .accessibilityIdentifier("qa.journal.deletedBanner")
            } else if let syncNotice {
                JournalStatusBanner(kind: .imported, message: syncNotice)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 84)
                    .task(id: syncNotice) {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        self.syncNotice = nil
                    }
            }
        }
        // Inline iPad split: the bar carries the selected load's title and edit/delete menu.
        .navigationTitle(showsInlineSplit ? (selectedLoad?.tripId ?? "") : "")
        // On iPad the bar stays visible so portrait keeps the system sidebar button (GB-138 8.3).
        .toolbar(horizontalSizeClass == .regular ? .automatic : .hidden, for: .navigationBar)
        .toolbar {
            // The floating add button hides over the detail pane; the bar carries it instead (GB-138 8.2).
            if showsInlineSplit && selectedLoad != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isAddingLoad = true
                    } label: {
                        Label("journal.addLoad", systemImage: "plus")
                    }
                    .tint(Color.forestPrimary)
                    .accessibilityIdentifier("qa.journal.addLoad.toolbar")
                }
            }
        }
        .background(
            AfterNavigationTransition(
                onDidAppear: {
                    connectivity.start()
                    revealSharedLoad(using: proxy)
                },
                onDidDisappear: {
                    commitUndoDelete()
                }
            )
        )
        .onChange(of: appState.highlightedLoadIDs) { _, _ in
            revealSharedLoad(using: proxy)
        }
        .navigationDestination(item: $openedLoad) { load in
            LoadDetailView(load: load)
        }
        .sheet(isPresented: $isShowingPrivacy) {
            NavigationStack {
                PrivacyView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("action.done") { isShowingPrivacy = false }
                        }
                    }
            }
        }
        // Floating add button, bottom right, above the tab bar; hidden while the journal is empty
        // (the welcome card carries the add action there).
        .overlay(alignment: .bottomTrailing) {
            if !loads.isEmpty && !(showsInlineSplit && selectedLoad != nil) {
                JournalAddLoadButton(action: { isAddingLoad = true }, collapsed: fabCollapsed)
                    .padding(.trailing, 20)
                    .padding(.bottom, 16)
            }
        }
        .navigationDestination(item: $tool) { tool in
            JournalToolScreen(tool: tool)
        }
        .navigationDestination(isPresented: $isShowingSettings) {
            SettingsView()
                .toolbar(.visible, for: .navigationBar)
        }
        .sheet(isPresented: $isShowingCalendar) {
            LoadCalendarSheet(
                loads: loads,
                week: appState.settings.truckingWeek,
                selectedDay: [.onDate, .calendarWeek].contains(viewModel.filter) ? viewModel.selectedDay : nil,
                onSelectDay: { day in
                    viewModel.selectedDay = day
                    viewModel.filter = .onDate
                },
                onSelectWeek: { day in
                    viewModel.selectedDay = day
                    viewModel.filter = .calendarWeek
                },
                onSelectRange: { from, to in
                    viewModel.rangeStart = from
                    viewModel.rangeEnd = to
                    viewModel.filter = .dateRange
                },
                initialMode: viewModel.filter == .dateRange ? "range"
                    : (viewModel.filter == .calendarWeek ? "week" : "day"),
                rangeStart: viewModel.rangeStart,
                rangeEnd: viewModel.rangeEnd
            )
        }
        .sheet(isPresented: $isSettingGoal) {
            // Same goal-entry sheet as the Stats screen (Android opens a "Weekly goal" bottom sheet).
            GoalEditorView(
                draft: $goalDraft,
                errorKey: $goalError,
                suggestions: SuggestedWeeklyGoals.amounts(closedWeekGross: previousWeekGross),
                fixedCostsDraft: $goalFixedCostsDraft,
                fixedCostsLocked: true
            ) { newGoal, _ in
                appState.setWeeklyGoal(newGoal)
            }
        }
        .sheet(isPresented: $isAddingLoad) {
            AddLoadView()
                .presentationDetents([.large])
        }
        .sheet(item: $cameraLoad) { load in
            NavigationStack {
                CameraView(load: load)
            }
        }
        .sheet(item: $scannerLoad) { load in
            NavigationStack {
                ScannerView(load: load)
            }
        }
        .confirmationDialog(
            "journal.delete.confirm",
            isPresented: .isPresented($model.loadPendingDeletion),
            titleVisibility: .visible
        ) {
            Button("action.delete", role: .destructive) {
                FeedbackManager.play(.deleteGesture)
                deletePending()
            }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text(viewModel.loadPendingDeletion?.tripId ?? "")
        }
        .alert(
            "error.title",
            isPresented: .isPresented($model.errorMessage),
            actions: { Button("action.ok") {} },
            message: { Text(viewModel.errorMessage ?? "") }
        )
        .sheet(item: $paywallEntry) { entry in
            PremiumPaywallSheet(entry: entry, onClose: { paywallEntry = nil })
                .environment(appState)
        }
        .confirmationDialog("journal.share", isPresented: $isChoosingShareFormat, titleVisibility: .visible) {
            // Text summary stays free; the PDF period report is part of Premium exports.
            Button("journal.share.pdf") {
                if appState.premium.isActive {
                    queueShare(.pdf)
                } else {
                    paywallEntry = .export
                }
            }
            Button("journal.share.text") { queueShare(.text) }
            Button(
                reportIncludesMaintenance
                    ? LocalizedStringKey("journal.share.maintenance.on")
                    : LocalizedStringKey("journal.share.maintenance.off")
            ) {
                reportIncludesMaintenance.toggle()
                // The dialog closes on any tap; bring it back with the new setting.
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    isChoosingShareFormat = true
                }
            }
            Button("action.cancel", role: .cancel) {}
        }
        .sheet(item: $shareActivity) { activity in
            ShareSheet(items: activity.items)
        }
        .sheet(item: $pdfPreview) { item in
            PDFSharePreviewSheet(item: item)
        }
        .task {
            let store = Day7SurveyStore(scope: appState.persistence.scope)
            var record = store.load(now: Date())
            let due = Day7SurveyPolicy.shouldShow(record, now: Date(), premiumActive: appState.premium.isActive)
            if due {
                record = Day7SurveyPolicy.recordDisplay(record, now: Date())
                store.save(record)
            }
            showSurvey = due
        }
        }
    }

    /// Summary of the loads the current filter and search show (P0 item 5).
    /// The goal ring and the "Week N" chip appear only when that selection is the current week.
    private func weekHero(visible: [Load]) -> some View {
        let week = appState.settings.truckingWeek
        let ref = currentWeek
        let showsCurrentWeek = selectionIsCurrentWeek
        let weekLoads = visible
        let locale = AppLocale.locale
        let progress = WeeklyGoalCalculator(week: week, locale: locale).calculate(
            target: showsCurrentWeek ? appState.settings.weeklyGoal : 0,
            loads: weekLoads.map(\.summary),
            for: ref
        )
        let caption: String = {
            guard let start = week.startDate(of: ref), let end = week.endDate(of: ref) else { return progress.weekLabel }
            return JournalMonthCase.caption(start: start, end: end, calendar: week.calendar, locale: locale)
        }()
        let system = appState.settings.measurementSystem
        let rpm = progress.totalMiles > 0
            ? USMoneyFormat.rpmPerMile(progress.currentGross / progress.totalMiles, system: system)
            : "—"
        // "Est. net" for the shown period, only when it holds a fuel/expense/maintenance record.
        let estNet: Double? = {
            guard let bounds = heroBounds(visible: visible, showsCurrentWeek: showsCurrentWeek) else { return nil }
            let totals = FinanceMetrics.totals(
                appState.catalog.financeRecords(week: week),
                FinanceWindow(start: bounds.0, end: bounds.1)
            )
            return totals.hasCostRecords ? Double(totals.estOperatingNetCents) / 100 : nil
        }()
        return HomeWeekHeroCard(
            weekNumber: ref.weekNumber,
            rangeCaption: caption,
            gross: progress.currentGross,
            goal: progress.targetAmount,
            percent: progress.progressPercent,
            rpmText: rpm,
            milesText: USMoneyFormat.number(MeasurementUnits.displayDistance(progress.totalMiles, system: system)),
            measurementSystem: system,
            loadCount: progress.loadsCount,
            periodTitle: showsCurrentWeek ? nil : heroPeriodTitle,
            onSetGoal: showsCurrentWeek ? { openGoalEditor() } : nil,
            estNet: estNet
        )
    }

    private var selectionIsCurrentWeek: Bool {
        switch viewModel.filter {
        case .thisWeek:
            return true
        case .calendarWeek:
            return appState.settings.truckingWeek.week(for: viewModel.selectedDay) == currentWeek
        default:
            return false
        }
    }

    /// Contract section 2: "Last week · Dec 6 - Dec 12", "All time"; the load count is never repeated.
    private var heroPeriodTitle: String {
        let week = appState.settings.truckingWeek
        let calendar = week.calendar
        let locale = AppLocale.locale
        func caption(_ start: Date?, _ end: Date?) -> String? {
            guard let start, let end else { return nil }
            return JournalMonthCase.caption(start: start, end: end, calendar: calendar, locale: locale)
        }
        func withRange(_ title: String, _ range: String?) -> String {
            guard let range, !range.isEmpty else { return title }
            return "\(title) · \(range)"
        }
        switch viewModel.filter {
        case .all:
            return String(localized: "home.period.allTime")
        case .today:
            return String(localized: "journal.filter.today")
        case .yesterday:
            return String(localized: "journal.filter.yesterday")
        case .lastWeek:
            let ref = week.previousWeek()
            return withRange(
                String(localized: "journal.filter.lastWeek"),
                caption(week.startDate(of: ref), week.endDate(of: ref))
            )
        case .thisMonth:
            let month = viewModel.selectedMonth ?? Date()
            let name = DateUtils.string(month, format: "LLLL yyyy", locale: locale, calendar: calendar)
                .capitalized(with: locale)
            return name
        case .calendarWeek:
            let selected = week.week(for: viewModel.selectedDay)
            return caption(week.startDate(of: selected), week.endDate(of: selected))
                ?? String(localized: "journal.filter.calendarWeek")
        case .onDate:
            return DateUtils.string(viewModel.selectedDay, format: "MMM d, yyyy", locale: locale, calendar: calendar)
        case .dateRange:
            let from = DateUtils.string(viewModel.rangeStart, format: "MMM d", locale: locale, calendar: calendar)
            let to = DateUtils.string(viewModel.rangeEnd, format: "MMM d", locale: locale, calendar: calendar)
            return "\(from) – \(to)"
        case .disputes:
            return String(localized: "journal.filter.disputes")
        case .thisWeek:
            return String(localized: "journal.filter.thisWeek")
        }
    }

    /// Days the summary covers: the current week, or from the first to the last shown load.
    private func heroBounds(visible: [Load], showsCurrentWeek: Bool) -> (FinanceDate, FinanceDate)? {
        let week = appState.settings.truckingWeek
        if showsCurrentWeek {
            guard let start = week.startDate(of: currentWeek) else { return nil }
            let first = FinanceDate.of(date: start, zone: week.calendar.timeZone)
            return (first, first.adding(days: 6))
        }
        let dates = visible.map(\.date)
        guard let low = dates.min(), let high = dates.max() else { return nil }
        let zone = week.calendar.timeZone
        return (FinanceDate.of(date: low, zone: zone), FinanceDate.of(date: high, zone: zone))
    }

    /// One filter row (contract section 2): This week, Today, Last week, This month, All loads,
    /// Open disputes, then the calendar button. A chosen day, week or range shows as
    /// an extra gold chip whose x returns to This week.
    private var journalFilter: some View {
        HStack(alignment: .center, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if let custom = customFilterTitle {
                        customChip(custom)
                    }
                    dateChip("journal.filter.thisWeek", .thisWeek, id: "qa.filter.week")
                    dateChip("journal.filter.today", .today, id: "qa.filter.today")
                    dateChip("journal.filter.lastWeek", .lastWeek, id: "qa.filter.lastWeek")
                    dateChip("journal.filter.thisMonth", .thisMonth, id: "qa.filter.month")
                    dateChip("journal.filter.all", .all, id: "qa.filter.all")
                    dateChip("journal.filter.disputes", .disputes, id: "qa.filter.disputes")
                }
            }
            Button {
                isShowingCalendar = true
            } label: {
                Image(systemName: "calendar")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(Color.forestText)
                    .minimumHitTarget()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("journal.calendar.open")
            .accessibilityIdentifier("journalCalendar")
        }
    }

    private var customFilterTitle: String? {
        let calendar = appState.settings.truckingWeek.calendar
        let locale = AppLocale.locale
        switch viewModel.filter {
        case .onDate:
            return DateUtils.string(viewModel.selectedDay, format: "MMM d", locale: locale, calendar: calendar)
        case .calendarWeek:
            let week = appState.settings.truckingWeek
            let ref = week.week(for: viewModel.selectedDay)
            guard let start = week.startDate(of: ref), let end = week.endDate(of: ref) else { return nil }
            return JournalMonthCase.caption(start: start, end: end, calendar: calendar, locale: locale)
        case .dateRange:
            let from = DateUtils.string(viewModel.rangeStart, format: "MMM d", locale: locale, calendar: calendar)
            let to = DateUtils.string(viewModel.rangeEnd, format: "MMM d", locale: locale, calendar: calendar)
            return "\(from) – \(to)"
        case .yesterday:
            return String(localized: "journal.filter.yesterday")
        default:
            return nil
        }
    }

    private func customChip(_ title: String) -> some View {
        HStack(spacing: 6) {
            Text(verbatim: title)
            Button {
                viewModel.filter = .thisWeek
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .minimumHitTarget()
            }
            .accessibilityLabel("journal.filter.clearCustom")
            .accessibilityIdentifier("qa.filter.custom.clear")
        }
        .font(.appCaptionMedium)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .foregroundStyle(Color.forestOnPrimary)
        .background(Color.forestPrimary, in: Capsule())
        .accessibilityIdentifier("qa.filter.custom")
    }


    private func dateChip(
        _ key: LocalizedStringKey,
        _ filter: JournalViewModel.Filter,
        id: String
    ) -> some View {
        let selected = viewModel.filter == filter
        return Button {
            viewModel.filter = filter
            if filter == .today { viewModel.selectedDay = Date() }
        } label: {
            Text(key)
                .font(.appCaptionMedium)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .foregroundStyle(selected ? Color.forestOnPrimary : Color.forestText)
                .background(
                    selected ? AnyShapeStyle(Color.forestPrimary) : AnyShapeStyle(Color.forestSurfaceMuted),
                    in: Capsule()
                )
        }
        .buttonStyle(.cabinPress)
        .accessibilityIdentifier(id)
        .animation(reduceMotion ? nil : CabinMotionStyle.pillSpring, value: selected)
    }

    private var journalSearch: some View {
        @Bindable var model = viewModel
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.forestTextSecondary)
            TextField("journal.search.prompt", text: $model.searchText)
                .font(.appBody)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("qa.journal.query")
            if !model.searchText.isEmpty {
                Button {
                    model.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.forestTextSecondary)
                        .minimumHitTarget()
                }
                .accessibilityLabel("action.clear")
            }
            Button("action.cancel") {
                model.searchText = ""
                isSearching = false
            }
            .font(.appCaptionMedium)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.forestSurfaceMuted, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var compactToggle: some View {
        Toggle(isOn: $compactCardsPreferred) {
            Label("home.compact.toggle", systemImage: "rectangle.compress.vertical")
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestText)
        }
        .tint(Color.forestPrimary)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: compactCardsPreferred)
        .accessibilityIdentifier("qa.journal.compactToggle")
    }

    private var emptyState: some View {
        JournalWelcomeCard(onAdd: { isAddingLoad = true })
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var noResultsState: some View {
        let searching = !viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return JournalNoResultsCard(
            isSearch: searching,
            periodName: emptyPeriodName,
            onClearSearch: {
                viewModel.searchText = ""
                isSearching = false
            },
            onShowThisWeek: resetSearchAndFilter,
            onAdd: { isAddingLoad = true }
        )
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// Period name for "No loads in ..." (the filter's own name).
    private var emptyPeriodName: String {
        if selectionIsCurrentWeek { return String(localized: "journal.filter.thisWeek") }
        return heroPeriodTitle
    }

    /// Android C9 parity: an empty filtered list offers one tap back to every load.
    private func resetSearchAndFilter() {
        viewModel.searchText = ""
        viewModel.filter = .thisWeek
        isSearching = false
    }

        private func revealSharedLoad(using proxy: ScrollViewProxy) {
        guard let id = appState.highlightedLoadIDs.first else { return }
        isSearching = false
        viewModel.searchText = ""
        viewModel.filter = .all
        selectedLoadID = id
        withAnimation {
            proxy.scrollTo(id, anchor: .center)
        }
    }

    /// One journal card. Kept out of the list builder so the type checker stays fast.
    private func journalLoadRow(_ load: Load, index: Int) -> some View {
        loadLink(load)
            .id(load.id)
            .cabinStagger(index: index, id: load.id)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) {
                    FeedbackManager.play(.swipeAction)
                    requestDelete(load)
                } label: {
                    Label("action.delete", systemImage: "trash")
                }
            }
    }

    private func loadLink(_ load: Load) -> some View {
        let card = JournalLoadCard(
            load: load,
            thresholds: appState.settings.rpmThresholds,
            onCamera: { cameraLoad = load },
            onScan: { scannerLoad = load },
            compact: usesCompactCards
        )
        return Group {
            if showsSplit || showsInlineSplit {
                Button { selectedLoadID = load.id } label: { card }
                    .overlay {
                        // The load open in the detail pane gets a gold frame.
                        if selectedLoadID == load.id {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(Color.brandGold, lineWidth: 1.5)
                        }
                    }
                    .accessibilityAddTraits(selectedLoadID == load.id ? .isSelected : [])
            } else {
                // Button, not NavigationLink: List draws its own disclosure chevron next to a link,
                // which doubled the chevron already drawn inside the card.
                Button { openedLoad = load } label: { card }
            }
        }
        .buttonStyle(.cabinPress)
    }

    /// Lets the action sheet finish dismissing before the system share sheet is presented.
    private func queueShare(_ format: PeriodReportShare.Format) {
        Task { @MainActor in
            await presentShare(format)
        }
    }

    private func presentShare(_ format: PeriodReportShare.Format) async {
        guard !isPreparingReport else { return }
        isPreparingReport = true
        defer { isPreparingReport = false }
        let settings = appState.settings
        let week = settings.truckingWeek
        let now = Date()
        let scope = PeriodReportBuilder.scope(
            home: PeriodReportShare.homePeriod(for: viewModel.filter),
            selectedDay: viewModel.selectedDay,
            // A month picked in the month picker shares that month, not the current one.
            now: viewModel.filter == .thisMonth ? (viewModel.selectedMonth ?? now) : now,
            week: week
        )
        let request = PeriodReportShare.request(
            scope: scope,
            loads: loads,
            diesel: appState.catalog.diesel,
            expenses: appState.catalog.expenses,
            maintenance: appState.catalog.maintenanceArchive,
            includeMaintenance: reportIncludesMaintenance,
            driverName: appState.catalog.profile?.name ?? "",
            weeklyGoal: settings.weeklyGoal,
            languageCode: AppLocale.resolvedCode(for: settings.language),
            measurementSystem: settings.measurementSystem,
            week: week,
            generatedAt: now
        )
        let prepared = await Task.detached(priority: .userInitiated) {
            PeriodReportShare.prepare(request, format: format)
        }.value
        do {
            if let preview = try PeriodReportShare.previewItem(for: prepared) {
                pdfPreview = preview
            } else {
                shareActivity = try PeriodReportShare.activity(for: prepared)
            }
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    /// Plain loads disappear with an Undo banner; loads with photos, scans or an active dispute ask first.
    private func requestDelete(_ load: Load) {
        let hasAttachments = !(load.photos ?? []).isEmpty || !(load.scans ?? []).isEmpty
        if hasAttachments || load.isActiveDispute {
            viewModel.loadPendingDeletion = load
        } else {
            commitUndoDelete()
            undoLoad = load
            undoTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                commitUndoDelete()
            }
        }
    }

    /// Deletes the load waiting in the Undo banner, if any.
    private func commitUndoDelete() {
        undoTask?.cancel()
        undoTask = nil
        guard let load = undoLoad else { return }
        undoLoad = nil
        performDelete(load)
    }

    private func deletePending() {
        guard let load = viewModel.loadPendingDeletion else { return }
        viewModel.loadPendingDeletion = nil
        performDelete(load)
    }

    private func performDelete(_ load: Load) {
        let database = appState.persistence.database
        let store = MediaStore(scope: appState.persistence.scope)
        Task {
            do {
                _ = try await Task.detached(priority: .userInitiated) {
                    let removed = try database.delete(load)
                    for photo in removed.photos {
                        store.delete(fileName: photo.fileName, filePath: photo.filePath, kind: .photo)
                    }
                    for scan in removed.scans {
                        store.delete(fileName: scan.fileName, filePath: scan.filePath, kind: .scan)
                    }
                }.value
                PickupAlarmCenter.cancel(loadID: load.id)
                appState.reloadJournal([.loads, .photos, .scans])
            } catch {
                deleteFailedLoad = load
            }
        }
    }
}

#if DEBUG
#Preview {
    PreviewHost {
        NavigationStack {
            JournalView()
        }
    }
}
#endif
