import Charts
import SwiftUI

/// «Мои цифры» / My numbers: Est. Operating Net hero, KPIs, paychecks, the Gross | Net chart with
/// a tap-through to loads, best routes and weekdays. All figures come from `FinanceMetrics`.
struct AnalyticsView: View {

    var showsBackButton: Bool = true

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var contentWidth: CGFloat = 0

    @State private var viewModel = AnalyticsViewModel()
    @State private var isSharing = false
    @State private var givenName = ""
    @State private var familyName = ""
    @State private var shareItem: AnalyticsShareFile?
    @State private var pdfPreview: PDFPreviewItem?
    @State private var shareFailed = false
    @State private var isExporting = false
    @State private var chartMode: MyNumbersChartMode = .gross
    @State private var routeSort: MyNumbersRouteSort = .perMile
    @State private var weekdayMode: MyNumbersWeekdayMode = .average
    @State private var drill: MyNumbersBucketLoads?
    @State private var showsPaychecks = false
    @State private var showsHowItWorks = false
    @State private var addingLoad = false
    @State private var addingFuel = false

    private var today: FinanceDate { FinanceDate.of(date: Date()) }
    private var trucking: TruckingWeek { appState.settings.truckingWeek }
    private var system: MeasurementSystem { appState.settings.measurementSystem }
    private var records: FinanceRecords { appState.catalog.financeRecords(week: trucking) }

    private var page: MyNumbersPage {
        viewModel.page(records, weekStart: appState.settings.weekStart.financeWeekStart)
    }

    /// Loads whose business date (delivery, else load date) falls in `window`.
    private func loads(in window: FinanceWindow) -> [Load] {
        appState.catalog.loads
            .filter { window.contains(FinanceRecordsBuilder.financeLoad($0).businessDate) }
            .sorted { $0.date > $1.date }
    }

    var body: some View {
        content(page)
    }

