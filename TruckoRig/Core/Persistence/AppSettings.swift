import Foundation
import Observation
import WidgetKit

/// Driver preferences, stored in `UserDefaults`.
///
/// Keys are namespaced by store so a one-time Apple→local migration can copy goal and week
/// settings without colliding with a leftover empty local profile.
@Observable
final class AppSettings {

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let widgetDefaults: UserDefaults?

    /// App Group suite for the widget. The sideload build has no group entitlement, so settings
    /// stay in the standard defaults.
    static var widgetSuite: UserDefaults? {
        #if SIDELOAD
        nil
        #else
        UserDefaults(suiteName: WidgetBridge.appGroup)
        #endif
    }
    private(set) var scope: AccountScope

    init(
        scope: AccountScope = .local,
        defaults: UserDefaults = .standard,
        widgetDefaults: UserDefaults? = AppSettings.widgetSuite
    ) {
        self.defaults = defaults
        self.widgetDefaults = widgetDefaults
        self.scope = scope
        self.weeklyGoal = Self.read(defaults, scope, .weeklyGoal, default: 0)
        self.language = Self.readEnum(defaults, scope, .language, default: .system)
        self.weekStart = Self.readEnum(defaults, scope, .weekStart, default: .sunday)
        self.dieselWeekStart = Self.readEnum(defaults, scope, .dieselWeekStart, default: .sunday)
        self.reduceMotion = Self.read(defaults, scope, .reduceMotion, default: false)
        self.soundEnabled = Self.read(defaults, scope, .soundEnabled, default: true)
        self.vibrationEnabled = Self.read(defaults, scope, .vibrationEnabled, default: true)
        self.themeMode = Self.readThemeMode(defaults, scope)
        self.oledDark = Self.read(defaults, scope, .oledDark, default: false)
        self.rpmMinProfit = Self.read(defaults, scope, .rpmMinProfit, default: RPMThresholds.default.minProfit)
        self.rpmTargetProfit = Self.read(defaults, scope, .rpmTargetProfit, default: RPMThresholds.default.targetProfit)
        self.notifyMissingWeek = Self.read(defaults, scope, .notifyMissingWeek, default: true)
        self.notifyMaintenance = Self.read(defaults, scope, .notifyMaintenance, default: true)
        self.quietHoursEnabled = Self.read(defaults, scope, .quietHoursEnabled, default: false)
        self.quietStartMinutes = Self.readQuietMinutes(defaults, scope, start: true)
        self.quietEndMinutes = Self.readQuietMinutes(defaults, scope, start: false)
        let lastRun = Self.read(defaults, scope, .smartNotificationLastRun, default: 0.0)
        self.smartNotificationLastRun = lastRun > 0 ? Date(timeIntervalSince1970: lastRun) : nil
        self.missingNotifiedWeek = Self.read(defaults, scope, .missingNotifiedWeek, default: "")
        self.paycheckOffDutyWeeks = Self.read(defaults, scope, .paycheckOffDutyWeeks, default: [String]())
        self.rateMapPrefs = RateMapPrefs(
            direction: RateMapDirection(key: Self.read(defaults, scope, .rateMapDirection, default: "")),
            period: RateMapPeriod(key: Self.read(defaults, scope, .rateMapPeriod, default: "")),
            milesBasis: RateMapMilesBasis(key: Self.read(defaults, scope, .rateMapMilesBasis, default: "")),
            selectedState: Self.read(defaults, scope, .rateMapSelectedState, default: "")
        )
        self.odometerCalibration = Self.readCalibration(defaults, scope)
        self.onboardingComplete = Self.read(defaults, scope, .onboardingComplete, default: false)
        self.appLockEnabled = Self.read(defaults, scope, .appLockEnabled, default: false)
        if UITestLaunch.showsOnboarding {
            self.onboardingComplete = false
            self.appLockEnabled = false
        } else if UITestLaunch.isEnabled {
            self.onboardingComplete = true
            self.appLockEnabled = false
        }
        self.explicitMeasurementSystem = UnitPreferenceStore(
            defaults: widgetDefaults ?? defaults,
            explicitKey: Self.explicitUnitKey(scope)
        ).explicit
        mirrorThemeToWidget(reloadWidget: false)
        publishResolvedMeasurementSystem(reloadWidget: false)
        AppLocale.apply(language)
    }

    // MARK: - Values

