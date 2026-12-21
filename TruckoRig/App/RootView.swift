import SwiftUI

/// Chooses between the phone tab bar and the iPad sidebar.
struct RootView: View {

    @Environment(AppState.self) private var appState
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var lockWindow = AppLockWindow()
    /// Profile → Settings path, kept above the language `.id` so reloads inside the tabs cannot reset it.
    @State private var profilePath: [ProfileRoute] = []

    var body: some View {
        journalOrStartupFailure
            .cabinSheetDepth()
            .overlay {
                if let win = appState.cabinWin, !UITestLaunch.isEnabled {
                    CabinCelebrationOverlay(win: win) {
                        appState.cabinWin = nil
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                // The full-screen failure carries the ephemeral actions; the banner keeps the key-loss note.
                StoreStatusBanner(
                    isEphemeral: false,
                    recoveredFromKeyLoss: appState.persistence.recoveredFromKeyLoss,
                    onRetry: { appState.retryJournal() },
                    onRecover: { appState.recoverCorruptJournal() }
                )
            }
            .id(appState.settings.language)
            .alert(
                "error.title",
                isPresented: Binding(
                    get: { appState.shareImportFailure != nil },
                    set: { if !$0 { appState.shareImportFailure = nil } }
                )
            ) {
                Button("action.ok") { appState.shareImportFailure = nil }
            } message: {
                Text(appState.shareImportFailure ?? "")
            }
            .onChange(of: lockCoverShown, initial: true) { _, shown in
                lockWindow.update(shown: shown) {
                    AnyView(
                        AppLockCover()
                            .environment(appState)
                            .environment(\.locale, AppLocale.locale)
                            .modifier(AppCabinTheme(
                                mode: appState.settings.themeMode,
                                oledDark: appState.settings.oledDark,
                                reduceMotion: appState.settings.reduceMotion
                            ))
                    )
                }
            }
            .onOpenURL { url in
                appState.openWhenOnboarded(url)
            }
            .onChange(of: appState.settings.onboardingComplete) { _, complete in
                guard complete else { return }
                appState.releaseDeferredInbound()
                if let route = QuickActionInbox.shared.pending {
                    QuickActionInbox.shared.pending = nil
                    appState.open(WidgetDeepLink.url(for: route))
                }
            }
            .sheet(item: Binding(
                get: { appState.pendingOpenedFile },
                set: { opened in
                    if opened == nil {
                        let keepGoing = appState.pendingTypePicker != nil
                            || appState.pendingRoute != nil
                            || appState.pendingSmartImportPaywall
                        if keepGoing {
                            appState.pendingOpenedFile = nil
                        } else {
                            appState.discardOpenedDocument()
                        }
                    }
                }
            )) { file in
                DocumentPreviewScreen(
                    file: file,
                    remainingFree: SmartImportCoordinator.remainingFreeFills(appState),
                    onAutoFill: { appState.autoFillOpenedDocument(file) },
                    onCancel: { appState.discardOpenedDocument() },
                    onSaveToOther: { SmartImportCoordinator.saveToOther(file, into: appState) },
                    onChangeCategory: { appState.pendingTypePicker = file }
                )
                .environment(appState)
            }
            .sheet(item: Binding(
                get: { appState.pendingTypePicker },
                set: { opened in
                    if opened == nil { appState.pendingTypePicker = nil }
                }
            )) { file in
                InboundTypePicker(
                    fileName: file.fileName,
                    format: file.format,
                    suggested: file.suggested,
                    looksLike: file.suggested
                ) { kind in
                    appState.fileOpenedDocument(file, as: kind)
                }
            }
            .sheet(isPresented: Binding(
                get: { appState.pendingSmartImportPaywall },
                set: { appState.pendingSmartImportPaywall = $0 }
            )) {
                PremiumPaywallSheet(entry: .smartFileImport) {
                    appState.pendingSmartImportPaywall = false
                    if appState.premium.isActive {
                        appState.resumeSmartImportAfterPremium()
                    }
                }
                .environment(appState)
            }
            .sheet(item: Binding(
                get: { appState.pendingRoute },
                set: { appState.pendingRoute = $0 }
            )) { route in
                InboundRouteScreen(route: route)
                    .environment(appState)
            }
            .alert("share.unsupported.title", isPresented: Binding(
                get: { appState.showUnsupportedFile },
                set: { appState.showUnsupportedFile = $0 }
            )) {
                Button("action.ok", role: .cancel) {}
            } message: {
                Text("share.unsupported.body")
            }
            .onChange(of: QuickActionInbox.shared.pending, initial: true) { _, route in
                guard let route, appState.settings.onboardingComplete else { return }
                QuickActionInbox.shared.pending = nil
                appState.open(WidgetDeepLink.url(for: route))
            }
            .onChange(of: appState.settings.language, initial: true) { _, _ in
                QuickActions.install()
            }
            .onChange(of: appState.settings.language) { _, _ in
                WidgetBridge.publishWeek(
                    loads: appState.catalog.loads,
                    finance: appState.catalog.financeRecords(week: appState.settings.truckingWeek),
                    settings: appState.settings,
                    premium: appState.premium.isActive
                )
            }
            .onChange(of: appState.settings.weekStart) { _, _ in
                WidgetBridge.publishWeek(
                    loads: appState.catalog.loads,
                    finance: appState.catalog.financeRecords(week: appState.settings.truckingWeek),
                    settings: appState.settings,
                    premium: appState.premium.isActive
                )
            }
            .onAppear {
                appState.telegram.noteDriverPresence(scenePhase == .active)
            }
            .onChange(of: scenePhase) { _, phase in
                appState.telegram.noteDriverPresence(phase == .active)
                if phase == .active {
                    appState.lock.lockIfGraceExpired(enabled: appState.settings.appLockEnabled)
                    appState.importSharedLoads()
                    appState.scheduleReminders()
                    TelegramBackgroundRegistrar.submit()
                    ICloudBackgroundRegistrar.submit()
                    appState.icloud.start()
                    Task { await appState.premium.refreshIfStale() }
                } else if phase == .background {
                    if appState.settings.appLockEnabled, !AppLock.isAvailable {
                        appState.settings.appLockEnabled = false
                        appState.lock.clear()
                    } else {
                        appState.lock.noteBackground(enabled: appState.settings.appLockEnabled)
                    }
                    TelegramBackgroundRegistrar.submit()
                    ICloudBackgroundRegistrar.submit()
                    appState.icloud.syncOnBackground()
                }
            }
    }

    /// Locked, or the lock is on and the app is leaving the screen (hides data in the app switcher).
    private var lockCoverShown: Bool {
        guard appState.settings.appLockEnabled else { return appState.lock.isLocked }
        return appState.lock.isLocked || (scenePhase != .active && !appState.lock.isAuthenticating)
    }

    /// Tabs, onboarding and covers. A new language replaces this whole tree once.
    private var screens: some View {
        Group {
            if !appState.settings.onboardingComplete {
                OnboardingView()
            } else if horizontalSizeClass == .regular {
                SidebarView(profilePath: $profilePath)
            } else {
                MainTabView(profilePath: $profilePath)
            }
        }
        .modifier(WidgetRouteCover(route: presentation))
    }

    private var presentation: Binding<WidgetPresentation?> {
        Binding(
            get: { appState.pendingPresentation },
            set: { appState.pendingPresentation = $0 }
        )
    }
}

/// Says so, on every screen, when the journal is not being saved or an unreadable one was set aside.
struct StoreStatusBanner: View {
    let isEphemeral: Bool
    let recoveredFromKeyLoss: Bool
    var onRetry: () -> Void = {}
    var onRecover: () -> Void = {}

    @State private var confirmRecover = false

    var body: some View {
        if isEphemeral {
            VStack(alignment: .leading, spacing: 8) {
                banner("error.store.ephemeral", systemImage: "exclamationmark.triangle.fill")
                HStack(spacing: 12) {
                    Button("error.store.retry", action: onRetry)
                    Button("error.store.recover") { confirmRecover = true }
                }
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestText)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            .background(Color.forestWarning.opacity(0.22))
            .confirmationDialog(
                "error.store.recover.title",
                isPresented: $confirmRecover,
                titleVisibility: .visible
            ) {
                Button("error.store.recover", role: .destructive, action: onRecover)
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("error.store.recover.message")
            }
        } else if recoveredFromKeyLoss {
            banner("error.store.recovered", systemImage: "icloud.and.arrow.down")
        }
    }

    private func banner(_ key: LocalizedStringKey, systemImage: String) -> some View {
        Label(key, systemImage: systemImage)
            .font(.appCaption)
            .foregroundStyle(Color.forestText)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.forestWarning.opacity(0.22))
            .accessibilityElement(children: .combine)
    }
}

/// What a `truckorig://` link presents on top of the tabs.
enum WidgetPresentation: String, Identifiable {
    case camera
    case scanner
    case addDiesel
    case addLoad
    case addPaycheck
    case analytics
    /// A ТО alert: the maintenance screen, with the "Done" form when the alert's Done was tapped.
    case maintenance

