import SwiftUI

/// Rate map: $/mi by pickup (Outbound) or delivery (Inbound) state, graded vs the driver average.
struct MapScreen: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        Group {
            if !appState.premium.didRefresh {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !appState.premium.isActive {
                MapPremiumLock()
            } else {
                MapScreenBody()
            }
        }
        .forestBackground()
        .navigationTitle("map.title")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// After the trial: the driver's own map under a blur, or the locked pane with no loads yet.
private struct MapPremiumLock: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        if appState.catalog.loads.contains(where: { !$0.isCancelled }) {
            PremiumBlurredTeaser(entry: .map) { MapScreenBody() }
        } else {
            PremiumLockedPane(message: "premium.locked.map", entry: .map)
        }
    }
}

private struct MapScreenBody: View {
    @Environment(AppState.self) private var appState
    @Environment(\.locale) private var locale

    @State private var outlines: [StatePolygon] = []
    @State private var fullscreen = false
    @State private var showAddLoad = false
    /// Auto-widen only on open; a period the driver taps stays put.
    @State private var didChoosePeriod = false

    private var prefs: RateMapPrefs { appState.settings.rateMapPrefs }
    private var system: MeasurementSystem { appState.settings.measurementSystem }
    private var loads: [RateMapLoad] { RateMapAdapter.loads(from: appState.catalog.loads) }

    /// Some load has a US state on the active side, just not in the chosen period.
    private var hasMappedLoads: Bool {
        loads.contains { RateMapEngine.isUsable($0) && RateMapEngine.state(of: $0, direction: prefs.direction) != nil }
    }

    private var computed: RateMapResult {
        RateMapEngine.compute(
            loads: loads,
            direction: prefs.direction,
            period: prefs.period,
            basis: prefs.milesBasis,
            today: FinanceDate.of(date: Date()),
            weekStart: appState.settings.weekStart.financeWeekStart,
            autoWiden: !didChoosePeriod
        )
    }

