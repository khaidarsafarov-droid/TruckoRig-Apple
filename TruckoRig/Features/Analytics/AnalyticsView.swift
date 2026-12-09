import Charts
import SwiftUI

/// «Мои цифры»: paycheck and diesel side by side, then routes, weekdays and the weekly line.
struct AnalyticsView: View {

    var showsBackButton: Bool = true

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var viewModel = AnalyticsViewModel()
    @State private var isSharing = false
    @State private var givenName = ""
    @State private var familyName = ""
    @State private var shareItem: AnalyticsShareFile?
    @State private var shareFailed = false

    private var page: AnalyticsPage {
        viewModel.page(
            loads: appState.catalog.loads,
            paychecks: appState.catalog.paychecks,
            diesel: appState.catalog.diesel,
            calendar: appState.settings.truckingWeek
        )
    }

    var body: some View {
        analytics(page)
    }

    private func analytics(_ page: AnalyticsPage) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                summarySection(page)
                if horizontalSizeClass == .regular {
                    LazyVGrid(
                        columns: [GridItem(.flexible(), spacing: 16), GridItem(.flexible(), spacing: 16)],
                        spacing: 16
                    ) {
                        financeCard(page)
                        routesCard(page)
                        dailyCard(page)
                        weeklyCard(page)
                    }
                } else {
                    financeCard(page)
                    routesCard(page)
                    dailyCard(page)
                    weeklyCard(page)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .forestBackground()
        .premiumGated("premium.locked.analytics", entry: .analytics, blurred: true)
        .onAppear {
            let parts = appState.catalog.profile?.givenAndFamilyName
            if givenName.isEmpty { givenName = parts?.given ?? "" }
            if familyName.isEmpty { familyName = parts?.family ?? "" }
        }
        .sheet(isPresented: $isSharing) { shareSheet }
        .sheet(item: $shareItem) { item in
            ShareSheet(items: [item.url])
        }
        .alert(
            "error.title",
            isPresented: $shareFailed,
            actions: { Button("action.ok") {} },
            message: { Text("analytics.share.failed") }
        )
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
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
            }
            Text("analytics.subtitle")
                .font(.appCallout)
                .foregroundStyle(Color.heroTextMuted)
                .fixedSize(horizontal: false, vertical: true)
            Text("analytics.period")
                .font(.appCaption)
                .foregroundStyle(Color.heroTextMuted)
            HStack(spacing: 8) {
                presetChip(.last12Weeks, "analytics.period.12")
                presetChip(.last6Months, "analytics.period.6")
                presetChip(.allTime, "analytics.period.all")
                Spacer(minLength: 0)
                Button { isSharing = true } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.heroText)
                        .minimumHitTarget()
                }
                .accessibilityLabel("analytics.share")
            }
            filterChips
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HeroGradient())
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(.top, 8)
    }

    private var filterChips: some View {
        let calendar = appState.settings.truckingWeek
        return VStack(alignment: .leading, spacing: 8) {
            chipRow(String(localized: "analytics.filter.years")) {
                ForEach(viewModel.years(calendar: calendar), id: \.self) { year in
                    chip(String(year), selected: viewModel.selection.year == year) {
                        viewModel.selectYear(year)
                    }
                }
            }
            if viewModel.selection.year != nil {
                chipRow(String(localized: "analytics.filter.months")) {
                    ForEach(viewModel.months(calendar: calendar), id: \.self) { month in
                        chip(monthName(month), selected: viewModel.selection.month == month) {
                            viewModel.selectMonth(month)
                        }
                    }
                }
            }
            if viewModel.selection.month != nil {
                chipRow(String(localized: "analytics.filter.weeks")) {
                    ForEach(viewModel.weeks(calendar: calendar), id: \.self) { week in
                        let label = AnalyticsWindow.weekChipLabel(week, calendar: calendar, locale: AppLocale.locale)
                        let selected = viewModel.selection.weekNumber == week.weekNumber
                            && viewModel.selection.weekYear == week.year
                        chip(label, selected: selected) { viewModel.selectWeek(week) }
                    }
                }
            }
        }
    }

    private func summarySection(_ page: AnalyticsPage) -> some View {
        let summary = page.summary
        let system = appState.settings.measurementSystem
        let miles = USMoneyFormat.number(MeasurementUnits.displayDistance(summary.totalMiles, system: system))
        let rpm = USMoneyFormat.rpmPerMile(summary.avgRpm, system: system)
        let best = summary.bestWeek.map { USMoneyFormat.currency($0.gross) } ?? "—"
        return VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                summaryTile("\(summary.totalLoads)", "analytics.summary.loads", Color.forestPrimary)
                summaryTile(USMoneyFormat.currency(summary.totalGross), "analytics.summary.gross", Color.brandGoldInk)
                summaryTile(
                    miles,
                    system == .kilometers ? "analytics.summary.miles.km" : "analytics.summary.miles",
                    Color.widgetIndigo
                )
                summaryTile(
                    rpm,
                    system == .kilometers ? "analytics.summary.rpm.km" : "analytics.summary.rpm",
                    Color.forestSuccess
                )
                summaryTile(
                    USMoneyFormat.currency(summary.avgPerLoad),
                    "analytics.summary.perLoad",
                    Color.forestWarning
                )
                summaryTile(best, "analytics.summary.bestWeek", Color.forestSuccess)
            }
            rpmLegend
        }
    }

    private var rpmLegend: some View {
        let system = appState.settings.measurementSystem
        let thresholds = appState.settings.rpmThresholds
        let low = USMoneyFormat.rpmPerMile(thresholds.minProfit, system: system)
        let good = USMoneyFormat.rpmPerMile(thresholds.targetProfit, system: system)
        let metric = system == .kilometers
        return VStack(alignment: .leading, spacing: 8) {
            Text(metric ? "analytics.rpm.hint.km" : "analytics.rpm.hint")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            HStack(spacing: 8) {
                legendDot(
                    metric
                        ? String(localized: "analytics.legend.low.km \(low)")
                        : String(localized: "analytics.legend.low \(low)"),
                    Color.dangerContainer,
                    Color.forestError
                )
                legendDot(
                    metric
                        ? String(localized: "analytics.legend.ok.km \(low) \(good)")
                        : String(localized: "analytics.legend.ok \(low) \(good)"),
                    Color.warningContainer,
                    Color.forestWarning
                )
                legendDot(
                    metric
                        ? String(localized: "analytics.legend.good.km \(good)")
                        : String(localized: "analytics.legend.good \(good)"),
                    Color.successContainer,
                    Color.forestSuccess
                )
            }
        }
        .padding(.horizontal, 4)
    }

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

    private func financeCard(_ page: AnalyticsPage) -> some View {
        let finance = page.finance
        let system = appState.settings.measurementSystem
        return card {
            Text("analytics.finance.title")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            if !finance.hasData {
                Text("analytics.finance.empty")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    financeHeadline(
                        USMoneyFormat.currency(finance.paycheckTotal),
                        "analytics.finance.paycheck",
                        Color.widgetIndigo
                    )
                    financeHeadline(
                        USMoneyFormat.currency(finance.dieselTotal),
                        "analytics.finance.diesel",
                        Color.forestError
                    )
                }
                if finance.dieselGallons > 0 {
                    HStack(alignment: .top, spacing: 12) {
                        financeStat(
                            USMoneyFormat.number(MeasurementUnits.displayVolume(finance.dieselGallons, system: system)),
                            system == .kilometers ? "analytics.finance.liters" : "analytics.finance.gallons"
                        )
                        financeStat(
                            finance.avgPricePerGallon.map {
                                USMoneyFormat.rpm(MeasurementUnits.displayUnitPrice($0, system: system))
                            } ?? "—",
                            system == .kilometers ? "analytics.finance.pricePerLiter" : "analytics.finance.price"
                        )
                    }
                }
                if finance.dieselSavings > 0 {
                    Text(String(localized: "analytics.finance.savings \(USMoneyFormat.currency(finance.dieselSavings))"))
                        .font(.appBody)
                        .foregroundStyle(Color.forestSuccess)
                }
            }
        }
    }

    private func routesCard(_ page: AnalyticsPage) -> some View {
        card {
            Text("analytics.topRoutes")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            if page.routes.isEmpty {
                Text("analytics.empty")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            } else {
                ForEach(page.routes) { route in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(route.label)
                            .font(.appBodyMedium)
                            .foregroundStyle(Color.forestText)
                            .lineLimit(2)
                        Text(routeDetail(route))
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
                }
            }
        }
    }

    private func dailyCard(_ page: AnalyticsPage) -> some View {
        let maxGross = page.daily.map(\.gross).max() ?? 0
        return card {
            Text("analytics.daily")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            if maxGross <= 0 {
                Text("analytics.empty")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            } else {
                ForEach(page.daily) { day in
                    HStack(spacing: 8) {
                        Text(day.label)
                            .font(.appCaptionMedium)
                            .foregroundStyle(Color.forestTextSecondary)
                            .frame(width: 32, alignment: .leading)
                        GeometryReader { geo in
                            let fraction = maxGross > 0 ? day.gross / maxGross : 0
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.forestSurfaceMuted)
                                if day.gross > 0 {
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [Color.brandGold, Color.brandGold.opacity(0.45)],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(width: max(8, geo.size.width * fraction))
                                }
                            }
                        }
                        .frame(height: 18)
                        Text(USMoneyFormat.currency(day.gross))
                            .font(.appCaption)
                            .foregroundStyle(Color.forestText)
                            .frame(width: 72, alignment: .trailing)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
        }
    }

    private func weeklyCard(_ page: AnalyticsPage) -> some View {
        let weeks = page.weeks
        return card {
            Text("analytics.grossByWeek")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            if weeks.allSatisfy({ $0.gross == 0 }) {
                Text("analytics.empty")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            } else {
                Chart(Array(weeks.enumerated()), id: \.offset) { item in
                    let point = item.element
                    AreaMark(
                        x: .value("week", item.offset),
                        y: .value("gross", point.gross)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.brandGold.opacity(0.45), Color.brandGold.opacity(0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    LineMark(
                        x: .value("week", item.offset),
                        y: .value("gross", point.gross)
                    )
                    .foregroundStyle(Color.brandGold)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    PointMark(
                        x: .value("week", item.offset),
                        y: .value("gross", point.gross)
                    )
                    .foregroundStyle(Color.brandGold)
                    .symbolSize(24)
                }
                .chartXAxis {
                    AxisMarks(values: Array(weeks.indices)) { value in
                        AxisValueLabel {
                            if let index = value.as(Int.self), weeks.indices.contains(index) {
                                Text("analytics.weekTick \(weeks[index].week.weekNumber)")
                                    .font(.appCaption)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let amount = value.as(Double.self) {
                                Text(USMoneyFormat.currency(amount))
                                    .font(.appCaption)
                            }
                        }
                    }
                }
                .frame(height: 220)
                .accessibilityLabel("analytics.grossByWeek")
            }
        }
    }

    private func presetChip(_ preset: AnalyticsPreset, _ title: LocalizedStringKey) -> some View {
        chip(title, selected: !viewModel.selection.isCalendar && viewModel.selection.preset == preset) {
            viewModel.selectPreset(preset)
        }
    }

    private func chipRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.appCaption)
                .foregroundStyle(Color.heroTextMuted)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], alignment: .leading, spacing: 8) {
                content()
            }
        }
    }

    private func chip(_ title: LocalizedStringKey, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.appCaptionMedium)
                .foregroundStyle(selected ? Color.goldOnGold : Color.heroText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(selected ? Color.brandGold : Color.heroText.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.appCaptionMedium)
                .foregroundStyle(selected ? Color.goldOnGold : Color.heroText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(selected ? Color.brandGold : Color.heroText.opacity(0.16), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func monthName(_ month: Int) -> String {
        let calendar = appState.settings.truckingWeek.calendar
        var components = DateComponents()
        components.month = month
        components.day = 1
        let date = calendar.date(from: components) ?? Date()
        return DateFormatCache.string(from: date, template: "MMMM", locale: AppLocale.locale, calendar: calendar)
    }

    private func summaryTile(_ value: String, _ title: LocalizedStringKey, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.appNumber)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func legendDot(_ title: String, _ fill: Color, _ ink: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(ink).frame(width: 8, height: 8)
            Text(title)
                .font(.appCaption)
                .foregroundStyle(Color.forestText)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(fill, in: Capsule())
    }

    private func share(as format: String) {
        let labels = exportLabels()
        let system = appState.settings.measurementSystem
        let summary = AnalyticsExportUnits.summary(page.summary, system: system)
        let finance = AnalyticsExportUnits.finance(page.finance, system: system)
        let weeks = AnalyticsExportUnits.weeks(page.weeks, system: system)
        let routes = page.routes.map {
            AnalyticsReportRoute(
                label: $0.label,
                gross: $0.gross,
                miles: MeasurementUnits.displayDistance($0.miles, system: system),
                rpm: MeasurementUnits.displayPerDistance($0.ratePerMile, system: system),
                loadCount: $0.loadCount
            )
        }
        let days = page.daily.map { AnalyticsReportDay(label: $0.label, gross: $0.gross, loadCount: $0.loadCount) }
        let body: String
        if format == "csv" {
            body = AnalyticsReportBuilder.csv(
                summary: summary,
                finance: finance,
                weeks: weeks,
                routes: routes,
                days: days,
                labels: labels
            )
        } else {
            body = AnalyticsReportBuilder.readableText(
                summary: summary,
                finance: finance,
                weeks: weeks,
                routes: routes,
                days: days,
                labels: labels,
                distance: { shown in
                    "\(USMoneyFormat.number(shown)) \(system.distanceSymbol)"
                }
            )
        }
        let name = AnalyticsReportBuilder.fileName(
            slug: viewModel.selection.exportKey,
            format: format,
            now: Date(),
            calendar: appState.settings.truckingWeek.calendar
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try Data(body.utf8).write(to: url, options: .atomic)
            isSharing = false
            shareItem = AnalyticsShareFile(url: url)
        } catch {
            isSharing = false
            shareFailed = true
        }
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
        let calendar = appState.settings.truckingWeek
        if let week = viewModel.selection.weekNumber, let year = viewModel.selection.weekYear {
            return AnalyticsWindow.weekChipLabel(
                WeekRef(weekNumber: week, year: year),
                calendar: calendar,
                locale: AppLocale.locale
            )
        }
        if let month = viewModel.selection.month, let year = viewModel.selection.year {
            return "\(monthName(month)) \(year)"
        }
        if let year = viewModel.selection.year { return String(year) }
        switch viewModel.selection.preset ?? .last12Weeks {
        case .last12Weeks: return String(localized: "analytics.period.12")
        case .last6Months: return String(localized: "analytics.period.6")
        case .allTime: return String(localized: "analytics.period.all")
        }
    }

    private func routeDetail(_ route: RouteStat) -> String {
        let system = appState.settings.measurementSystem
        let gross = USMoneyFormat.currency(route.gross)
        let miles = Formatters.miles(route.miles, system: system)
        let rpm = route.miles > 0 ? Formatters.ratePerMile(route.ratePerMile, system: system) : "—"
        return "\(gross) · \(miles) · \(rpm)"
    }

    private func financeHeadline(_ value: String, _ title: LocalizedStringKey, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.appNumberLarge)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func financeStat(_ value: String, _ title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            Text(title)
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct AnalyticsShareFile: Identifiable {
    let url: URL
    var id: String { url.lastPathComponent }
}
