import Foundation

/// One load reduced to what the Rate map reads. States are already parsed to codes (or blank).
public struct RateMapLoad: Equatable, Sendable {
    public var id: String
    /// Delivery date, else load date (same as `FinanceLoad.businessDate`).
    public var businessDate: FinanceDate
    public var pickupState: String?
    public var deliveryState: String?
    public var rateCents: Int64
    public var loadedMiles: Double
    public var deadheadMiles: Double

    public init(
        id: String,
        businessDate: FinanceDate,
        pickupState: String?,
        deliveryState: String?,
        rateCents: Int64,
        loadedMiles: Double,
        deadheadMiles: Double = 0
    ) {
        self.id = id
        self.businessDate = businessDate
        self.pickupState = pickupState
        self.deliveryState = deliveryState
        self.rateCents = rateCents
        self.loadedMiles = loadedMiles
        self.deadheadMiles = deadheadMiles
    }

    /// Loaded plus deadhead: the My numbers mile count.
    public var allMiles: Double { max(0, loadedMiles) + max(0, deadheadMiles) }
}

/// Color grade of one state. Only states with at least `RateMapEngine.minTrips` trips get
/// above / avg / below; fewer trips are `lowData`, never good or bad.
public enum RateMapGrade: String, CaseIterable, Sendable {
    case noData = "no_data"
    case lowData = "low_data"
    case above
    case average
    case below
}

public struct RateMapStateStat: Equatable, Sendable {
    public var code: String
    public var trips: Int
    public var grossCents: Int64
    public var loadedMiles: Double
    public var allMiles: Double
    public var rpmAllCents: Int64?
    public var rpmLoadedCents: Int64?
    /// $/mi on the chosen basis.
    public var rpmCents: Int64?
    /// Percent vs the driver's period average on the same basis, half away from zero; 0 without an average.
    public var deltaPercent: Int
    public var grade: RateMapGrade
}

/// One recent trip for the selected-state card.
public struct RateMapTrip: Equatable, Sendable {
    public var id: String
    public var date: FinanceDate
    public var fromState: String?
    public var toState: String?
    public var rpmAllCents: Int64?
    public var rpmLoadedCents: Int64?
}

public struct RateMapResult: Equatable, Sendable {
    /// Period actually shown (after auto-widen).
    public var period: RateMapPeriod
    /// The asked period when auto-widen moved away from it.
    public var widenedFrom: RateMapPeriod?
    public var window: FinanceWindow
    public var mappedTrips: Int
    /// Loads in the window whose active-direction state is non-US or blank.
    public var excludedCount: Int
    public var grossCents: Int64
    public var loadedMiles: Double
    public var allMiles: Double
    public var rpmAllCents: Int64?
    public var rpmLoadedCents: Int64?
    /// Driver average on the chosen basis; the ±7% grades compare to this.
    public var avgRpmCents: Int64?
    /// Most trips first, then gross, then code.
    public var states: [RateMapStateStat]
    /// True when the driver has no usable loads at all (empty state "No trips on the map yet").
    public var hasNoLoads: Bool

    public func state(_ code: String?) -> RateMapStateStat? {
        guard let code else { return nil }
        return states.first { $0.code == code }
    }
}

/// Shared Rate map math (spec: Gemini B3; vectors `rate_map_vectors_v1.json`).
///
/// - Calendar periods from `FinanceMetrics.window`, so Month here is Month on My numbers.
/// - Outbound groups by pickup state, inbound by delivery state. A non-US / blank state in the
///   active direction is excluded and counted, never swapped for the other end.
/// - $/mi defaults to all miles (loaded + deadhead), the My numbers RPM; loaded $/mi is always
///   reported beside it.
/// - Grades: fewer than 3 trips = low data; otherwise ≥ +7% above, ≤ −7% below, else avg.
public enum RateMapEngine {
    public static let minTrips = 3
    public static let widenOrder: [RateMapPeriod] = [.week, .month, .quarter, .ytd, .all]

    /// CONUS camera bounds (south-west, north-east), padding 12pt.
    public static let conusSouthWest = (latitude: 24.4, longitude: -125.0)
    public static let conusNorthEast = (latitude: 49.5, longitude: -66.5)
    public static let cameraPaddingPoints = 12.0

