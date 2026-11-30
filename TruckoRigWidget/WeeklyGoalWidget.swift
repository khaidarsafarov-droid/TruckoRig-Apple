import SwiftUI
import WidgetKit

/// Weekly goal on the home screen, with camera, scanner and diesel deep links.
struct WeeklyGoalWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetBridge.kind, provider: WeeklyGoalProvider()) { entry in
            let appearance = WidgetAppearance.load()
            WeeklyGoalWidgetView(snapshot: entry.snapshot, appearance: appearance)
                .containerBackground(for: .widget) {
                    Color.forestCard
                }
                .environment(\.locale, WidgetLocale.current)
                .preferredColorScheme(WidgetTheme.colorScheme(appearance))
        }
        .configurationDisplayName(Text("app.name"))
        .description(Text("widget.goal.description"))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
        .contentMarginsDisabled()
    }
}

struct WeeklyGoalEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetGoalSnapshot?
}

/// Reads the snapshot the app publishes to the shared App Group.
///
/// Refreshes hourly as a fallback. The app reloads this timeline itself whenever a load or the
/// weekly goal changes, so the numbers do not wait for the hour.
struct WeeklyGoalProvider: TimelineProvider {

    func placeholder(in context: Context) -> WeeklyGoalEntry {
        WeeklyGoalEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (WeeklyGoalEntry) -> Void) {
        AppLocale.applyStoredWidgetLanguage()
        let snapshot = context.isPreview ? .placeholder : WidgetBridge.load()
        completion(WeeklyGoalEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WeeklyGoalEntry>) -> Void) {
        AppLocale.applyStoredWidgetLanguage()
        let entry = WeeklyGoalEntry(date: Date(), snapshot: WidgetBridge.load())
        let nextRefresh = Date().addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

/// Widget theme wins when the driver pinned light or dark. Otherwise the app theme is used.
enum WidgetTheme {
    static func colorScheme(_ appearance: WidgetAppearance) -> ColorScheme? {
        switch appearance.pinnedColorScheme {
        case .light: return .light
        case .dark: return .dark
        case nil: return AppThemeMode.widgetColorScheme()
        }
    }
}

/// The widget process keeps running across timeline reloads, so the locale is read again here.
private enum WidgetLocale {
    static var current: Locale {
        AppLocale.applyStoredWidgetLanguage()
        return AppLocale.locale
    }
}

#Preview(as: .systemSmall) {
    WeeklyGoalWidget()
} timeline: {
    WeeklyGoalEntry(date: .now, snapshot: .placeholder)
}

#Preview(as: .systemMedium) {
    WeeklyGoalWidget()
} timeline: {
    WeeklyGoalEntry(date: .now, snapshot: .placeholder)
}
