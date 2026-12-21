import SwiftUI

/// Text for paycheck cards, the hero card and exports.
enum PaycheckFormat {

    static func weekRange(_ week: WeekRef, trucking: TruckingWeek) -> String {
        guard let start = trucking.startDate(of: week), let end = trucking.endDate(of: week) else {
            return String(localized: "analytics.weekTick \(week.weekNumber)")
        }
        return DateUtils.shortDay(start) + " – " + DateUtils.shortDay(end)
    }

    static func periodTitle(
        _ period: PaycheckPeriod,
        offset: Int,
        trucking: TruckingWeek,
        now: Date = Date()
    ) -> String {
        let range = PaycheckLedger.interval(for: period, offset: offset, now: now, trucking: trucking)
        let start = range?.lowerBound ?? now
        let calendar = trucking.calendar
        let year = String(calendar.component(.year, from: start))
        switch period {
        case .all:
            return String(localized: "paycheck.period.title.all")
        case .ytd:
            return offset == 0 ? String(localized: "paycheck.period.title.ytd \(year)") : year
        case .month:
            return DateUtils.string(start, template: "MMMMyyyy")
        case .quarter:
            let quarter = (calendar.component(.month, from: start) - 1) / 3 + 1
            return String(localized: "paycheck.period.title.quarter \(quarter) \(year)")
        case .week:
            let week = trucking.week(for: start)
            let days = weekRange(week, trucking: trucking)
            return String(localized: "paycheck.period.title.week \(week.weekNumber) \(days)")
        }
    }

    static func label(_ period: PaycheckPeriod) -> LocalizedStringKey {
        switch period {
        case .ytd: "paycheck.period.ytd"
        case .month: "paycheck.period.month"
        case .quarter: "paycheck.period.quarter"
        case .week: "paycheck.period.week"
        case .all: "paycheck.period.all"
        }
    }

