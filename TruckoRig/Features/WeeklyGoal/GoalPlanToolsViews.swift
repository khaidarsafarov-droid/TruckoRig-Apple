import SwiftUI

/// Days marked "off / 34h reset", stored on the device as `yyyy-MM-dd` (Android `GoalPlanPrefs.offDays`).
enum GoalOffDays {
    static func parse(_ raw: String, calendar: Calendar) -> Set<Date> {
        Set(raw.split(separator: ",").compactMap { date(String($0), calendar: calendar) })
    }

    /// Toggles `day` and drops marks older than ten weeks so the list never grows.
    static func toggling(_ day: Date, in raw: String, today: Date, calendar: Calendar) -> String {
        let keepFrom = calendar.date(byAdding: .day, value: -70, to: calendar.startOfDay(for: today)) ?? today
        var days = parse(raw, calendar: calendar).filter { $0 >= keepFrom }
        let start = calendar.startOfDay(for: day)
        if days.contains(start) {
            days.remove(start)
        } else {
            days.insert(start)
        }
        return days.sorted().map { key($0, calendar: calendar) }.joined(separator: ",")
    }

    private static func key(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private static func date(_ key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

/// "What load do I need?": remaining ÷ work days left → miles at a rate, plus a broker offer check.
struct GoalLoadNeedCard: View {
    let remaining: Double
    let workDaysLeft: Int
    let weekRate: Double?
    let measurement: MeasurementSystem

    @State private var rate: Double?
    @State private var offer = ""

    private var shownRate: Double { rate ?? weekRate ?? GoalPlanTools.defaultRatePerMile }

    var body: some View {
        SoftCard {
            Text("goal.need.title")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            Text(String(localized: "goal.need.summary \(Formatters.money(remaining)) \(workDaysLeft)"))
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            if let need = GoalPlanTools.loadNeed(
                remaining: remaining,
                workDaysLeft: workDaysLeft,
                ratePerMile: shownRate
            ) {
                let miles = Formatters.miles(Double(need.milesOneLoad), system: measurement)
                let perMile = Formatters.ratePerMile(need.ratePerMile, system: measurement)
                Text(String(localized: "goal.need.oneLoad \(miles) \(perMile)"))
                    .font(.appCallout)
                    .foregroundStyle(Color.forestText)
                Text(String(localized: "goal.need.twoLoads \(Formatters.money(need.perLoadIfTwo))"))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            Text(String(localized: "goal.need.rate \(Formatters.ratePerMile(shownRate, system: measurement))"))
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Slider(value: Binding(get: { shownRate }, set: { rate = $0 }), in: 1.5...4.5, step: 0.05)
                .tint(Color.brandGold)
                .accessibilityLabel(Text("goal.need.title"))
            SoftTextField(title: "goal.need.offer", text: $offer, keyboard: .decimalPad)
            if let amount = WeeklyGoalInput.parseGoalAmount(offer), amount > 0 {
                let left = GoalPlanTools.leftAfterOffer(remaining: remaining, offer: amount)
                let verdict = left > 0
                    ? String(localized: "goal.need.offerLeft \(Formatters.money(left))")
                    : String(localized: "goal.need.offerCloses")
                Text(verdict)
                    .font(.appCaptionMedium)
                    .foregroundStyle(left > 0 ? Color.forestText : Color.brandGoldInk)
            }
        }
        .onChange(of: offer) { _, newValue in
            let sanitized = WeeklyGoalInput.sanitize(newValue)
            if sanitized != newValue { offer = sanitized }
        }
    }
}

struct GoalStreakChip: View {
    let weeks: Int

    var body: some View {
        if weeks >= 2 {
            Label(String(localized: "goal.streak \(weeks)"), systemImage: "star.fill")
                .font(.appCaptionMedium)
                .foregroundStyle(Color.brandGoldInk)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .overlay(Capsule().stroke(Color.brandGold, lineWidth: 1))
        }
    }
}

/// Loads behind one day of the plan, and the day-off switch.
struct GoalDayLoadsPanel: View {
    let loads: [Load]
    let isOff: Bool
    let onToggleOff: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if loads.isEmpty {
                Text("goal.day.noLoads")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            ForEach(loads, id: \.id) { load in
                HStack {
                    Text(title(load))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestText)
                        .lineLimit(1)
                    Spacer()
                    Text(Formatters.money(load.totalRate))
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.forestText)
                }
            }
            Button(action: onToggleOff) {
                Label(
                    isOff ? LocalizedStringKey("goal.day.markWork") : LocalizedStringKey("goal.day.markOff"),
                    systemImage: isOff ? "sun.max" : "moon.zzz"
                )
            }
            .font(.appCaptionMedium)
            .foregroundStyle(Color.brandGoldInk)
        }
        .padding(.leading, 40)
        .padding(.bottom, 6)
    }

    private func title(_ load: Load) -> String {
        let from = (load.pointA ?? "").trimmingCharacters(in: .whitespaces)
        let to = (load.pointB ?? "").trimmingCharacters(in: .whitespaces)
        if !from.isEmpty, !to.isEmpty { return "\(from) → \(to)" }
        let one = from.isEmpty ? to : from
        return one.isEmpty ? load.tripId : one
    }
}