    var id: String { rawValue }
}

/// Phone keeps a full-screen cover. iPad presents the same route as a sheet.
private struct WidgetRouteCover: ViewModifier {
    @Environment(\.horizontalSizeClass) private var size
    @Environment(AppState.self) private var appState
    var route: Binding<WidgetPresentation?>

    func body(content: Content) -> some View {
        if size == .regular {
            content.sheet(item: route) { route in
                WidgetPresentationCover(route: route)
                    .environment(appState)
                    .presentationDragIndicator(.visible)
            }
        } else {
            content.fullScreenCover(item: route) { route in
                WidgetPresentationCover(route: route)
                    .environment(appState)
            }
        }
    }
}

private struct WidgetPresentationCover: View {
    let route: WidgetPresentation

    var body: some View {
        switch route {
        case .camera:
            NavigationStack {
                AttachLoadPickView(mode: .camera)
            }
        case .scanner:
            NavigationStack {
                AttachLoadPickView(mode: .scanner)
            }
        case .addDiesel:
            DieselEditorView(fill: nil)
        case .addLoad:
            AddLoadView()
        case .addPaycheck:
            PaycheckEditorView(paycheck: nil)
        case .analytics:
            AnalyticsView()
        case .maintenance:
            NavigationStack {
                MaintenanceListView(showsClose: true)
            }
        }
    }
}

/// Phone layout: three tabs, everything else pushed or presented from them.
struct MainTabView: View {

