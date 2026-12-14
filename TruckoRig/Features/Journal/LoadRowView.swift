import SwiftUI

/// One trip in the journal list.
struct LoadRowView: View {
    let load: Load
    var thresholds: RPMThresholds = .default

    @Environment(AppState.self) private var appState

    private var system: MeasurementSystem { appState.settings.measurementSystem }

    private var band: RPMBand {
        guard !load.isCancelled, load.drivenMiles > 0 else { return .unknown }
        let rpm = load.totalRate / load.drivenMiles
        if rpm < thresholds.minProfit { return .low }
        if rpm < thresholds.targetProfit { return .acceptable }
        return .good
    }

    private var bandBackground: Color {
        switch band {
        case .good: return .successContainer
        case .acceptable: return .warningContainer
        case .low, .unknown: return .dangerContainer
        }
    }

    private var levelName: String {
        switch band {
        case .good: return String(localized: "rpm.level.good")
        case .acceptable: return String(localized: "rpm.level.ok")
        case .low: return String(localized: "rpm.level.low")
        case .unknown: return ""
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(alignment: .firstTextBaseline) {
                Text(load.tripId)
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.forestTextSecondary)
                if load.isActiveDispute {
                    Label("load.dispute", systemImage: "exclamationmark.bubble")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Color.forestWarning)
                        .accessibilityLabel("load.dispute")
                }
                Spacer()
                Text(DateUtils.shortDay(load.date))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }

            Text(load.route)
                .font(.appBodyMedium)
                .foregroundStyle(Color.forestText)
                .lineLimit(2)

            HStack(spacing: Spacing.standard) {
                Text(Formatters.moneyPrecise(load.totalRate))
                    .font(.appNumber)
                    .foregroundStyle(Color.forestText)

                Text(Formatters.miles(load.totalMiles, system: system))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)

                Spacer()

                if load.isCancelled {
                    LoadCancelledBadge(tonu: load.totalRate)
                } else {
                    Text(Formatters.ratePerMile(load.ratePerMile, system: system))
                        .font(.appCaptionMedium)
                        .foregroundStyle(band.tint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(bandBackground, in: Capsule())
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        let pieces = [
            load.tripId,
            load.route,
            Formatters.moneyPrecise(load.totalRate),
            load.isCancelled
                ? String(localized: "load.cancel.badge")
                : [levelName, Formatters.ratePerMile(load.ratePerMile, system: system)]
                    .filter { !$0.isEmpty }
                    .joined(separator: ", "),
        ]
        return pieces.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// Week header with the week's gross, miles and load count, preceded by a month caption on the
/// first week of each month.
struct WeekHeaderView: View {
    let section: JournalSection

    @Environment(AppState.self) private var appState

    var body: some View {
        let system = appState.settings.measurementSystem
        VStack(alignment: .leading, spacing: 6) {
            if let monthMarker = section.monthMarker {
                Text(monthMarker)
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                    .padding(.top, 8)
            }

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: section.shortLabel ?? section.label)
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.forestText)
                    Text(verbatim: weekSummary)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                Spacer()
                Text(Formatters.money(section.totals.totalRate))
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.forestPrimary)
            }
        }
        .textCase(nil)
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// "3 loads · 1,005 mi" (contract section 6); the gross sits on the right.
    private var weekSummary: String {
        let system = appState.settings.measurementSystem
        return String(
            localized: """
                journal.week.summary \(section.loads.count) \
                \(Formatters.miles(section.totals.totalMiles, system: system))
                """
        )
    }
}
