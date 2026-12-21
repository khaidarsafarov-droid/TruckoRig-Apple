import SwiftUI

/// Goal header (Gemini Goal review P1, Android #571): whole dollars, a gold ring, the
/// ahead/behind verdict, a tap-to-edit goal amount, the goal-met badge and the loads line.
struct GoalHeroCard: View {
    let progress: WeeklyGoalProgress
    let measurement: MeasurementSystem
    let onEdit: () -> Void
    /// Gross / after-diesel switch and breakeven; nil keeps the plain gross header.
    var basis: GoalHeroBasis?
    var streakWeeks = 0
    /// Free plan: no ahead/behind verdict (the schedule is a Premium tool).
    var premium = true

    var body: some View {
        SoftCard {
            if GoalHeadline.isGoalMet(progress) || streakWeeks >= 2 {
                HStack(spacing: Spacing.tight) {
                    if GoalHeadline.isGoalMet(progress) {
                        GoalMetBadge()
                    }
                    GoalStreakChip(weeks: streakWeeks)
                }
            }
            if let basis {
                GoalBasisHeader(basis: basis)
            }
            HStack(spacing: Spacing.section) {
                GoalProgressRing(progress: progress, breakevenFraction: breakevenFraction)
                    .frame(width: 132, height: 132)
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    Text(Formatters.money(progress.currentGross))
                        .font(.appNumberLarge)
                        .foregroundStyle(Color.forestText)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    // One-thumb edit: the goal amount itself opens the editor.
                    Button(action: onEdit) {
                        Text("goal.of \(Formatters.money(progress.targetAmount))")
                            .underline()
                    }
                    .buttonStyle(.plain)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestText)
                    .frame(minHeight: 48, alignment: .leading)
                    .accessibilityHint(Text("goal.edit"))
                    if premium, let verdict = verdictText {
                        Text(verdict)
                            .font(.appCaptionMedium)
                            .foregroundStyle(verdictTint)
                    }
                }
            }
            if let basis {
                GoalBasisFooter(basis: basis, earned: progress.currentGross, onSetup: onEdit)
            }
            // RPM is always on gross, whatever the header basis.
            GoalContextLine(progress: basis?.grossProgress ?? progress, measurement: measurement)
        }
    }

    /// Hollow gold dot on the ring. Hidden without Premium or without weekly fixed costs.
    private var breakevenFraction: Double? {
        guard premium, progress.targetAmount > 0, let basis else { return nil }
        let mode = basis.mode.wrappedValue
        guard let mark = GoalNetMath.breakeven(
            earned: progress.currentGross,
            fixedCosts: basis.fixedCosts,
            weekDiesel: basis.weekDiesel,
            mode: mode
        ), mark.threshold > 0 else { return nil }
        let raw = mark.threshold / progress.targetAmount
        guard raw > 0 else { return nil }
        return min(0.97, max(0.03, raw))
    }

    private var verdict: GoalVerdict { GoalHeadline.verdict(progress) }

    private var verdictText: String? {
        let amount = Formatters.money(verdict.amount)
        switch verdict.kind {
        case .ahead: return String(localized: "goal.verdict.ahead \(amount)")
        case .behind: return String(localized: "goal.verdict.behind \(amount)")
        case .onPace: return String(localized: "goal.verdict.onPace")
        case .met: return String(localized: "goal.overGoal.amount \(amount)")
        case .none: return nil
        }
    }

    private var verdictTint: Color {
        switch verdict.kind {
        case .met, .ahead: return .brandGoldInk
        case .behind, .onPace, .none: return .forestText
        }
    }
}

/// `Loads: 3 · 3,150 mi · $2.60/mi` under the header, from numbers the week already has.
struct GoalContextLine: View {
    let progress: WeeklyGoalProgress
    let measurement: MeasurementSystem

    var body: some View {
        if progress.loadsCount > 0 {
            let rate = GoalHeadline.ratePerMile(gross: progress.currentGross, miles: progress.totalMiles)
            let miles = Formatters.miles(progress.totalMiles, system: measurement)
            let rpm = rate.map { Formatters.ratePerMile($0, system: measurement) } ?? "—"
            Text(String(localized: "goal.context.line \(progress.loadsCount) \(miles) \(rpm)"))
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
                .padding(.top, 4)
        }
    }
}

struct GoalMetBadge: View {
    var body: some View {
        Label("goal.status.met", systemImage: "checkmark.seal.fill")
            .font(.appCaptionMedium)
            .foregroundStyle(Color.goldOnGold)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.brandGold))
    }
}