    @Environment(AppState.self) private var appState
    @Binding var profilePath: [ProfileRoute]

    var body: some View {
        @Bindable var state = appState

        TabView(selection: $state.selectedTab) {
            ForEach(MainTab.allCases) { tab in
                Group {
                    if tab == .profile {
                        NavigationStack(path: $profilePath) {
                            destination(for: tab)
                                .profileRouteDestinations()
                        }
                    } else {
                        NavigationStack {
                            destination(for: tab)
                        }
                    }
                }
                .tabItem {
                    Label(tab.title, systemImage: tab.systemImage)
                        .accessibilityIdentifier(tab.uiTestID)
                }
                .tag(tab)
            }
        }
        .onChange(of: appState.selectedTab) { _, _ in
            FeedbackManager.play(.navSelect)
        }
    }

    @ViewBuilder
    private func destination(for tab: MainTab) -> some View {
        switch tab {
        case .journal: JournalView()
        case .goal: WeeklyGoalView()
        case .profile: ProfileView()
        }
    }
}

/// iPad and landscape layout: the same destinations, plus the secondary screens that are
/// navigation pushes on a phone.
struct SidebarView: View {

    @Environment(AppState.self) private var appState
    @Binding var profilePath: [ProfileRoute]
    @State private var selection: SidebarItem? = .journal

    enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
        case journal, goal, analytics, paycheck, diesel, expenses, tax, map,
             camera, scanner, gallery, maintenance, profile, settings, feedback, about

        var id: Self { self }

        /// Sidebar groups, matching the Android tablet sidebar sections.
        enum Group: CaseIterable, Identifiable {
            case main, finance, tools, app

            var id: Self { self }

            var title: LocalizedStringKey {
                switch self {
                case .main: return "screen.sidebar.main"
                case .finance: return "screen.sidebar.finance"
                case .tools: return "screen.sidebar.tools"
                case .app: return "screen.sidebar.app"
                }
            }

            var items: [SidebarItem] {
                SidebarItem.allCases.filter { $0.group == self }
            }
        }

        var group: Group {
            switch self {
            case .journal, .goal, .analytics, .map: return .main
            case .paycheck, .diesel, .expenses, .tax: return .finance
            case .camera, .scanner, .gallery, .maintenance: return .tools
            case .profile, .settings, .feedback, .about: return .app
            }
        }

        var title: LocalizedStringKey {
            switch self {
            case .journal: return "tab.journal"
            case .goal: return "tab.goal"
            case .analytics: return "screen.analytics"
            case .paycheck: return "screen.paycheck"
            case .diesel: return "screen.diesel"
            case .expenses: return "screen.expenses"
            case .tax: return "screen.tax"
            case .maintenance: return "screen.maintenance"
            case .map: return "screen.map"
            case .camera: return "camera.title"
            case .scanner: return "scanner.title"
            case .gallery: return "screen.gallery"
            case .profile: return "tab.profile"
            case .settings: return "screen.settings"
            case .feedback: return "improve.title"
            case .about: return "screen.about"
            }
        }