    var weeklyGoal: Double { didSet { write(.weeklyGoal, weeklyGoal) } }
    /// Android `app_theme_mode`. Defaults to system.
    var themeMode: AppThemeMode {
        didSet {
            write(.themeMode, themeMode.rawValue)
            mirrorThemeToWidget(reloadWidget: true)
        }
    }
    /// Android `oled_dark`. Kept when Light is selected; applied only while the cabin is dark.
    var oledDark: Bool { didSet { write(.oledDark, oledDark) } }
    var language: AppLanguage {
        didSet {
            write(.language, language.rawValue)
            AppLocale.apply(language)
            publishResolvedMeasurementSystem(reloadWidget: true)
        }
    }
    /// Set only when the driver taps Miles or Kilometers. `nil` follows the language.
    private(set) var explicitMeasurementSystem: MeasurementSystem?
    var weekStart: WeekStartDay { didSet { write(.weekStart, weekStart.rawValue) } }
    /// Android `diesel_week_start_day`. Defaults to Sunday, separate from the load week.
    var dieselWeekStart: WeekStartDay { didSet { write(.dieselWeekStart, dieselWeekStart.rawValue) } }
    /// Skips decorative motion. Combined with the system Reduce Motion setting.
    var reduceMotion: Bool { didSet { write(.reduceMotion, reduceMotion) } }
    /// Android `feedback_sound_enabled`: sound on load add and at the goal.
    var soundEnabled: Bool { didSet { write(.soundEnabled, soundEnabled) } }
    /// Android `feedback_vibration_enabled`: short haptic tap.
    var vibrationEnabled: Bool { didSet { write(.vibrationEnabled, vibrationEnabled) } }
    var rpmMinProfit: Double { didSet { write(.rpmMinProfit, rpmMinProfit) } }
    var rpmTargetProfit: Double { didSet { write(.rpmTargetProfit, rpmTargetProfit) } }
    var onboardingComplete: Bool { didSet { write(.onboardingComplete, onboardingComplete) } }
    /// Face ID / Touch ID / passcode lock. Off by default; only turned on after a successful check.
    var appLockEnabled: Bool { didSet { write(.appLockEnabled, appLockEnabled) } }