    /// `Gross $5,320 · Ded −$1,139 · 2,640 mi · $1.58/mi`, only the parts that exist.
    static func metrics(_ paycheck: Paycheck) -> String? {
        var parts: [String] = []
        if let gross = paycheck.grossAmount {
            parts.append(String(localized: "paycheck.metric.gross \(Formatters.money(gross))"))
        }
        if let deductions = PaycheckLedger.effectiveDeductions(paycheck.figures), deductions > 0 {
            parts.append(String(localized: "paycheck.metric.deductions \(Formatters.money(deductions))"))
        }
        if let miles = paycheck.miles, miles > 0 {
            parts.append(Formatters.miles(miles))
        }
        if let perMile = PaycheckLedger.netPerMile(net: paycheck.amount, miles: paycheck.miles) {
            parts.append(Formatters.ratePerMile(perMile))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func signedMoney(_ value: Double) -> String {
        let text = Formatters.moneyPrecise(abs(value))
        return value < 0 ? "−" + text : "+" + text
    }
}

/// YTD / Month / Quarter / Week / All, with ‹ › to step to earlier periods.
struct PaycheckPeriodBar: View {
    @Binding var period: PaycheckPeriod
    @Binding var offset: Int
    let trucking: TruckingWeek

    var body: some View {
        VStack(spacing: Spacing.tight) {
            CabinPillPicker(
                selection: $period,
                options: PaycheckPeriod.allCases.map {
                    CabinPillOption($0, title: PaycheckFormat.label($0))
                },
                accessibilityName: "paycheck.period"
            )
            .onChange(of: period) { offset = 0 }

            if period != .all {
                HStack {
                    Button { offset -= 1 } label: {
                        Image(systemName: "chevron.left")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("paycheck.period.previous")
                    Spacer()
                    Text(PaycheckFormat.periodTitle(period, offset: offset, trucking: trucking))
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestText)
                    Spacer()
                    Button { offset += 1 } label: {
                        Image(systemName: "chevron.right")
                            .frame(width: 44, height: 44)
                    }
                    .disabled(offset >= 0)
                    .accessibilityLabel("paycheck.period.next")
                }
                .foregroundStyle(Color.forestPrimary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Net for the period in gold, with gross, deductions and net per mile under it.
struct PaycheckHeroCard: View {
    let title: String
    let summary: PaycheckSummary

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack {
                Text("paycheck.summary.takeHome \(title)")
                    .font(.appCallout)
                    .foregroundStyle(Color.forestTextSecondary)
                Spacer()
                Text("paycheck.summary.count \(summary.count)")
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.forestPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.forestPrimary.opacity(0.12), in: Capsule())
            }
            Text(Formatters.moneyPrecise(summary.net))
                .font(.appNumberLarge)
                .foregroundStyle(Color.forestPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Divider().overlay(Color.forestSeparator)
            HStack(alignment: .top) {
                StatTile(title: "paycheck.gross", value: Formatters.money(summary.gross))
                StatTile(
                    title: "paycheck.deductions",
                    value: summary.deductions > 0 ? "−" + Formatters.money(summary.deductions) : Formatters.money(0),
                    tint: summary.deductions > 0 ? .forestError : .forestText
                )
                StatTile(
                    title: "paycheck.netPerMile",
                    value: summary.netPerMile.map { Formatters.ratePerMile($0) } ?? "—"
                )
            }
            if summary.missingGross > 0 {
                Text("paycheck.summary.missingGross \(summary.missingGross)")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
        .padding(Spacing.standard)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: Spacing.cardLargeRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Spacing.cardLargeRadius, style: .continuous)
                .stroke(Color.forestSeparator, lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }
}

/// A past week with no paycheck: add it, or mark the week off duty.
struct PaycheckMissingBanner: View {
    let week: WeekRef
    let moreWeeks: Int
    let loads: PaycheckWeekLoads?
    let trucking: TruckingWeek
    let onAdd: () -> Void
    let onOffDuty: () -> Void

    private var days: String { PaycheckFormat.weekRange(week, trucking: trucking) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(alignment: .top, spacing: Spacing.tight) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(Color.forestWarning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("paycheck.missing.title \(week.weekNumber) \(days)")
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestText)
                    if let loads, loads.count > 0 {
                        Text("paycheck.missing.loads \(loads.count) \(Formatters.money(loads.total))")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    if moreWeeks > 0 {
                        Text("paycheck.missing.more \(moreWeeks)")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
            }
            HStack(spacing: Spacing.tight) {
                Button("paycheck.missing.add", action: onAdd)
                    .buttonStyle(.softPrimary)
                Button("paycheck.missing.offDuty", action: onOffDuty)
                    .buttonStyle(.softSecondary)
            }
        }
        .padding(Spacing.standard)
        .background(
            Color.forestWarning.opacity(0.12),
            in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                .stroke(Color.forestWarning.opacity(0.5), lineWidth: 1)
        )
    }
}

/// One pay week: range, net, who paid and when, the loads check, and the statement figures.
struct PaycheckRow: View {
    let paycheck: Paycheck
    let check: PaycheckLoadsCheck
    let trucking: TruckingWeek

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.tight) {
                Text("analytics.weekTick \(paycheck.weekNumber)")
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.forestPrimary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.forestPrimary.opacity(0.6)))
                Text(PaycheckFormat.weekRange(paycheck.weekRef, trucking: trucking))
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
                Spacer()
                Text(Formatters.moneyPrecise(paycheck.amount))
                    .font(.appNumber)
                    .foregroundStyle(Color.forestPrimary)
            }
            HStack(spacing: Spacing.tight) {
                Text(subtitle)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                    .lineLimit(1)
                Spacer()
                PaycheckLoadsBadge(check: check, compact: true)
            }
            if let metrics = PaycheckFormat.metrics(paycheck) {
                Text(metrics)
                    .font(.appCaption.monospacedDigit())
                    .foregroundStyle(Color.forestText)
                    .padding(.horizontal, Spacing.tight)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.forestSurfaceMuted, in: RoundedRectangle(cornerRadius: Spacing.chipRadius))
            }
            if let file = paycheck.sourceFileName?.nonEmpty {
                Label(URL(fileURLWithPath: file).lastPathComponent, systemImage: "doc")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestPrimary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        let paid = String(localized: "paycheck.row.paid \(DateUtils.mediumDate(paycheck.date))")
        guard let company = paycheck.company?.nonEmpty else { return paid }
        return company + " · " + paid
    }
}

/// "Matches loads" in green, or "−$290 vs loads" in amber.
struct PaycheckLoadsBadge: View {
    let check: PaycheckLoadsCheck
    var compact = false

    var body: some View {
        switch check {
        case .matches:
            badge(Text("paycheck.loads.matches"), systemImage: "checkmark.circle.fill", tint: .forestSuccess)
        case .differs(_, _, let difference):
            badge(
                Text("paycheck.loads.diff \(PaycheckFormat.signedMoney(difference))"),
                systemImage: "exclamationmark.circle.fill",
                tint: .forestWarning
            )
        case .noGross, .noLoads:
            EmptyView()
        }
    }

    private func badge(_ text: Text, systemImage: String, tint: Color) -> some View {
        Label { text } icon: { Image(systemName: systemImage) }
            .font(compact ? .appCaptionMedium : .appCallout)
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

/// "Paycheck deleted · Undo", shown for five seconds after a delete.
struct PaycheckUndoToast: View {
    let onUndo: () -> Void

    var body: some View {
        HStack {
            Text("paycheck.deleted")
                .font(.appBodyMedium)
                .foregroundStyle(Color.forestText)
            Spacer()
            Button("paycheck.undo", action: onUndo)
                .font(.appBodyMedium)
                .foregroundStyle(Color.forestPrimary)
                .accessibilityIdentifier("paycheck.undo")
        }
        .padding(.horizontal, Spacing.standard)
        .padding(.vertical, 12)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous)
                .stroke(Color.forestSeparator, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
    }
}
