import SwiftUI

/// Home screen: week card, then every trip, newest week first.
struct JournalView: View {

    @Environment(AppState.self) private var appState

    private var loads: [Load] { appState.catalog.loads }

    @State private var viewModel = JournalViewModel()
    @State private var isAddingLoad = false
    @State private var isSearching = false
    @State private var tool: JournalTool?
    @State private var cameraLoad: Load?
    @State private var scannerLoad: Load?
    @State private var syncNotice: String?
    @State private var paywallEntry: PaywallEntry?
    @State private var showSurvey = false
    @State private var isChoosingShareFormat = false
    /// Period report "Include maintenance" toggle. ON by default.
    @AppStorage("periodReport.includeMaintenance") private var reportIncludesMaintenance = true
    @State private var isShowingCalendar = false
    @State private var isShowingMonthPicker = false
    @State private var shareActivity: PeriodReportActivity?
    /// Shown while the period report is built, so a slow PDF doesn't look like a dead tap (Android C8).
    @State private var isPreparingReport = false
    /// iPad split view. The phone list uses `NavigationLink` instead.
    @State private var selectedLoadID: UUID?
    /// Phone: the load opened from a card button (a Button keeps the list from adding a second chevron).
    @State private var openedLoad: Load?
    @State private var isShowingPrivacy = false
    @AppStorage("checklistDismissed") private var checklistDismissed = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.suppressesJournalSplit) private var suppressesJournalSplit

    private var showsSplit: Bool { horizontalSizeClass == .regular && !suppressesJournalSplit }
    /// iPad sidebar: list and load side by side in the sidebar's detail column (no nested split).
    private var showsInlineSplit: Bool { horizontalSizeClass == .regular && suppressesJournalSplit }

    private var selectedLoad: Load? {
        guard let selectedLoadID else { return nil }
        return loads.first(where: { $0.id == selectedLoadID })
    }

    private var sections: [JournalSection] {
        viewModel.sections(from: loads, week: appState.settings.truckingWeek, locale: AppLocale.locale)
    }

    private var currentWeek: WeekRef {
        appState.settings.truckingWeek.currentWeek()
    }

    var body: some View {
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
                    isSearching.toggle()
                    if !isSearching { viewModel.searchText = "" }
                },
                onShare: { isChoosingShareFormat = true },
                onTool: { tool = $0 },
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

    private var journalList: some View {
        let grouped = sections
        @Bindable var model = viewModel

        return ScrollViewReader { proxy in
        List {
            homeTopSection(grouped: grouped)

            if loads.isEmpty && !checklistDismissed {
                ActivationChecklistCard(
                    profileComplete: !(appState.catalog.profile?.name ?? "").trimmingCharacters(in: .whitespaces).isEmpty,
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

            if isSearching {
                journalSearch
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            journalFilter
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

            ForEach(grouped) { section in
                Section {
                    ForEach(section.loads) { load in
                        loadLink(load)
                        .id(load.id)
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                FeedbackManager.play(.swipeAction)
                                viewModel.loadPendingDeletion = load
                            } label: {
                                Label("action.delete", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    if section.week != currentWeek {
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
        .listStyle(.plain)
        .scrollDismissesKeyboard(.interactively)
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
        .refreshable {
            syncNotice = await appState.telegram.pullToRefresh()
        }
        .overlay(alignment: .bottom) {
            if let syncNotice {
                Text(syncNotice)
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.heroText)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.forestPrimary, in: Capsule())
                    .padding(.bottom, 12)
                    .task(id: syncNotice) {
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        self.syncNotice = nil
                    }
            }
        }
        // Inline iPad split: the bar carries the selected load's title and edit/delete menu.
        .navigationTitle(showsInlineSplit ? (selectedLoad?.tripId ?? "") : "")
        .toolbar(showsInlineSplit && selectedLoad != nil ? .automatic : .hidden, for: .navigationBar)
        .onAppear {
            revealSharedLoad(using: proxy)
        }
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
                JournalAddLoadButton { isAddingLoad = true }
                    .padding(.trailing, 20)
                    .padding(.bottom, 16)
            }
        }
        .navigationDestination(item: $tool) { tool in
            JournalToolScreen(tool: tool)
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
                }
            )
        }
        .sheet(isPresented: $isShowingMonthPicker) {
            let week = appState.settings.truckingWeek
            MonthWeekPickerSheet(
                week: week,
                availableYears: journalYears,
                initialMonth: viewModel.selectedMonth ?? Date(),
                selectedWeek: viewModel.filter == .calendarWeek ? week.week(for: viewModel.selectedDay) : nil,
                onSelectMonth: { month in
                    viewModel.selectedMonth = month
                    viewModel.filter = .thisMonth
                },
                onSelectWeek: { ref in
                    viewModel.selectedDay = week.startDate(of: ref) ?? viewModel.selectedDay
                    viewModel.filter = .calendarWeek
                }
            )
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
        case .unfinished:
            return String(localized: "journal.filter.unfinished")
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

    private var journalFilter: some View {
        @Bindable var model = viewModel
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Picker("journal.filter", selection: $model.filter) {
                    ForEach(JournalViewModel.Filter.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.menu)
                .font(.appCaptionMedium)
                .accessibilityIdentifier("qa.journal.filterMenu")
                Spacer(minLength: 8)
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
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    dateChip("journal.filter.all", .all, id: "qa.filter.all")
                    dateChip("journal.filter.today", .today, id: "qa.filter.today")
                    dateChip("journal.filter.thisWeek", .thisWeek, id: "qa.filter.week")
                    dateChip("journal.filter.onDate", .onDate, id: "qa.filter.date")
                    dateChip("journal.filter.range", .dateRange, id: "qa.filter.range")
                    monthChip
                }
            }
            if model.filter == .onDate || model.filter == .calendarWeek {
                DatePicker("journal.filter.pickDate", selection: $model.selectedDay, displayedComponents: .date)
            }
            if model.filter == .dateRange {
                DatePicker("journal.filter.from", selection: $model.rangeStart, displayedComponents: .date)
                DatePicker("journal.filter.to", selection: $model.rangeEnd, in: model.rangeStart..., displayedComponents: .date)
            }
        }
    }

    /// Opens the month / week-of-month picker; shows the chosen month while it is active.
    private var monthChip: some View {
        let active = viewModel.filter == .thisMonth && viewModel.selectedMonth != nil
        let title: String = {
            guard active, let month = viewModel.selectedMonth else {
                return String(localized: "journal.monthPicker.chip")
            }
            let calendar = appState.settings.truckingWeek.calendar
            return DateUtils.string(month, format: "LLLL yyyy", locale: AppLocale.locale, calendar: calendar)
                .capitalized(with: AppLocale.locale)
        }()
        return Button {
            isShowingMonthPicker = true
        } label: {
            Text(verbatim: title)
                .font(.appCaptionMedium)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .foregroundStyle(active ? Color.forestOnPrimary : Color.forestText)
                .background(
                    active ? AnyShapeStyle(Color.forestPrimary) : AnyShapeStyle(Color.forestSurfaceMuted),
                    in: Capsule()
                )
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier("journalMonthPicker")
    }

    private var journalYears: [Int] {
        Array(Set(loads.map(\.year))).sorted()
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
        .buttonStyle(.borderless)
        .accessibilityIdentifier(id)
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

    private var emptyState: some View {
        JournalWelcomeCard(onAdd: { isAddingLoad = true })
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var noResultsState: some View {
        EmptyStateView(
            systemImage: "magnifyingglass",
            title: "journal.noResults.title",
            message: "journal.noResults.message",
            actionTitle: "journal.noResults.reset",
            action: resetSearchAndFilter,
            actionIdentifier: "journal.noResults.reset"
        )
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// Android C9 parity: an empty filtered list offers one tap back to every load.
    private func resetSearchAndFilter() {
        viewModel.searchText = ""
        viewModel.filter = .all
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

    private func loadLink(_ load: Load) -> some View {
        let card = JournalLoadCard(
            load: load,
            thresholds: appState.settings.rpmThresholds,
            onCamera: { cameraLoad = load },
            onScan: { scannerLoad = load }
        )
        return Group {
            if showsSplit || showsInlineSplit {
                Button { selectedLoadID = load.id } label: { card }
            } else {
                // Button, not NavigationLink: List draws its own disclosure chevron next to a link,
                // which doubled the chevron already drawn inside the card.
                Button { openedLoad = load } label: { card }
            }
        }
        .buttonStyle(.plain)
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
            shareActivity = try PeriodReportShare.activity(for: prepared)
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }

    private func deletePending() {
        guard let load = viewModel.loadPendingDeletion else { return }
        viewModel.loadPendingDeletion = nil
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
                viewModel.errorMessage = error.localizedDescription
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