        var systemImage: String {
            switch self {
            case .journal: return "list.bullet.rectangle"
            case .goal: return "target"
            case .analytics: return "chart.bar"
            case .paycheck: return "dollarsign.circle"
            case .diesel: return "fuelpump"
            case .expenses: return "receipt"
            case .tax: return "percent"
            case .maintenance: return "wrench.and.screwdriver"
            case .map: return "map"
            case .camera: return "camera"
            case .scanner: return "doc.viewfinder"
            case .gallery: return "photo.on.rectangle"
            case .profile: return "person.crop.circle"
            case .settings: return "gearshape"
            case .feedback: return "envelope"
            case .about: return "info.circle"
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(SidebarItem.Group.allCases) { group in
                    Section(group.title) {
                        ForEach(group.items) { item in
                            Label(item.title, systemImage: item.systemImage)
                                .tag(item)
                        }
                    }
                }
            }
            .navigationTitle("app.name")
            .listStyle(.sidebar)
            .onChange(of: appState.highlightedLoadIDs) { _, ids in
                if !ids.isEmpty { selection = .journal }
            }
            .onChange(of: selection) { _, _ in
                FeedbackManager.play(.navSelect)
            }
        } detail: {
            NavigationStack(path: $profilePath) {
                destination(for: selection ?? .journal)
                    .modifier(SidebarReadable(item: selection ?? .journal))
                    .profileRouteDestinations()
            }
            .environment(\.suppressesJournalSplit, true)
        }
    }

    @ViewBuilder
    private func destination(for item: SidebarItem) -> some View {
        switch item {
        case .journal: JournalView()
        case .goal: WeeklyGoalView()
        case .analytics: AnalyticsView(showsBackButton: false)
        case .paycheck: PaycheckListView()
        case .diesel: DieselListView()
        case .expenses: MiscExpenseListView()
        case .tax: TaxTrackerView()
        case .maintenance: MaintenanceListView()
        case .map: MapScreen()
        case .camera: AttachLoadPickView(mode: .camera)
        case .scanner: AttachLoadPickView(mode: .scanner)
        case .gallery: GalleryView()
        case .profile: ProfileView()
        case .settings: SettingsView()
        case .feedback: ImprovementFeedbackView()
        case .about: AboutView()
        }
    }
}

/// Forms stay a readable column. Maps, the journal, gallery and charts use the detail width.
private struct SidebarReadable: ViewModifier {
    var item: SidebarView.SidebarItem

    func body(content: Content) -> some View {
        switch item {
        case .journal, .analytics, .diesel, .maintenance, .map, .gallery:
            content
        case .goal:
            // Two-column dashboard: wider than a form, still capped on a 13-inch iPad.
            content.padReadable(maxWidth: PadLayout.dashboardMaxWidth)
        case .paycheck, .expenses, .tax, .profile, .settings, .about,
             .camera, .scanner, .feedback:
            content.padReadable()
        }
    }
}

extension View {
    /// Profile pushes Settings by value. Registered on the stack's root so a reload of the journal
    /// (e.g. after changing the week start) cannot drop the destination and pop Settings back to Profile.
    func profileRouteDestinations() -> some View {
        navigationDestination(for: ProfileRoute.self) { route in
            switch route {
            case .settings: SettingsView()
            case .backup: SettingsBackupPage()
            }
        }
    }
}

extension RootView {
    /// A journal that failed to open runs in memory only. Like Android DatabaseStartupFailed, the
    /// driver gets a full screen with Try again / Recover instead of an empty journal that silently
    /// drops everything entered (GB-138 3.4).
    @ViewBuilder
    var journalOrStartupFailure: some View {
        if appState.persistence.isEphemeral {
            JournalStartupFailedView(
                onRetry: { appState.retryJournal() },
                onRecover: { appState.recoverCorruptJournal() }
            )
        } else {
            screens
        }
    }
}

/// Full-screen journal failure: what happened, that nothing was deleted, Try again and Recover.
struct JournalStartupFailedView: View {
    var onRetry: () -> Void
    var onRecover: () -> Void
    @State private var confirmRecover = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.standard) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Color.forestWarning)
                    .accessibilityHidden(true)
                Text("error.store.failedTitle")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                    .fixedSize(horizontal: false, vertical: true)
                Text("error.store.ephemeral")
                    .font(.appBody)
                    .foregroundStyle(Color.forestTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("error.store.retry", action: onRetry)
                    .buttonStyle(GoldButtonStyle())
                    .accessibilityIdentifier("qa.store.retry")
                Button {
                    confirmRecover = true
                } label: {
                    Text("error.store.recover")
                        .font(.appBodyMedium)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .foregroundStyle(Color.forestText)
                .overlay(
                    RoundedRectangle(cornerRadius: Spacing.controlRadius, style: .continuous)
                        .strokeBorder(Color.forestSeparator, lineWidth: 1)
                )
                .accessibilityIdentifier("qa.store.recover")
            }
            .padding(Spacing.section)
            .padReadable(maxWidth: 560)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .forestBackground()
        .confirmationDialog(
            "error.store.recover.title",
            isPresented: $confirmRecover,
            titleVisibility: .visible
        ) {
            Button("error.store.recover", role: .destructive, action: onRecover)
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("error.store.recover.message")
        }
    }
}
