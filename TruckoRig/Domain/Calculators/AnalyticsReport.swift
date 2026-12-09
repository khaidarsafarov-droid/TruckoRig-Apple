import Foundation

/// Headings for the shared analytics text and CSV. The view fills them from the string catalog.
public struct AnalyticsExportLabels: Equatable, Sendable {
    public var appName: String
    public var title: String
    public var periodLine: String
    public var ownerLabel: String
    public var ownerName: String
    public var summarySection: String
    public var totalLoads: String
    public var totalGross: String
    public var totalMiles: String
    public var avgRpm: String
    public var avgPerLoad: String
    public var bestWeek: String
    public var financeSection: String
    public var paycheck: String
    public var diesel: String
    public var gallons: String
    public var avgPrice: String
    public var savings: String
    public var weeklySection: String
    public var routesSection: String
    public var dailySection: String
    public var weekColumn: String
    public var yearColumn: String
    public var amountColumn: String
    public var milesColumn: String
    public var loadsColumn: String
    public var routeColumn: String
    public var rpmColumn: String
    public var dayColumn: String
    public var empty: String

    public init(
        appName: String,
        title: String,
        periodLine: String,
        ownerLabel: String,
        ownerName: String,
        summarySection: String,
        totalLoads: String,
        totalGross: String,
        totalMiles: String,
        avgRpm: String,
        avgPerLoad: String,
        bestWeek: String,
        financeSection: String,
        paycheck: String,
        diesel: String,
        gallons: String,
        avgPrice: String,
        savings: String,
        weeklySection: String,
        routesSection: String,
        dailySection: String,
        weekColumn: String,
        yearColumn: String,
        amountColumn: String,
        milesColumn: String,
        loadsColumn: String,
        routeColumn: String,
        rpmColumn: String,
        dayColumn: String,
        empty: String
    ) {
        self.appName = appName
        self.title = title
        self.periodLine = periodLine
        self.ownerLabel = ownerLabel
        self.ownerName = ownerName
        self.summarySection = summarySection
        self.totalLoads = totalLoads
        self.totalGross = totalGross
        self.totalMiles = totalMiles
        self.avgRpm = avgRpm
        self.avgPerLoad = avgPerLoad
        self.bestWeek = bestWeek
        self.financeSection = financeSection
        self.paycheck = paycheck
        self.diesel = diesel
        self.gallons = gallons
        self.avgPrice = avgPrice
        self.savings = savings
        self.weeklySection = weeklySection
        self.routesSection = routesSection
        self.dailySection = dailySection
        self.weekColumn = weekColumn
        self.yearColumn = yearColumn
        self.amountColumn = amountColumn
        self.milesColumn = milesColumn
        self.loadsColumn = loadsColumn
        self.routeColumn = routeColumn
        self.rpmColumn = rpmColumn
        self.dayColumn = dayColumn
        self.empty = empty
    }
}

/// One route line in the shared report. `rpm` is already in the display unit.
public struct AnalyticsReportRoute: Equatable, Sendable {
    public var label: String
    public var gross: Double
    public var miles: Double
    public var rpm: Double
    public var loadCount: Int

    public init(label: String, gross: Double, miles: Double, rpm: Double, loadCount: Int) {
        self.label = label
        self.gross = gross
        self.miles = miles
        self.rpm = rpm
        self.loadCount = loadCount
    }
}

public struct AnalyticsReportDay: Equatable, Sendable {
    public var label: String
    public var gross: Double
    public var loadCount: Int

    public init(label: String, gross: Double, loadCount: Int) {
        self.label = label
        self.gross = gross
        self.loadCount = loadCount
    }
}

/// Converts stored miles, gallons and unit rates into the system the export headers name.
public enum AnalyticsExportUnits {
    public static func summary(_ summary: AnalyticsSummary, system: MeasurementSystem) -> AnalyticsSummary {
        AnalyticsSummary(
            totalLoads: summary.totalLoads,
            totalGross: summary.totalGross,
            totalMiles: MeasurementUnits.displayDistance(summary.totalMiles, system: system),
            avgRpm: MeasurementUnits.displayPerDistance(summary.avgRpm, system: system),
            avgPerLoad: summary.avgPerLoad,
            bestWeek: summary.bestWeek.map { week($0, system: system) }
        )
    }