    /// A load the map can use: positive rate and positive loaded miles.
    public static func isUsable(_ load: RateMapLoad) -> Bool {
        load.rateCents > 0 && load.loadedMiles > 0 && load.loadedMiles.isFinite
    }

    /// The active-direction state if it is a known US code, else nil.
    public static func state(of load: RateMapLoad, direction: RateMapDirection) -> String? {
        let raw = direction == .outbound ? load.pickupState : load.deliveryState
        guard let code = raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(),
              USStateCodes.known.contains(code)
        else { return nil }
        return code
    }

    /// First period at or after `requested` (widen order) with mapped trips; else `requested`.
    /// Android `RateMapEngine.choosePeriod` (vector op `choosePeriod`).
    public static func choosePeriod(
        requested: RateMapPeriod, mappedTrips: (RateMapPeriod) -> Int
    ) -> RateMapPeriod {
        let start = widenOrder.firstIndex(of: requested) ?? 0
        return widenOrder[start...].first { mappedTrips($0) > 0 } ?? requested
    }

    /// Calendar window identical to My numbers (vector op `periodWindow`).
    public static func window(
        _ period: RateMapPeriod,
        today: FinanceDate,
        weekStart: FinanceWeekStart,
        earliest: FinanceDate?,
        latest: FinanceDate?
    ) -> FinanceWindow {
        let kind: FinancePeriodKind
        switch period {
        case .week: kind = .week
        case .month: kind = .month
        case .quarter: kind = .quarter
        case .ytd: kind = .ytd
        case .all: kind = .all
        }
        return FinanceMetrics.window(
            kind: kind, anchor: today, step: 0, weekStart: weekStart, earliest: earliest, latest: latest
        )
    }

    /// Usable loads (rate > 0, loaded miles > 0) whose business date is in `window`.
    public static func inWindow(_ loads: [RateMapLoad], _ window: FinanceWindow) -> [RateMapLoad] {
        loads.filter { isUsable($0) && window.contains($0.businessDate) }
    }

    public static func mappedCount(
        _ loads: [RateMapLoad], direction: RateMapDirection, window: FinanceWindow
    ) -> Int {
        inWindow(loads, window).filter { state(of: $0, direction: direction) != nil }.count
    }

    /// Screen entry: picks the window (auto-widen on open), then `compute(window:)`.
    public static func compute(
        loads: [RateMapLoad],
        direction: RateMapDirection,
        period: RateMapPeriod,
        basis: RateMapMilesBasis,
        today: FinanceDate,
        weekStart: FinanceWeekStart,
        autoWiden: Bool = true
    ) -> RateMapResult {
        let dates = loads.map(\.businessDate)
        let earliest = dates.min()
        let latest = dates.max()
        func windowFor(_ item: RateMapPeriod) -> FinanceWindow {
            window(item, today: today, weekStart: weekStart, earliest: earliest, latest: latest)
        }
        let shown = autoWiden
            ? choosePeriod(requested: period) { mappedCount(loads, direction: direction, window: windowFor($0)) }
            : period
        var result = compute(loads: loads, direction: direction, basis: basis, window: windowFor(shown))
        result.period = shown
        result.widenedFrom = shown == period ? nil : period
        result.hasNoLoads = !loads.contains(where: isUsable)
        return result
    }