    var body: some View {
        let result = computed
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if result.hasNoLoads {
                    RateMapEmptyView { showAddLoad = true }
                } else {
                    RateMapDirectionToggle(direction: prefs.direction, onChange: setDirection)
                    periodRail(result)
                    if let from = result.widenedFrom {
                        Text(String(localized: "map.widened \(periodName(from)) \(periodName(result.period))"))
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    if result.mappedTrips == 0 {
                        RateMapNotice(text: didChoosePeriod && hasMappedLoads
                            ? String(localized: "map.empty.period")
                            : String(localized: "map.empty.unmapped"))
                    } else {
                        RateMapKpiStrip(result: result, basis: prefs.milesBasis, system: system, locale: locale) {
                            setBasis(prefs.milesBasis == .allMiles ? .loadedOnly : .allMiles)
                        }
                        RateMapCard(
                            result: result,
                            selectedCode: selected(in: result),
                            outlines: outlines,
                            showsMap: !fullscreen,
                            showsExpand: true,
                            onSelect: select,
                            onExpand: { fullscreen = true }
                        )
                        if let code = selected(in: result) {
                            RateMapStateDetail(
                                code: code,
                                stat: result.state(code),
                                direction: prefs.direction,
                                trips: RateMapEngine.recentTrips(
                                    loads: loads, result: result, direction: prefs.direction, code: code
                                ),
                                system: system,
                                locale: locale
                            )
                        }
                    }
                    if result.excludedCount > 0 {
                        Text(String(localized: "map.excluded \(result.excludedCount)"))
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    Text(prefs.direction == .outbound ? "map.hint.outbound" : "map.hint.inbound")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .task {
            if outlines.isEmpty {
                outlines = StateOutlineLoader.load()
            }
        }
        .sheet(isPresented: $showAddLoad) {
            AddLoadView()
                .environment(appState)
        }
        .fullScreenCover(isPresented: $fullscreen) {
            MapFullscreenCover(
                result: result,
                selectedCode: selected(in: result),
                outlines: outlines,
                onSelect: select,
                onClose: { fullscreen = false }
            )
        }
    }

    private func periodRail(_ result: RateMapResult) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(RateMapPeriod.allCases, id: \.self) { item in
                    MapChip(
                        title: periodTitle(item),
                        selected: item == result.period,
                        identifier: "qa.map.\(item.rawValue)"
                    ) {
                        didChoosePeriod = true
                        appState.settings.rateMapPrefs.period = item
                    }
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func setDirection(_ direction: RateMapDirection) {
        appState.settings.rateMapPrefs.direction = direction
    }

    private func setBasis(_ basis: RateMapMilesBasis) {
        appState.settings.rateMapPrefs.milesBasis = basis
    }

    /// The saved state only while it has trips in this view (Android `RateMapView.selectedCode`).
    private func selected(in result: RateMapResult) -> String? {
        prefs.selectedState.flatMap { result.state($0) == nil ? nil : $0 }
    }

    private func select(_ code: String) {
        let next = RateMapPrefs.stateCode(code)
        appState.settings.rateMapPrefs.selectedState = next == selected(in: computed) ? nil : next
    }

    private func periodTitle(_ period: RateMapPeriod) -> LocalizedStringKey {
        switch period {
        case .week: return "map.period.week"
        case .month: return "map.period.month"
        case .quarter: return "map.period.quarter"
        case .ytd: return "map.period.ytd"
        case .all: return "map.period.all"
        }
    }

    private func periodName(_ period: RateMapPeriod) -> String {
        switch period {
        case .week: return String(localized: "map.period.week")
        case .month: return String(localized: "map.period.month")
        case .quarter: return String(localized: "map.period.quarter")
        case .ytd: return String(localized: "map.period.ytd")
        case .all: return String(localized: "map.period.all")
        }
    }
}

/// Journal loads → Rate map rows, from the same per-load numbers My numbers uses.
enum RateMapAdapter {
    static func loads(from loads: [Load]) -> [RateMapLoad] {
        loads.map { load in
            let finance = FinanceRecordsBuilder.financeLoad(load)
            return RateMapLoad(
                id: finance.id,
                businessDate: finance.businessDate,
                pickupState: CrowdMapAggregator.extractState(from: load.pointA ?? ""),
                deliveryState: CrowdMapAggregator.extractState(from: load.pointB ?? ""),
                rateCents: finance.rateCents,
                loadedMiles: finance.loadedMiles,
                deadheadMiles: finance.deadheadMiles
            )
        }
    }
}

/// Text for money and $/mi on the Rate map.
enum RateMapText {
    static func rpm(_ cents: Int64?, system: MeasurementSystem, locale: Locale) -> String {
        guard let cents else { return "—" }
        let shown = MeasurementUnits.displayPerDistance(Double(cents) / 100, system: system)
        return MapNumberFormat.rpm(shown, locale: locale)
    }

    static func rates(all: Int64?, loaded: Int64?, system: MeasurementSystem, locale: Locale) -> String {
        let allText = rpm(all, system: system, locale: locale)
        let loadedText = rpm(loaded, system: system, locale: locale)
        switch system {
        case .miles: return String(localized: "map.kpi.rates \(allText) \(loadedText)")
        case .kilometers: return String(localized: "map.kpi.rates.km \(allText) \(loadedText)")
        }
    }

    static func trips(_ count: Int) -> String {
        String(localized: "map.trips \(count)")
    }

    static func distance(_ miles: Double, system: MeasurementSystem, locale: Locale) -> String {
        MapNumberFormat.gross(MeasurementUnits.displayDistance(miles, system: system), locale: locale)
    }

    static func day(_ date: FinanceDate, locale: Locale) -> String {
        var parts = DateComponents()
        parts.year = date.year
        parts.month = date.month
        parts.day = date.day
        let calendar = Calendar(identifier: .gregorian)
        guard let value = calendar.date(from: parts) else { return date.description }
        return value.formatted(.dateTime.month(.abbreviated).day().locale(locale))
    }
}

/// Big two-segment pill: Outbound (pickup state) | Inbound (delivery state).
private struct RateMapDirectionToggle: View {
    var direction: RateMapDirection
    var onChange: (RateMapDirection) -> Void

    var body: some View {
        HStack(spacing: 4) {
            segment(.outbound, title: "map.direction.outbound")
            segment(.inbound, title: "map.direction.inbound")
        }
        .padding(4)
        .background(Color.forestSurfaceMuted, in: Capsule())
    }

    private func segment(_ item: RateMapDirection, title: LocalizedStringKey) -> some View {
        let selected = item == direction
        return Button { onChange(item) } label: {
            Text(title)
                .font(.appBodyMedium)
                .foregroundStyle(selected ? Color.forestOnPrimary : Color.forestText)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? AnyShapeStyle(Color.forestPrimary) : AnyShapeStyle(Color.clear), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// `$2.84/mi all mi · $3.08/mi loaded · 42 trips`; tap switches the coloring basis.
private struct RateMapKpiStrip: View {
    var result: RateMapResult
    var basis: RateMapMilesBasis
    var system: MeasurementSystem
    var locale: Locale
    var onToggleBasis: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(RateMapText.rates(
                all: result.rpmAllCents, loaded: result.rpmLoadedCents, system: system, locale: locale
            ) + " · " + RateMapText.trips(result.mappedTrips))
                .font(.appBodyMedium)
                .foregroundStyle(Color.forestText)
            Button(action: onToggleBasis) {
                HStack(spacing: 6) {
                    Image(systemName: "paintpalette")
                    Text(String(localized: "map.basis.colorBy \(basisName)"))
                }
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestPrimary)
                .minimumHitTarget()
            }
            .buttonStyle(.plain)
        }
    }

    private var basisName: String {
        switch (basis, system) {
        case (.allMiles, .miles): return String(localized: "map.basis.all")
        case (.allMiles, .kilometers): return String(localized: "map.basis.all.km")
        case (.loadedOnly, .miles): return String(localized: "map.basis.loaded")
        case (.loadedOnly, .kilometers): return String(localized: "map.basis.loaded.km")
        }
    }
}

private struct RateMapNotice: View {
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "mappin.slash")
                .foregroundStyle(Color.forestPrimary)
            Text(text)
                .font(.appBody)
                .foregroundStyle(Color.forestText)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// No usable loads at all: no chips, no map, one gold Add load button.
private struct RateMapEmptyView: View {
    var onAdd: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "map")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(Color.forestPrimary)
                .accessibilityHidden(true)
            Text("map.empty.none.title")
                .font(.appCallout.weight(.semibold))
                .foregroundStyle(Color.forestText)
            Text("map.empty.none.body")
                .font(.appBody)
                .foregroundStyle(Color.forestTextSecondary)
                .multilineTextAlignment(.center)
            Button("journal.addLoad", action: onAdd)
                .buttonStyle(GoldButtonStyle())
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

private struct MapFullscreenCover: View {
    var result: RateMapResult
    var selectedCode: String?
    var outlines: [StatePolygon]
    var onSelect: (String) -> Void
    var onClose: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            RateMapCard(
                result: result,
                selectedCode: selectedCode,
                outlines: outlines,
                fillsHeight: true,
                showsExpand: false,
                onSelect: onSelect,
                onExpand: {}
            )
            .padding(8)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.forestText)
                    .frame(width: 44, height: 44)
                    .background(Color.forestCard.faded(to: 0.92), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .accessibilityLabel("map.close")
            .padding(16)
        }
        .background(Color.forestBackground.ignoresSafeArea())
    }
}

/// Map card: CONUS map (16:10), dot legend, one scrollable state-chip rail.
private struct RateMapCard: View {
    @Environment(\.colorScheme) private var colorScheme

    var result: RateMapResult
    var selectedCode: String?
    var outlines: [StatePolygon]
    var fillsHeight = false
    /// False while the full-screen map is up, so only one `GMSMapView` stays alive.
    var showsMap = true
    var showsExpand: Bool
    var onSelect: (String) -> Void
    var onExpand: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                mapCanvas
                if showsExpand {
                    Button(action: onExpand) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.forestText)
                            .frame(width: 44, height: 44)
                            .background(
                                Color.forestBackground.faded(to: 0.8),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                    }
                    .accessibilityLabel("map.expand")
                    .padding(6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil)
            .aspectRatio(fillsHeight ? nil : 16.0 / 10.0, contentMode: .fit)
            legend
            chips
        }
        .padding(12)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    @ViewBuilder
    private var mapCanvas: some View {
        if showsMap, GoogleMapsSession.prepare(apiKey: MapsRuntimeKey.current) {
            GoogleHeatmapMap(
                polygons: RateMapPainter.paint(rings: outlines, result: result, selectedCode: selectedCode),
                isDark: colorScheme == .dark,
                onSelect: onSelect
            )
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else if !showsMap {
            Color.forestSurfaceMuted
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            ContentUnavailableView {
                Label("map.key.missing", systemImage: "map")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.forestSurfaceMuted, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    /// Not buttons: 8pt dots and muted labels.
    private var legend: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                legendItem("map.grade.above", RateMapStyle.above)
                legendItem("map.grade.avg", RateMapStyle.average)
                legendItem("map.grade.below", RateMapStyle.below)
                legendItem("map.grade.low", RateMapStyle.lowData)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func legendItem(_ title: LocalizedStringKey, _ hex: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(Color(hex: hex))
                .frame(width: 8, height: 8)
            Text(title)
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                MapChip(title: "map.reset", selected: selectedCode == nil) {
                    if let selectedCode { onSelect(selectedCode) }
                }
                ForEach(result.states.map(\.code), id: \.self) { code in
                    MapChip(title: LocalizedStringKey(code), selected: code == selectedCode) {
                        onSelect(code)
                    }
                }
            }
        }
    }
}

/// Selected state: $/mi on both bases, % vs the driver average, gross, miles, recent trips.
private struct RateMapStateDetail: View {
    var code: String
    var stat: RateMapStateStat?
    var direction: RateMapDirection
    var trips: [RateMapTrip]
    var system: MeasurementSystem
    var locale: Locale

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(direction == .outbound
                    ? String(localized: "map.detail.title.outbound \(stateName) \(code)")
                    : String(localized: "map.detail.title.inbound \(stateName) \(code)"))
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
                Spacer(minLength: 8)
                if let delta = stat?.deltaPercent, (stat?.trips ?? 0) >= RateMapEngine.minTrips {
                    Text(deltaText(delta))
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.forestOnPrimary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color(hex: RateMapStyle.fill(stat?.grade ?? .average)), in: Capsule())
                        .accessibilityLabel(String(localized: "map.detail.delta \(deltaText(delta))"))
                }
            }
            if let stat {
                Text(RateMapText.rates(
                    all: stat.rpmAllCents, loaded: stat.rpmLoadedCents, system: system, locale: locale
                ) + " · " + RateMapText.trips(stat.trips))
                    .font(.appBody)
                    .foregroundStyle(Color.forestTextSecondary)
                Text(totalsText(stat))
                    .font(.appBody)
                    .foregroundStyle(Color.forestTextSecondary)
                if stat.trips < RateMapEngine.minTrips {
                    Text("map.grade.lowHint")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
            }
            Divider().overlay(Color.forestSeparator)
            Text("map.recent.title")
                .font(.appCallout.weight(.semibold))
                .foregroundStyle(Color.forestText)
            if trips.isEmpty {
                Text("map.recent.none")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            } else {
                ForEach(trips, id: \.id) { trip in
                    Text(tripText(trip))
                        .font(.appBody)
                        .foregroundStyle(Color.forestText)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var stateName: String {
        if code == "PR" { return "Puerto Rico" }
        return USStates.name(code: code) ?? code
    }

    private func deltaText(_ delta: Int) -> String {
        delta > 0 ? "+\(delta)%" : "\(delta)%"
    }

    /// `Gross $21,440 · loaded 6,654 · deadhead 540` (Android `rate_map_state_totals`).
    private func totalsText(_ stat: RateMapStateStat) -> String {
        let gross = "$" + MapNumberFormat.gross(Double(stat.grossCents) / 100, locale: locale)
        let loaded = RateMapText.distance(stat.loadedMiles, system: system, locale: locale)
        let empty = RateMapText.distance(max(0, stat.allMiles - stat.loadedMiles), system: system, locale: locale)
        return String(localized: "map.detail.totals \(gross) \(loaded) \(empty)")
    }

    private func tripText(_ trip: RateMapTrip) -> String {
        let from = trip.fromState ?? "—"
        let into = trip.toState ?? "—"
        let all = RateMapText.rpm(trip.rpmAllCents, system: system, locale: locale)
        let loaded = RateMapText.rpm(trip.rpmLoadedCents, system: system, locale: locale)
        let day = RateMapText.day(trip.date, locale: locale)
        switch system {
        case .miles: return String(localized: "map.trip \(from) \(into) \(all) \(loaded) \(day)")
        case .kilometers: return String(localized: "map.trip.km \(from) \(into) \(all) \(loaded) \(day)")
        }
    }
}

private struct MapChip: View {
    var title: LocalizedStringKey
    var selected: Bool
    var identifier: String = ""
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.appCaptionMedium)
                .foregroundStyle(selected ? Color.forestOnPrimary : Color.forestText)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    selected ? AnyShapeStyle(Color.forestPrimary) : AnyShapeStyle(Color.forestSurfaceMuted),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .modifier(ActionIdentifier(identifier: identifier.isEmpty ? nil : identifier))
    }
}

private enum MapNumberFormat {
    /// Built once per locale and kind; list rows call these on every redraw.
    private static let lock = NSLock()
    private static var cache: [String: NumberFormatter] = [:]

    private static func formatter(
        _ kind: String, _ locale: Locale, configure: (NumberFormatter) -> Void
    ) -> NumberFormatter {
        let key = kind + "|" + locale.identifier
        lock.lock()
        defer { lock.unlock() }
        if let existing = cache[key] { return existing }
        let formatter = NumberFormatter()
        formatter.locale = locale
        configure(formatter)
        cache[key] = formatter
        return formatter
    }

    static func rpm(_ value: Double, locale: Locale) -> String {
        let formatter = formatter("rpm", locale) {
            $0.minimumFractionDigits = 2
            $0.maximumFractionDigits = 2
        }
        lock.lock()
        defer { lock.unlock() }
        return formatter.string(from: NSNumber(value: value)) ?? "0.00"
    }

    static func gross(_ value: Double, locale: Locale) -> String {
        let formatter = formatter("gross", locale) {
            $0.numberStyle = .decimal
            $0.maximumFractionDigits = 0
        }
        lock.lock()
        defer { lock.unlock() }
        return formatter.string(from: NSNumber(value: value.rounded())) ?? "0"
    }
}

enum StateOutlineLoader {
    static func load(bundle: Bundle = .main) -> [StatePolygon] {
        guard let url = bundle.url(forResource: "us_states", withExtension: "json"),
              let data = try? Data(contentsOf: url)
        else { return [] }
        return StateOutlineParser.rings(from: data)
    }
}