    private func content(_ page: MyNumbersPage) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(page)
                if !page.hasAnyData {
                    MyNumbersEmptyCard(onAddLoad: { addingLoad = true }, onAddFuel: { addingFuel = true })
                } else {
                    MyNumbersHeroCard(page: page, system: system)
                        .cabinStagger(index: 0, id: "hero")
                    MyNumbersKpiGrid(page: page, system: system)
                        .cabinStagger(index: 1, id: "kpi")
                    if horizontalSizeClass == .regular && contentWidth >= PadLayout.twoColumnMinWidth {
                        LazyVGrid(
                            columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)],
                            spacing: 16
                        ) {
                            cards(page)
                        }
                    } else {
                        cards(page)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .padReadable(maxWidth: PadLayout.dashboardMaxWidth)
        }
        .readsContainerWidth($contentWidth)
        .forestBackground()
        .cabinEntranceScope()
        .premiumGated("premium.locked.analytics", entry: .analytics, blurred: true)
        .onAppear {
            let parts = appState.catalog.profile?.givenAndFamilyName
            if givenName.isEmpty { givenName = parts?.given ?? "" }
            if familyName.isEmpty { familyName = parts?.family ?? "" }
        }
        .overlay {
            if isExporting { LoadingOverlay() }
        }
        .sheet(isPresented: $isSharing) { shareSheet }
        .sheet(item: $shareItem) { item in ShareSheet(items: [item.url]) }
        .sheet(item: $pdfPreview) { item in PDFSharePreviewSheet(item: item) }
        .sheet(item: $drill) { drill in MyNumbersBucketSheet(drill: drill) }
        .sheet(isPresented: $showsPaychecks) {
            NavigationStack {
                PaycheckListView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("action.done") { showsPaychecks = false }
                        }
                    }
            }
        }
        .sheet(isPresented: $showsHowItWorks) { howItWorks }
        .sheet(isPresented: $addingLoad) { AddLoadView() }
        .sheet(isPresented: $addingFuel) { DieselEditorView(fill: nil) }
        .alert(
            "error.title",
            isPresented: $shareFailed,
            actions: { Button("action.ok") {} },
            message: { Text("analytics.share.failed") }
        )
        .navigationBarBackButtonHidden(true)
        // As a sidebar root on iPad the bar stays so portrait keeps the sidebar button (GB-138 8.3).
        .toolbar(horizontalSizeClass == .regular && !showsBackButton ? .automatic : .hidden, for: .navigationBar)
        // A hidden bar switches the edge-swipe back gesture off; keep it for the pushed screen.
        .background(SwipeBackEnabler(isActive: showsBackButton))
    }

    @ViewBuilder
    private func cards(_ page: MyNumbersPage) -> some View {
        MyNumbersPaychecksCard(totals: page.totals, onOpen: { showsPaychecks = true })
            .cabinStagger(index: 2, id: "paychecks")
        MyNumbersChartCard(page: page, mode: $chartMode) { index in
            let bucket = page.buckets[index]
            drill = MyNumbersBucketLoads(
                title: AnalyticsFormat.bucketLabel(bucket, kind: page.kind),
                loads: loads(in: bucket.window)
            )
        }
        .cabinStagger(index: 3, id: "chart")
        MyNumbersRoutesCard(routes: routes(page), system: system, sort: $routeSort)
            .cabinStagger(index: 4, id: "routes")
        MyNumbersWeekdayCard(weekdays: page.weekdays, mode: $weekdayMode)
            .cabinStagger(index: 5, id: "weekdays")
    }

    private func routes(_ page: MyNumbersPage) -> [RouteStat] {
        AnalyticsCalculator.topRoutes(loads: loads(in: page.window).map(\.summary), limit: 500)
    }

    // MARK: - Header

    private func header(_ page: MyNumbersPage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                if showsBackButton {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(Color.heroText)
                            .minimumHitTarget()
                    }
                    .accessibilityLabel("action.back")
                }
                Text("screen.analytics")
                    .font(.appLargeTitle)
                    .foregroundStyle(Color.heroText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Button { isSharing = true } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.heroText)
                        .minimumHitTarget()
                }
                .accessibilityLabel("analytics.share")
                Menu {
                    Button { showsHowItWorks = true } label: {
                        Label("analytics.howItWorks", systemImage: "questionmark.circle")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.heroText)
                        .minimumHitTarget()
                }
                .accessibilityLabel("analytics.more")
            }
            periodChips
            if viewModel.kind != .all {
                stepper(page)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HeroGradient())
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.top, 8)
    }

    private var periodChips: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(AnalyticsViewModel.periods, id: \.self) { kind in
                let selected = viewModel.kind == kind
                Button { viewModel.select(kind, today: today) } label: {
                    Text(AnalyticsFormat.label(kind))
                        .font(.appCaptionMedium)
                        .foregroundStyle(selected ? Color.goldOnGold : Color.heroText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(selected ? Color.brandGold : Color.heroText.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func stepper(_ page: MyNumbersPage) -> some View {
        HStack {
            Button { viewModel.step -= 1 } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel("analytics.period.previous")
            Spacer()
            Menu {
                ForEach(MyNumbersPage.yearsWithData(records, today: today), id: \.self) { year in
                    Button(String(year)) { viewModel.jump(toYear: year, today: today) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(AnalyticsFormat.title(viewModel.kind, window: page.window, today: today))
                        .font(.appBodyMedium)
                    Image(systemName: "chevron.down").font(.appCaption)
                }
                .foregroundStyle(Color.heroText)
            }
            .accessibilityHint(Text("analytics.period.pickYear"))
            Spacer()
            Button { viewModel.step += 1 } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .disabled(!viewModel.canGoForward(page, today: today))
            .accessibilityLabel("analytics.period.next")
        }
        .foregroundStyle(Color.heroText)
    }

    private var howItWorks: some View {
        NavigationStack {
            ScrollView {
                Text("analytics.howItWorks.body")
                    .font(.appBody)
                    .foregroundStyle(Color.forestText)
                    .padding(Spacing.standard)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .forestBackground()
            .navigationTitle("analytics.howItWorks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { showsHowItWorks = false }
                }
            }
        }
    }

    // MARK: - Share

    private var shareSheet: some View {
        NavigationStack {
            Form {
                Text("analytics.share.body")
                    .font(.appCallout)
                TextField("analytics.share.given", text: $givenName)
                TextField("analytics.share.family", text: $familyName)
                Text("analytics.share.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                Button("analytics.share.pdf") { share(as: "pdf") }
                Button("analytics.share.text") { share(as: "txt") }
                Button("analytics.share.csv") { share(as: "csv") }
            }
            .navigationTitle("analytics.share.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { isSharing = false }
                }
            }
        }
    }

    /// Net lines and KPIs first, then the weekly, route and weekday sections. Written off the
    /// main thread; the same Premium gate covers the screen.
    private func share(as format: String) {
        let page = self.page
        let labels = exportLabels()
        let netLabels = netExportLabels()
        let summary = AnalyticsExportUnits.summary(legacySummary(page), system: system)
        let finance = AnalyticsExportUnits.finance(legacyFinance(page), system: system)
        let weeks = AnalyticsExportUnits.weeks(legacyWeeks(page), system: system)
        let shownSystem = system
        let routes = routes(page).map {
            AnalyticsReportRoute(
                label: $0.label,
                gross: $0.gross,
                miles: MeasurementUnits.displayDistance($0.miles, system: shownSystem),
                rpm: MeasurementUnits.displayPerDistance($0.ratePerMile, system: shownSystem),
                loadCount: $0.loadCount
            )
        }
        let days = page.weekdays.map {
            AnalyticsReportDay(
                label: AnalyticsFormat.weekday($0.isoWeekday),
                gross: Double($0.totalCents) / 100,
                loadCount: $0.loadCount
            )
        }
        let name = AnalyticsReportBuilder.fileName(
            slug: viewModel.exportSlug(page),
            format: format,
            now: Date(),
            calendar: trucking.calendar
        )
        isSharing = false
        isExporting = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> URL? in
                do {
                    if format == "pdf" {
                        let data = AnalyticsPDFMapper.pdfData(
                            page: page,
                            summary: summary,
                            finance: finance,
                            weeks: weeks,
                            routes: routes,
                            days: days,
                            labels: labels,
                            netLabels: netLabels,
                            system: shownSystem
                        )
                        return try PDFShareFiles.write(data: data, fileName: name)
                    }
                    let body: String
                    if format == "csv" {
                        body = MyNumbersExportLines.csv(page, labels: netLabels) + "\n\n"
                            + AnalyticsReportBuilder.csv(
                                summary: summary,
                                finance: finance,
                                weeks: weeks,
                                routes: routes,
                                days: days,
                                labels: labels
                            )
                    } else {
                        body = MyNumbersExportLines.text(page, labels: netLabels) + "\n\n"
                            + AnalyticsReportBuilder.readableText(
                                summary: summary,
                                finance: finance,
                                weeks: weeks,
                                routes: routes,
                                days: days,
                                labels: labels,
                                distance: { shown in
                                    "\(USMoneyFormat.number(shown)) \(shownSystem.distanceSymbol)"
                                }
                            )
                    }
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
                    try Data(body.utf8).write(to: url, options: .atomic)
                    return url
                } catch {
                    return nil
                }
            }.value
            isExporting = false
            if let result {
                if format == "pdf" {
                    pdfPreview = PDFPreviewItem(url: result, title: labels.title)
                } else {
                    shareItem = AnalyticsShareFile(url: result)
                }
            } else {
                shareFailed = true
            }
        }
    }

    private func netExportLabels() -> MyNumbersExportLines.Labels {
        MyNumbersExportLines.Labels(
            section: String(localized: "analytics.net.title"),
            net: String(localized: "analytics.net.title"),
            gross: String(localized: "analytics.net.gross"),
            fuel: String(localized: "analytics.net.fuel"),
            other: String(localized: "analytics.net.other"),
            maintenance: String(localized: "analytics.net.maintenance"),
            penalties: String(localized: "analytics.net.penalties"),
            netPerMile: String(localized: "analytics.kpi.netPerMile"),
            costPerMile: String(localized: "analytics.kpi.costPerMile"),
            fuelPerMile: String(localized: "analytics.kpi.fuelPerMile"),
            mpg: String(localized: "analytics.kpi.mpg"),
            paychecks: String(localized: "analytics.paychecks.title"),
            noCosts: String(localized: "analytics.net.addCosts")
        )
    }

    private func legacyWeeks(_ page: MyNumbersPage) -> [WeeklyPoint] {
        page.buckets.enumerated().map { index, bucket in
            let bucketLoads = loads(in: bucket.window)
            return WeeklyPoint(
                week: trucking.week(for: bucket.from.noon()),
                label: AnalyticsFormat.bucketLabel(bucket, kind: page.kind),
                gross: Double(page.grossByBucket[index]) / 100,
                miles: bucketLoads.reduce(0) { $0 + $1.totalMiles + $1.deadheadMiles },
                loadCount: bucketLoads.count
            )
        }
    }

    private func legacySummary(_ page: MyNumbersPage) -> AnalyticsSummary {
        let totals = page.totals
        let gross = Double(totals.grossCents) / 100
        let weeks = legacyWeeks(page)
        let bestLabel = page.kpis.bestBucket.map { AnalyticsFormat.bucketLabel($0, kind: page.kind) }
        let best = weeks.first { $0.label == bestLabel }
        return AnalyticsSummary(
            totalLoads: totals.loadCount,
            totalGross: gross,
            totalMiles: totals.miles,
            avgRpm: totals.miles > 0 ? gross / totals.miles : 0,
            avgPerLoad: Double(page.kpis.avgPerLoadCents ?? 0) / 100,
            bestWeek: best
        )
    }

    private func legacyFinance(_ page: MyNumbersPage) -> PeriodFinance {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: page.window.start.noon())
        let end = calendar.startOfDay(for: page.window.end.adding(days: 1).noon())
        return PeriodFinanceCalculator.calculate(
            paychecks: appState.catalog.paychecks.map {
                PaycheckSlice(
                    amount: $0.amount,
                    weekNumber: $0.weekNumber,
                    year: $0.year,
                    date: $0.date,
                    updatedAt: $0.updatedAt
                )
            },
            diesel: appState.catalog.diesel.map {
                DieselSlice(
                    gallons: $0.gallons,
                    totalCost: $0.totalCost,
                    pricePerGallon: $0.pricePerGallon,
                    discountPricePerGallon: $0.discountPricePerGallon,
                    date: $0.fillDate.noon()
                )
            },
            range: start..<end
        )
    }

    private func exportLabels() -> AnalyticsExportLabels {
        let metric = appState.settings.measurementSystem == .kilometers
        let name = [givenName, familyName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let period = periodLine()
        return AnalyticsExportLabels(
            appName: String(localized: "app.name"),
            title: String(localized: "screen.analytics"),
            periodLine: String(localized: "analytics.share.period \(period)"),
            ownerLabel: String(localized: "analytics.share.owner"),
            ownerName: name,
            summarySection: String(localized: "analytics.share.section.summary"),
            totalLoads: String(localized: "analytics.summary.loads"),
            totalGross: String(localized: "analytics.summary.gross"),
            totalMiles: String(
                localized: metric ? "analytics.summary.miles.km" : "analytics.summary.miles"
            ),
            avgRpm: String(
                localized: metric ? "analytics.summary.rpm.km" : "analytics.summary.rpm"
            ),
            avgPerLoad: String(localized: "analytics.summary.perLoad"),
            bestWeek: String(localized: "analytics.summary.bestWeek"),
            financeSection: String(localized: "analytics.share.section.finance"),
            paycheck: String(localized: "analytics.finance.paycheck"),
            diesel: String(localized: "analytics.finance.diesel"),
            gallons: String(
                localized: metric ? "analytics.finance.liters" : "analytics.finance.gallons"
            ),
            avgPrice: String(
                localized: metric ? "analytics.finance.pricePerLiter" : "analytics.finance.price"
            ),
            savings: String(localized: "analytics.share.savings"),
            weeklySection: String(localized: "analytics.share.section.weeks"),
            routesSection: String(localized: "analytics.share.section.routes"),
            dailySection: String(localized: "analytics.share.section.days"),
            weekColumn: String(localized: "analytics.share.column.week"),
            yearColumn: String(localized: "analytics.share.column.year"),
            amountColumn: String(localized: "analytics.share.column.amount"),
            milesColumn: String(localized: "analytics.share.column.miles"),
            loadsColumn: String(localized: "analytics.share.column.loads"),
            routeColumn: String(localized: "analytics.share.column.route"),
            rpmColumn: String(localized: "analytics.share.column.rpm"),
            dayColumn: String(localized: "analytics.share.column.day"),
            empty: String(localized: "analytics.empty")
        )
    }

    private func periodLine() -> String {
        AnalyticsFormat.title(viewModel.kind, window: page.window, today: today)
    }
}

struct AnalyticsShareFile: Identifiable {
    let url: URL
    var id: String { url.lastPathComponent }
}

/// Hiding the navigation bar disables the interactive pop gesture. This puts it back, but only when
/// there is a screen to go back to, so the root never freezes.
private struct SwipeBackEnabler: UIViewControllerRepresentable {
    var isActive: Bool

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.isActive = isActive
        controller.apply()
    }

    final class Controller: UIViewController {
        var isActive = true

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        func apply() {
            guard isActive, let navigationController else { return }
            StackPopGesture.attach(to: navigationController)
            // A hidden bar leaves the edge swipe off. The delegate above lives on the
            // navigation controller, so this screen leaving does not stall the pop.
            navigationController.interactivePopGestureRecognizer?.isEnabled = true
        }
    }
}