    /// Shared core (vector op `compute`): every usable load in `window`, grouped by the direction's state.
    public static func compute(
        loads: [RateMapLoad],
        direction: RateMapDirection,
        basis: RateMapMilesBasis,
        window: FinanceWindow
    ) -> RateMapResult {
        let inPeriod = inWindow(loads, window)
        let rows = inPeriod.compactMap { load in state(of: load, direction: direction).map { (load, $0) } }

        let gross = rows.reduce(Int64(0)) { $0 + $1.0.rateCents }
        let loaded = rows.reduce(0.0) { $0 + $1.0.loadedMiles }
        let deadhead = rows.reduce(0.0) { $0 + max(0, $1.0.deadheadMiles) }
        let rpmAll = FinanceMetrics.perMileCents(gross, miles: loaded + deadhead)
        let rpmLoaded = FinanceMetrics.perMileCents(gross, miles: loaded)
        let avg = basis == .allMiles ? rpmAll : rpmLoaded

        var order: [String] = []
        var groups: [String: [RateMapLoad]] = [:]
        for (load, code) in rows {
            if groups[code] == nil { order.append(code) }
            groups[code, default: []].append(load)
        }
        let states = order.map { code in
            stat(code: code, loads: groups[code] ?? [], basis: basis, avg: avg)
        }.sorted { lhs, rhs in
            if lhs.trips != rhs.trips { return lhs.trips > rhs.trips }
            if lhs.grossCents != rhs.grossCents { return lhs.grossCents > rhs.grossCents }
            return lhs.code < rhs.code
        }
        return RateMapResult(
            period: .month,
            widenedFrom: nil,
            window: window,
            mappedTrips: rows.count,
            excludedCount: inPeriod.count - rows.count,
            grossCents: gross,
            loadedMiles: loaded,
            allMiles: loaded + deadhead,
            rpmAllCents: rpmAll,
            rpmLoadedCents: rpmLoaded,
            avgRpmCents: avg,
            states: states,
            hasNoLoads: inPeriod.isEmpty
        )
    }

    /// Grade from trip count and $/mi vs average, all in integer cents.
    public static func grade(trips: Int, rpmCents: Int64?, avgCents: Int64?) -> RateMapGrade {
        if trips <= 0 { return .noData }
        if trips < minTrips { return .lowData }
        guard let rpm = rpmCents, let avg = avgCents, avg > 0 else { return .average }
        if rpm * 100 >= avg * 107 { return .above }
        if rpm * 100 <= avg * 93 { return .below }
        return .average
    }

    /// Newest first trips for one state in the shown window.
    public static func recentTrips(
        loads: [RateMapLoad],
        result: RateMapResult,
        direction: RateMapDirection,
        code: String,
        limit: Int = 12
    ) -> [RateMapTrip] {
        let window = result.window
        let rows = inWindow(loads, window).filter { state(of: $0, direction: direction) == code }
        return rows.sorted { lhs, rhs in
            lhs.businessDate != rhs.businessDate ? lhs.businessDate > rhs.businessDate : lhs.id < rhs.id
        }.prefix(limit).map { load in
            RateMapTrip(
                id: load.id,
                date: load.businessDate,
                fromState: state(of: load, direction: .outbound),
                toState: state(of: load, direction: .inbound),
                rpmAllCents: FinanceMetrics.perMileCents(load.rateCents, miles: load.allMiles),
                rpmLoadedCents: FinanceMetrics.perMileCents(load.rateCents, miles: load.loadedMiles)
            )
        }
    }

    private static func stat(
        code: String, loads: [RateMapLoad], basis: RateMapMilesBasis, avg: Int64?
    ) -> RateMapStateStat {
        let gross = loads.reduce(Int64(0)) { $0 + $1.rateCents }
        let loaded = loads.reduce(0.0) { $0 + $1.loadedMiles }
        let all = loads.reduce(0.0) { $0 + $1.loadedMiles } + loads.reduce(0.0) { $0 + max(0, $1.deadheadMiles) }
        let rpmAll = FinanceMetrics.perMileCents(gross, miles: all)
        let rpmLoaded = FinanceMetrics.perMileCents(gross, miles: loaded)
        let rpm = basis == .allMiles ? rpmAll : rpmLoaded
        var delta = 0
        if let rpm, let avg, avg != 0 {
            delta = Int(FinanceMetrics.divHalfAway((rpm - avg) * 100, avg))
        }
        return RateMapStateStat(
            code: code,
            trips: loads.count,
            grossCents: gross,
            loadedMiles: loaded,
            allMiles: all,
            rpmAllCents: rpmAll,
            rpmLoadedCents: rpmLoaded,
            rpmCents: rpm,
            deltaPercent: delta,
            grade: grade(trips: loads.count, rpmCents: rpm, avgCents: avg)
        )
    }
}
