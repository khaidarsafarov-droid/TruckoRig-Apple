import SwiftUI

/// Goal header (Gemini Goal review P1, Android #571): whole dollars, a gold ring, the
/// ahead/behind verdict, a tap-to-edit goal amount, the goal-met badge and the loads line.
struct GoalHeroCard: View {
    let progress: WeeklyGoalProgress
    let measurement: MeasurementSystem
    let onEdit: () -> Void

    var body: some View {
        SoftCard {
            if GoalHeadline.isGoalMet(progress) {
                GoalMetBadge()
            }
            HStack(spacing: Spacing.section) {
                GoalProgressRing(progress: progress)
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
                    .accessibilityHint(Text("goal.edit"))
                    if let verdict = verdictText {
                        Text(verdict)
                            .font(.appCaptionMedium)
                            .foregroundStyle(verdictTint)
                    }
                }
            }
            GoalContextLine(progress: progress, measurement: measurement)
        }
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