/// No goal yet: show what the week already earned and offer three one-tap goals from last week.
struct GoalEmptyCard: View {
    let progress: WeeklyGoalProgress
    let suggestions: [Double]
    let lastWeekGross: Double
    let measurement: MeasurementSystem
    let onPick: (Double) -> Void
    let onCustom: () -> Void

    var body: some View {
        SoftCard {
            Text("goal.empty.soFar")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Text(Formatters.money(progress.currentGross))
                .font(.appNumberLarge)
                .foregroundStyle(Color.forestText)
            GoalContextLine(progress: progress, measurement: measurement)
            Text("goal.empty.title")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
                .padding(.top, Spacing.tight)
            if lastWeekGross > 0 {
                Text(String(localized: "goal.empty.source \(Formatters.money(lastWeekGross))"))
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            HStack {
                ForEach(suggestions.prefix(3), id: \.self) { amount in
                    Button(GoalHeadline.compactGoal(amount)) { onPick(amount) }
                        .buttonStyle(.softPrimary)
                }
            }
            Button("goal.empty.custom", action: onCustom)
                .buttonStyle(.softSecondary)
            Text("goal.empty.hint")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
    }
}

/// Header basis bundle (Android `GoalHeroBasis`).
struct GoalHeroBasis {
    var mode: Binding<GoalViewMode>
    var weekDiesel: Double
    var fixedCosts: Double
    /// Gross-basis progress, for the "gross − diesel" line and the loads line.
    var grossProgress: WeeklyGoalProgress
    /// Week Est. Operating Net, set in "After all costs" mode.
    var weekNet: Double?
}

/// "Gross | After diesel" switch and the earned label above the amount.
struct GoalBasisHeader: View {
    let basis: GoalHeroBasis

    var body: some View {
        CabinPillPicker(
            selection: basis.mode,
            options: [
                CabinPillOption(GoalViewMode.gross, title: "goal.basis.gross"),
                CabinPillOption(GoalViewMode.afterDiesel, title: "goal.basis.afterDiesel"),
                CabinPillOption(GoalViewMode.afterAllCosts, title: "goal.basis.afterAllCosts"),
            ],
            accessibilityName: "goal.basis"
        )
        .frame(minHeight: 48)
        Text(earnedLabel)
            .font(.appCaption)
            .foregroundStyle(Color.forestTextSecondary)
    }

    private var earnedLabel: LocalizedStringKey {
        switch basis.mode.wrappedValue {
        case .gross: return "goal.earned.gross"
        case .afterDiesel: return "goal.earned.afterDiesel"
        case .afterAllCosts: return "goal.earned.afterAllCosts"
        }
    }
}

/// "Gross $X − diesel $Y" in after-diesel mode, then breakeven or a one-tap setup link.
struct GoalBasisFooter: View {
    let basis: GoalHeroBasis
    let earned: Double
    let onSetup: () -> Void

    var body: some View {
        let mode = basis.mode.wrappedValue
        if mode == .afterDiesel {
            let gross = Formatters.money(basis.grossProgress.currentGross)
            let diesel = Formatters.money(basis.weekDiesel)
            Text(String(localized: "goal.grossMinusDiesel \(gross) \(diesel)"))
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
        if mode == .afterAllCosts {
            let gross = basis.grossProgress.currentGross
            let costs = max(0, gross - (basis.weekNet ?? gross))
            Text(String(localized: "goal.grossMinusCosts \(Formatters.money(gross)) \(Formatters.money(costs))"))
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Text("goal.afterAllCosts.fixedHint")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
        }
        if let breakeven = GoalNetMath.breakeven(
            earned: earned,
            fixedCosts: basis.fixedCosts,
            weekDiesel: basis.weekDiesel,
            mode: mode
        ) {
            Text(breakevenText(breakeven))
                .font(.appCaptionMedium)
                .foregroundStyle(breakeven.reached ? Color.brandGoldInk : Color.forestText)
        } else {
            Button(action: onSetup) {
                Text("goal.breakeven.setup").underline()
            }
            .buttonStyle(.plain)
            .font(.appCaption)
            .foregroundStyle(Color.forestText)
            .frame(minHeight: 48, alignment: .leading)
        }
    }

    private func breakevenText(_ breakeven: GoalBreakeven) -> String {
        let threshold = Formatters.money(breakeven.threshold)
        if breakeven.reached {
            return String(localized: "goal.breakeven.reached \(threshold)")
        }
        return String(localized: "goal.breakeven.left \(Formatters.money(breakeven.left)) \(threshold)")
    }
}
