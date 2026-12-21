import Charts
import SwiftUI

/// Color for a per-mile value: < $2.00 coral, $2.00–$2.50 gold, > $2.50 mint.
func perMileColor(_ cents: Int64?) -> Color {
    guard let cents else { return .forestText }
    switch PerMileBand(cents: cents) {
    case .low: return .forestError
    case .mid: return .forestPrimary
    case .high: return .forestSuccess
    }
}

private struct MyNumbersCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.forestCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

extension View {
    func myNumbersCard() -> some View { modifier(MyNumbersCard()) }
}

/// Est. Operating Net, net per mile, vs prior, and the Gross / Fuel / Other / Maint. / Penalties
/// breakdown. With no fuel, expense or maintenance record the hero shows gross and a hint.
struct MyNumbersHeroCard: View {
    let page: MyNumbersPage
    let system: MeasurementSystem

    var body: some View {
        let totals = page.totals
        VStack(alignment: .leading, spacing: 10) {
            if totals.hasCostRecords {
                Text("analytics.net.title")
                    .font(.appCallout)
                    .foregroundStyle(Color.forestTextSecondary)
                Text(AnalyticsFormat.money(totals.estOperatingNetCents))
                    .font(.appNumberLarge)
                    .foregroundStyle(totals.estOperatingNetCents < 0 ? Color.forestError : Color.forestPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityIdentifier("myNumbersNet")
                HStack(spacing: 10) {
                    if let perMile = page.kpis.netPerMileCents {
                        Text("analytics.net.perMile \(AnalyticsFormat.perMile(perMile, system: system))")
                            .font(.appCaptionMedium)
                            .foregroundStyle(perMileColor(perMile))
                    }
                    if let delta = page.deltaTenthsPercent {
                        Text("analytics.net.vsPrior \(AnalyticsFormat.delta(delta))")
                            .font(.appCaptionMedium)
                            .foregroundStyle(delta >= 0 ? Color.forestSuccess : Color.forestError)
                    }
                }
                Divider().overlay(Color.forestSeparator)
                breakdown(totals)
                if totals.pendingExcludedCents > 0 {
                    Text("analytics.net.pendingOut \(AnalyticsFormat.money(totals.pendingExcludedCents))")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
            } else {
                Text("analytics.summary.gross")
                    .font(.appCallout)
                    .foregroundStyle(Color.forestTextSecondary)
                Text(AnalyticsFormat.money(totals.grossCents))
                    .font(.appNumberLarge)
                    .foregroundStyle(Color.forestPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("analytics.net.addCosts")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
        .myNumbersCard()
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.forestPrimary.opacity(0.6), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    private func breakdown(_ totals: FinanceTotals) -> some View {
        VStack(spacing: 4) {
            line("analytics.net.gross", totals.grossCents, negative: false)
            line("analytics.net.fuel", totals.fuelCents, negative: true)
            line("analytics.net.other", totals.otherExpensesCents, negative: true)
            line("analytics.net.maintenance", totals.maintenanceCents, negative: true)
            line("analytics.net.penalties", totals.penaltiesCents, negative: true)
        }
    }

    private func line(_ title: LocalizedStringKey, _ cents: Int64, negative: Bool) -> some View {
        HStack {
            Text(title)
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Spacer()
            Text((negative && cents > 0 ? "−" : "") + AnalyticsFormat.money(cents))
                .font(.appCaption.monospacedDigit())
                .foregroundStyle(Color.forestText)
        }
    }
}

/// Loads, Miles, Gross/mi, Cost/mi, MPG, Fuel/mi, Avg/load, Best week (day for Week, month for All).
struct MyNumbersKpiGrid: View {
    let page: MyNumbersPage
    let system: MeasurementSystem

    var body: some View {
        let kpis = page.kpis
        let totals = page.totals
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            tile("\(totals.loadCount)", "analytics.summary.loads")
            tile(
                Formatters.miles(totals.miles, system: system),
                system == .kilometers ? "analytics.summary.miles.km" : "analytics.summary.miles"
            )
            tile(
                AnalyticsFormat.perMile(kpis.grossPerMileCents, system: system),
                "analytics.kpi.grossPerMile",
                tint: perMileColor(kpis.grossPerMileCents)
            )
            tile(AnalyticsFormat.perMile(kpis.costPerMileCents, system: system), "analytics.kpi.costPerMile")
            tile(
                kpis.mpgTenths.map { Formatters.mpg(Double($0) / 10, system: system) } ?? "—",
                "analytics.kpi.mpg",
                caption: kpis.mpgTenths == nil && kpis.someFillsMissingGallons
                    ? String(localized: "analytics.kpi.mpgMissing") : nil
            )
            tile(AnalyticsFormat.perMile(kpis.fuelPerMileCents, system: system), "analytics.kpi.fuelPerMile")
            tile(kpis.avgPerLoadCents.map(AnalyticsFormat.money) ?? "—", "analytics.summary.perLoad")
            tile(
                kpis.bestBucketGrossCents.map(AnalyticsFormat.money) ?? "—",
                bestTitle,
                caption: kpis.bestBucket.map { AnalyticsFormat.bucketLabel($0, kind: page.kind) }
            )
        }
    }

    private var bestTitle: LocalizedStringKey {
        switch page.kind {
        case .week: return "analytics.kpi.bestDay"
        case .all: return "analytics.kpi.bestMonth"
        default: return "analytics.summary.bestWeek"
        }
    }

    private func tile(
        _ value: String,
        _ title: LocalizedStringKey,
        tint: Color = .forestText,
        caption: String? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.appNumber)
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .lineLimit(2)
            if let caption {
                Text(caption)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                    .lineLimit(2)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Paychecks received in the period. Shown for reference; never subtracted from the net.
struct MyNumbersPaychecksCard: View {
    let totals: FinanceTotals
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("analytics.paychecks.title")
                        .font(.appHeadline)
                        .foregroundStyle(Color.forestText)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Color.forestTextSecondary)
                }
                Text(AnalyticsFormat.money(totals.paychecksNetCents))
                    .font(.appNumber)
                    .foregroundStyle(Color.forestPrimary)
                Text("analytics.paychecks.count \(totals.paycheckCount)")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                if totals.paychecksGrossCents > 0 {
                    Text("analytics.paychecks.gross \(AnalyticsFormat.money(totals.paychecksGrossCents))")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                Text("analytics.paychecks.hint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            .myNumbersCard()
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("analytics.paychecks.open"))
    }
}

enum MyNumbersChartMode: String, CaseIterable {
    case gross
    case net
}

/// Gross | Net per bucket; tapping a bucket opens its loads.
struct MyNumbersChartCard: View {
    let page: MyNumbersPage
    @Binding var mode: MyNumbersChartMode
    let onSelectBucket: (Int) -> Void

    @State private var selected: Int?

    var body: some View {
        let values = (mode == .gross ? page.grossByBucket : page.netByBucket).map { Double($0) / 100 }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                Spacer()
                CabinPillPicker(
                    selection: $mode,
                    options: [
                        CabinPillOption(MyNumbersChartMode.gross, title: "analytics.chart.gross"),
                        CabinPillOption(MyNumbersChartMode.net, title: "analytics.chart.net"),
                    ],
                    accessibilityName: "analytics.chart.mode"
                )
                .frame(maxWidth: 160)
            }
            if values.allSatisfy({ $0 == 0 }) {
                Text("analytics.empty")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            } else {
                Chart(Array(values.enumerated()), id: \.offset) { item in
                    BarMark(
                        x: .value("bucket", item.offset),
                        y: .value("amount", item.element)
                    )
                    .foregroundStyle(item.element < 0 ? Color.forestError : Color.brandGold)
                    .cornerRadius(3)
                }
                .chartXSelection(value: $selected)
                .chartXAxis {
                    AxisMarks(values: axisValues(count: values.count)) { value in
                        AxisValueLabel {
                            if let index = value.as(Int.self), page.buckets.indices.contains(index) {
                                Text(AnalyticsFormat.bucketLabel(page.buckets[index], kind: page.kind))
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
                                Text(USMoneyFormat.currency(amount)).font(.appCaption)
                            }
                        }
                    }
                }
                .frame(height: 220)
                .onChange(of: selected) { _, index in
                    guard let index, page.buckets.indices.contains(index) else { return }
                    selected = nil
                    onSelectBucket(index)
                }
                Text("analytics.chart.tapHint")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
        .myNumbersCard()
    }

    private var title: LocalizedStringKey {
        switch page.kind {
        case .week: return "analytics.chart.byDay"
        case .all: return "analytics.chart.byMonth"
        default: return "analytics.chart.byWeek"
        }
    }

    /// At most ~6 labels so they do not collide.
    private func axisValues(count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let stride = max(1, Int((Double(count) / 6).rounded(.up)))
        return Array(Swift.stride(from: 0, to: count, by: stride))
    }
}

enum MyNumbersRouteSort: String, CaseIterable {
    case perMile
    case gross
}

/// Best routes: By $/mi (default) | By gross, with the load count.
struct MyNumbersRoutesCard: View {
    let routes: [RouteStat]
    let system: MeasurementSystem
    @Binding var sort: MyNumbersRouteSort

    var body: some View {
        let sorted = Array(sortedRoutes.prefix(5))
        VStack(alignment: .leading, spacing: 10) {
            Text("analytics.topRoutes")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            CabinPillPicker(
                selection: $sort,
                options: [
                    CabinPillOption(MyNumbersRouteSort.perMile, title: "analytics.routes.byRate"),
                    CabinPillOption(MyNumbersRouteSort.gross, title: "analytics.routes.byGross"),
                ],
                accessibilityName: "analytics.routes.sort"
            )
            if sorted.isEmpty {
                Text("analytics.empty")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            } else {
                ForEach(sorted) { route in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(route.label)
                            .font(.appBodyMedium)
                            .foregroundStyle(Color.forestText)
                            .lineLimit(2)
                        Text(detail(route))
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
                }
            }
        }
        .myNumbersCard()
    }

    private var sortedRoutes: [RouteStat] {
        switch sort {
        case .gross:
            return routes.sorted { $0.gross > $1.gross }
        case .perMile:
            return routes.filter { $0.miles > 0 }.sorted { $0.ratePerMile > $1.ratePerMile }
        }
    }

    private func detail(_ route: RouteStat) -> String {
        let gross = USMoneyFormat.currency(route.gross)
        let rpm = route.miles > 0 ? Formatters.ratePerMile(route.ratePerMile, system: system) : "—"
        let loads = String(localized: "analytics.routes.loads \(route.loadCount)")
        return "\(gross) · \(rpm) · \(loads)"
    }
}

enum MyNumbersWeekdayMode: String, CaseIterable {
    case average
    case total
}

/// Which days earn more, by delivery date: Avg per active day (default) | Total.
struct MyNumbersWeekdayCard: View {
    let weekdays: [FinanceWeekdayStat]
    @Binding var mode: MyNumbersWeekdayMode

    var body: some View {
        let values = weekdays.map { mode == .average ? $0.avgPerActiveDayCents : $0.totalCents }
        let maxValue = values.max() ?? 0
        VStack(alignment: .leading, spacing: 10) {
            Text("analytics.daily")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            CabinPillPicker(
                selection: $mode,
                options: [
                    CabinPillOption(MyNumbersWeekdayMode.average, title: "analytics.weekday.average"),
                    CabinPillOption(MyNumbersWeekdayMode.total, title: "analytics.weekday.total"),
                ],
                accessibilityName: "analytics.weekday.mode"
            )
            if maxValue <= 0 {
                Text("analytics.empty")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            } else {
                ForEach(Array(weekdays.enumerated()), id: \.element.id) { index, day in
                    let value = values[index]
                    HStack(spacing: 8) {
                        Text(AnalyticsFormat.weekday(day.isoWeekday))
                            .font(.appCaptionMedium)
                            .foregroundStyle(Color.forestTextSecondary)
                            .frame(width: 36, alignment: .leading)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.forestSurfaceMuted)
                                if value > 0 {
                                    Capsule()
                                        .fill(Color.brandGold)
                                        .frame(width: max(8, geo.size.width * Double(value) / Double(maxValue)))
                                }
                            }
                        }
                        .frame(height: 18)
                        Text(AnalyticsFormat.money(value))
                            .font(.appCaption)
                            .foregroundStyle(Color.forestText)
                            .frame(width: 72, alignment: .trailing)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
        }
        .myNumbersCard()
    }
}

/// No loads, fuel or paychecks yet.
struct MyNumbersEmptyCard: View {
    let onAddLoad: () -> Void
    let onAddFuel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "chart.bar.xaxis")
                .font(.system(size: 28))
                .foregroundStyle(Color.forestPrimary)
            Text("analytics.empty.title")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            Text("analytics.empty.body")
                .font(.appCallout)
                .foregroundStyle(Color.forestTextSecondary)
            HStack(spacing: Spacing.tight) {
                Button("analytics.empty.addLoad", action: onAddLoad)
                    .buttonStyle(.softPrimary)
                Button("analytics.empty.addFuel", action: onAddFuel)
                    .buttonStyle(.softSecondary)
            }
        }
        .myNumbersCard()
    }
}

/// The loads behind one chart bucket; each opens its detail.
struct MyNumbersBucketLoads: Identifiable {
    let title: String
    let loads: [Load]
    var id: String { title }
}

struct MyNumbersBucketSheet: View {
    let drill: MyNumbersBucketLoads
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if drill.loads.isEmpty {
                    Text("analytics.bucket.empty")
                        .foregroundStyle(Color.forestTextSecondary)
                        .listRowBackground(Color.clear)
                }
                ForEach(drill.loads) { load in
                    NavigationLink {
                        LoadDetailView(load: load)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(load.tripId)
                                    .font(.appBodyMedium)
                                    .foregroundStyle(Color.forestText)
                                Spacer()
                                Text(USMoneyFormat.currency(load.totalRate))
                                    .font(.appNumber)
                                    .foregroundStyle(Color.forestPrimary)
                            }
                            Text([load.pointA, load.pointB].compactMap { $0 }.joined(separator: " → "))
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                                .lineLimit(1)
                        }
                    }
                    .listRowBackground(Color.forestCard)
                }
            }
            .scrollContentBackground(.hidden)
            .forestBackground()
            .navigationTitle(drill.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
            }
        }
    }
}