    public static func finance(_ finance: PeriodFinance, system: MeasurementSystem) -> PeriodFinance {
        PeriodFinance(
            paycheckTotal: finance.paycheckTotal,
            dieselTotal: finance.dieselTotal,
            dieselGallons: MeasurementUnits.displayVolume(finance.dieselGallons, system: system),
            dieselSavings: finance.dieselSavings
        )
    }

    public static func weeks(_ weeks: [WeeklyPoint], system: MeasurementSystem) -> [WeeklyPoint] {
        weeks.map { week($0, system: system) }
    }

    private static func week(_ point: WeeklyPoint, system: MeasurementSystem) -> WeeklyPoint {
        WeeklyPoint(
            week: point.week,
            label: point.label,
            gross: point.gross,
            miles: MeasurementUnits.displayDistance(point.miles, system: system),
            loadCount: point.loadCount
        )
    }
}

/// Text and CSV bodies for the analytics share sheet (Android `AnalyticsReportBuilder`).
public enum AnalyticsReportBuilder {
    public static func readableText(
        summary: AnalyticsSummary,
        finance: PeriodFinance,
        weeks: [WeeklyPoint],
        routes: [AnalyticsReportRoute],
        days: [AnalyticsReportDay],
        labels: AnalyticsExportLabels,
        distance: (Double) -> String
    ) -> String {
        var lines: [String] = []
        lines.append("\(labels.appName) — \(labels.title)")
        lines.append(labels.periodLine)
        if let owner = ownerLine(labels) { lines.append(owner) }
        lines.append("")
        lines.append(labels.summarySection)
        lines.append("• \(labels.totalLoads): \(summary.totalLoads)")
        lines.append("• \(labels.totalGross): \(USMoneyFormat.currency(summary.totalGross))")
        lines.append("• \(labels.totalMiles): \(distance(summary.totalMiles))")
        lines.append("• \(labels.avgRpm): \(USMoneyFormat.rpmPerMile(summary.avgRpm))")
        lines.append("• \(labels.avgPerLoad): \(USMoneyFormat.currency(summary.avgPerLoad))")
        if let best = summary.bestWeek {
            let amount = USMoneyFormat.currency(best.gross)
            lines.append("• \(labels.bestWeek): \(amount) (\(best.label))")
        }
        lines.append("")
        lines.append(labels.financeSection)
        lines.append("• \(labels.paycheck): \(USMoneyFormat.currency(finance.paycheckTotal))")
        lines.append("• \(labels.diesel): \(USMoneyFormat.currency(finance.dieselTotal))")
        if finance.dieselGallons > 0 {
            let gallons = USMoneyFormat.number(finance.dieselGallons, fractionDigits: 0)
            lines.append("• \(labels.gallons): \(gallons)")
            if let price = finance.avgPricePerGallon {
                lines.append("• \(labels.avgPrice): \(USMoneyFormat.rpm(price))")
            }
        }
        if finance.dieselSavings > 0 {
            lines.append("• \(labels.savings): \(USMoneyFormat.currency(finance.dieselSavings))")
        }
        lines.append("")
        lines.append(labels.weeklySection)
        if weeks.isEmpty {
            lines.append(labels.empty)
        } else {
            for week in weeks {
                let gross = USMoneyFormat.currency(week.gross)
                lines.append("• \(week.label): \(gross) · \(distance(week.miles)) · \(week.loadCount)")
            }
        }
        lines.append("")
        lines.append(labels.routesSection)
        if routes.isEmpty {
            lines.append(labels.empty)
        } else {
            for route in routes {
                let gross = USMoneyFormat.currency(route.gross)
                let rpm = USMoneyFormat.rpmPerMile(route.rpm)
                lines.append("• \(route.label): \(gross) · \(rpm) · \(route.loadCount)")
            }
        }
        lines.append("")
        lines.append(labels.dailySection)
        if days.isEmpty {
            lines.append(labels.empty)
        } else {
            for day in days {
                lines.append("• \(day.label): \(USMoneyFormat.currency(day.gross)) · \(day.loadCount)")
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func csv(
        summary: AnalyticsSummary,
        finance: PeriodFinance,
        weeks: [WeeklyPoint],
        routes: [AnalyticsReportRoute],
        days: [AnalyticsReportDay],
        labels: AnalyticsExportLabels
    ) -> String {
        var lines: [String] = []
        lines.append("# \(labels.appName) — \(labels.title)")
        lines.append("# \(labels.periodLine)")
        if let owner = ownerLine(labels) { lines.append("# \(owner)") }
        lines.append("")
        lines.append(labels.summarySection)
        lines.append("\(csv(labels.totalLoads)),\(summary.totalLoads)")
        lines.append("\(csv(labels.totalGross)),\(plain(summary.totalGross))")
        lines.append("\(csv(labels.totalMiles)),\(plain(summary.totalMiles))")
        lines.append("\(csv(labels.avgRpm)),\(plain(summary.avgRpm))")
        lines.append("\(csv(labels.avgPerLoad)),\(plain(summary.avgPerLoad))")
        if let best = summary.bestWeek {
            lines.append("\(csv(labels.bestWeek)),\(csv(best.label)),\(plain(best.gross))")
        }
        lines.append("")
        lines.append(labels.financeSection)
        lines.append("\(csv(labels.paycheck)),\(plain(finance.paycheckTotal))")
        lines.append("\(csv(labels.diesel)),\(plain(finance.dieselTotal))")
        lines.append("\(csv(labels.gallons)),\(plain(finance.dieselGallons))")
        let price = finance.avgPricePerGallon.map(plain) ?? ""
        lines.append("\(csv(labels.avgPrice)),\(price)")
        lines.append("\(csv(labels.savings)),\(plain(finance.dieselSavings))")
        lines.append("")
        lines.append(labels.weeklySection)
        lines.append(
            [labels.weekColumn, labels.yearColumn, labels.amountColumn, labels.milesColumn, labels.loadsColumn]
                .map(csv).joined(separator: ",")
        )
        for week in weeks {
            lines.append(
                [
                    String(week.week.weekNumber),
                    String(week.week.year),
                    plain(week.gross),
                    plain(week.miles),
                    String(week.loadCount),
                ].joined(separator: ",")
            )
        }
        lines.append("")
        lines.append(labels.routesSection)
        lines.append(
            [labels.routeColumn, labels.amountColumn, labels.milesColumn, labels.rpmColumn, labels.loadsColumn]
                .map(csv).joined(separator: ",")
        )
        for route in routes {
            lines.append(
                [csv(route.label), plain(route.gross), plain(route.miles), plain(route.rpm), String(route.loadCount)]
                    .joined(separator: ",")
            )
        }
        lines.append("")
        lines.append(labels.dailySection)
        lines.append([labels.dayColumn, labels.amountColumn, labels.loadsColumn].map(csv).joined(separator: ","))
        for day in days {
            lines.append([csv(day.label), plain(day.gross), String(day.loadCount)].joined(separator: ","))
        }
        return "\u{FEFF}" + lines.joined(separator: "\n")
    }

    public static func fileName(slug: String, format: String, now: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyyMMdd_HHmm"
        let stamp = formatter.string(from: now)
        let safe = slug.lowercased().map { character -> Character in
            if character.isLetter || character.isNumber || character == "_" { return character }
            return "_"
        }
        return "TruckoRig_MyNumbers_\(String(safe))_\(stamp).\(format)"
    }

    private static func ownerLine(_ labels: AnalyticsExportLabels) -> String? {
        let name = labels.ownerName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        return "\(labels.ownerLabel): \(name)"
    }

    private static func plain(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private static func csv(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