    /// Android `notifyMissingWeek`, default on.
    var notifyMissingWeek: Bool { didSet { write(.notifyMissingWeek, notifyMissingWeek) } }
    /// Android `notifyMaintenance`, default on.
    var notifyMaintenance: Bool { didSet { write(.notifyMaintenance, notifyMaintenance) } }
    var quietHoursEnabled: Bool { didSet { write(.quietHoursEnabled, quietHoursEnabled) } }
    /// Minutes from midnight (0...1439), like Android `quiet_hours_start_min`.
    var quietStartMinutes: Int { didSet { write(.quietStartMinutes, QuietHours.normalize(quietStartMinutes)) } }
    var quietEndMinutes: Int { didSet { write(.quietEndMinutes, QuietHours.normalize(quietEndMinutes)) } }
    var smartNotificationLastRun: Date? {
        didSet {
            let key = Self.storageKey(scope, .smartNotificationLastRun)
            if let smartNotificationLastRun {
                defaults.set(smartNotificationLastRun.timeIntervalSince1970, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
    }
    /// `year-Wweek` of the previous trucking week already handed to UserNotifications.
    var missingNotifiedWeek: String { didSet { write(.missingNotifiedWeek, missingNotifiedWeek) } }
    /// Week-start days (`yyyy-MM-dd`) marked "Off duty" on the paycheck screen. Sorted, unique.
    var paycheckOffDutyWeeks: [String] {
        didSet { write(.paycheckOffDutyWeeks, paycheckOffDutyWeeks) }
    }
    /// Rate map choices (per account; backup `rateMapPrefs`).
    var rateMapPrefs: RateMapPrefs {
        didSet {
            write(.rateMapDirection, rateMapPrefs.direction.key)
            write(.rateMapPeriod, rateMapPrefs.period.key)
            write(.rateMapMilesBasis, rateMapPrefs.milesBasis.key)
            write(.rateMapSelectedState, rateMapPrefs.selectedState ?? "")
        }
    }
    /// Tax profile saved by the stage-1 build (UserDefaults), before it moved to the `tax_profile`
    /// table. `nil` when nothing was ever saved here.
    var legacyTaxSettings: TaxSettings? {
        let type = Self.read(defaults, scope, .taxDriverType, default: "")
        let status = Self.read(defaults, scope, .taxFilingStatus, default: "")
        let allow = defaults.object(forKey: Self.storageKey(scope, .taxAllowNetFallback)) as? Bool
        if type.isEmpty && status.isEmpty && allow == nil { return nil }
        return TaxSettings(
            driverType: DriverType(key: type),
            filingStatus: FilingStatus(key: status),
            allowNetFallback: allow
        )
    }

    func clearLegacyTaxSettings() {
        for key in [Key.taxDriverType, .taxFilingStatus, .taxAllowNetFallback] {
            defaults.removeObject(forKey: Self.storageKey(scope, key))
        }
    }
    /// ТО "Update odometer": the truck's real reading and when it was typed.
    var odometerCalibration: OdometerCalibration? {
        didSet {
            let valueKey = Self.storageKey(scope, .odometerCalibrationValue)
            let atKey = Self.storageKey(scope, .odometerCalibrationAt)
            if let odometerCalibration {
                defaults.set(odometerCalibration.value, forKey: valueKey)
                defaults.set(odometerCalibration.at, forKey: atKey)
            } else {
                defaults.removeObject(forKey: valueKey)
                defaults.removeObject(forKey: atKey)
            }
        }
    }

    // MARK: - Derived

    var rpmThresholds: RPMThresholds {
        RPMThresholds(minProfit: rpmMinProfit, targetProfit: rpmTargetProfit)
    }

    var truckingWeek: TruckingWeek {
        TruckingWeek(weekStart: weekStart)
    }

    var dieselWeek: TruckingWeek {
        TruckingWeek(weekStart: dieselWeekStart)
    }

    /// Miles unless the driver picked a unit, or has not picked one and the language is French.
    var measurementSystem: MeasurementSystem {
        UnitPreference.resolve(explicit: explicitMeasurementSystem, languageCode: activeLanguageCode)
    }

    /// Records a manual choice in the App Group. Language changes do not clear it.
    func chooseMeasurementSystem(_ system: MeasurementSystem) {
        explicitMeasurementSystem = system
        UnitPreferenceStore(
            defaults: widgetDefaults ?? defaults,
            explicitKey: Self.explicitUnitKey(scope)
        ).setExplicit(system)
        publishResolvedMeasurementSystem(reloadWidget: true)
    }

    private var activeLanguageCode: String {
        UnitPreference.languageCode(
            appLanguageRaw: language.rawValue,
            preferredLanguages: Locale.preferredLanguages
        )
    }

    static func explicitUnitKey(_ scope: AccountScope) -> String {
        "truckorig.\(scope.storeKey).unit.explicit"
    }

    private func publishResolvedMeasurementSystem(reloadWidget: Bool) {
        let resolved = measurementSystem
        (widgetDefaults ?? defaults).set(resolved.rawValue, forKey: UnitPreference.resolvedKey)
        if reloadWidget {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetBridge.kind)
        }
    }

    var hasStoredThemeMode: Bool {
        defaults.object(forKey: Self.storageKey(scope, .themeMode)) != nil
    }

    var hasStoredOledDark: Bool {
        defaults.object(forKey: Self.storageKey(scope, .oledDark)) != nil
    }

    /// Delete all data: every preference of this store back to its first-launch value, and the
    /// app returns to onboarding.
    func resetToDefaults() {
        let prefix = "truckorig.\(scope.storeKey)."
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            defaults.removeObject(forKey: key)
        }
        weeklyGoal = 0
        themeMode = .system
        language = .system
        weekStart = .sunday
        dieselWeekStart = .sunday
        reduceMotion = false
        soundEnabled = true
        vibrationEnabled = true
        oledDark = false
        appLockEnabled = false
        rpmMinProfit = RPMThresholds.default.minProfit
        rpmTargetProfit = RPMThresholds.default.targetProfit
        notifyMissingWeek = true
        notifyMaintenance = true
        quietHoursEnabled = false
        quietStartMinutes = QuietHours.defaultStartMinutes
        quietEndMinutes = QuietHours.defaultEndMinutes
        smartNotificationLastRun = nil
        missingNotifiedWeek = ""
        paycheckOffDutyWeeks = []
        rateMapPrefs = RateMapPrefs()
        clearLegacyTaxSettings()
        odometerCalibration = nil
        onboardingComplete = false
    }

    // MARK: - Storage

    private enum Key: String {
        case weeklyGoal
        case themeMode = "app_theme_mode"
        case oledDark = "oled_dark"
        case language
        case weekStart
        case dieselWeekStart = "diesel_week_start_day"
        case reduceMotion = "reduce_motion"
        case soundEnabled = "feedback_sound_enabled"
        case vibrationEnabled = "feedback_vibration_enabled"
        case rpmMinProfit
        case rpmTargetProfit
        case notifyMissingWeek
        case notifyMaintenance
        case quietHoursEnabled
        /// Older builds stored whole hours under these keys; read once as a fallback.
        case quietStartHour
        case quietEndHour
        case quietStartMinutes
        case quietEndMinutes
        case smartNotificationLastRun
        case missingNotifiedWeek
        case paycheckOffDutyWeeks = "paycheck_off_duty_weeks"
        case taxDriverType = "tax_driver_type"
        case taxFilingStatus = "tax_filing_status"
        case taxAllowNetFallback = "tax_allow_net_fallback"
        case rateMapDirection = "rate_map_direction"
        case rateMapPeriod = "rate_map_period"
        case rateMapMilesBasis = "rate_map_miles_basis"
        case rateMapSelectedState = "rate_map_selected_state"
        case odometerCalibrationValue = "odometer_calibration_value"
        case odometerCalibrationAt = "odometer_calibration_at"
        case onboardingComplete
        case appLockEnabled = "app_lock_enabled"
    }

    private static func storageKey(_ scope: AccountScope, _ key: Key) -> String {
        "truckorig.\(scope.storeKey).\(key.rawValue)"
    }

    private func write(_ key: Key, _ value: Any) {
        defaults.set(value, forKey: Self.storageKey(scope, key))
    }

    private static func read<T>(_ defaults: UserDefaults, _ scope: AccountScope, _ key: Key, default fallback: T) -> T {
        defaults.object(forKey: storageKey(scope, key)) as? T ?? fallback
    }

    /// Exact minute keys win. Otherwise the older whole-hour key is converted, so an upgrade keeps 22:00.
    private static func readQuietMinutes(_ defaults: UserDefaults, _ scope: AccountScope, start: Bool) -> Int {
        let exact = defaults.object(forKey: storageKey(scope, start ? .quietStartMinutes : .quietEndMinutes)) as? Int
        if let exact { return QuietHours.normalize(exact) }
        let legacy = defaults.object(forKey: storageKey(scope, start ? .quietStartHour : .quietEndHour)) as? Int
        if let legacy { return QuietHours.fromLegacyStorage(legacy) }
        return start ? QuietHours.defaultStartMinutes : QuietHours.defaultEndMinutes
    }

    private static func readCalibration(_ defaults: UserDefaults, _ scope: AccountScope) -> OdometerCalibration? {
        let stored = defaults.object(forKey: storageKey(scope, .odometerCalibrationValue)) as? NSNumber
        guard let value = stored?.int64Value, value > 0
        else { return nil }
        let at = (defaults.object(forKey: storageKey(scope, .odometerCalibrationAt)) as? NSNumber)?.int64Value ?? 0
        return OdometerCalibration(value: value, at: at)
    }

    private static func readThemeMode(_ defaults: UserDefaults, _ scope: AccountScope) -> AppThemeMode {
        guard let raw = defaults.object(forKey: storageKey(scope, .themeMode)) as? Int else { return .system }
        return AppThemeMode.fromOrdinal(raw)
    }

    /// The widget extension cannot see this process's standard defaults, so the ordinal is copied
    /// to the App Group under the Android key. OLED is not copied: the Android widget ignores it.
    private func mirrorThemeToWidget(reloadWidget: Bool) {
        guard let widgetDefaults else { return }
        widgetDefaults.set(themeMode.rawValue, forKey: AppThemeMode.dataStoreKey)
        // Launch republishes the snapshot, which reloads the widget. A later theme change does not.
        if reloadWidget {
            WidgetCenter.shared.reloadTimelines(ofKind: WidgetBridge.kind)
        }
    }

    private static func readEnum<T: RawRepresentable>(
        _ defaults: UserDefaults,
        _ scope: AccountScope,
        _ key: Key,
        default fallback: T
    ) -> T where T.RawValue == String {
        guard let raw = defaults.string(forKey: storageKey(scope, key)) else { return fallback }
        return T(rawValue: raw) ?? fallback
    }
}
