import SwiftUI

/// Next steps until the first load is saved. Android `HomeUxMotivators`.
/// The file name is not `HomeMotivation.swift`: Xcode names the object file after the
/// basename, and the domain file already uses that name.
struct ActivationChecklistCard: View {
    var profileComplete: Bool
    var hasGoal: Bool
    var hasDiesel: Bool

    private var checklist: ActivationChecklist {
        ActivationChecklist.build(
            profileComplete: profileComplete,
            hasLoad: false,
            hasWeeklyGoal: hasGoal,
            hasDiesel: hasDiesel
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text("journal.checklist.title")
                .font(.appHeadline)
            ProgressView(value: checklist.progress)
                .tint(Color.forestPrimary)
            ForEach(Array(checklist.steps.enumerated()), id: \.offset) { _, item in
                Label(title(item.step), systemImage: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.appBody)
                    .foregroundStyle(item.done ? Color.forestSuccess : Color.forestText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(Spacing.standard)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
    }

    private func title(_ step: ActivationChecklist.Step) -> LocalizedStringKey {
        switch step {
        case .account: return "journal.checklist.account"
        case .profile: return "journal.checklist.profile"
        case .firstLoad: return "journal.checklist.load"
        case .weeklyGoal: return "journal.checklist.goal"
        case .firstDiesel: return "journal.checklist.diesel"
        }
    }

}

/// Free-version prompt after seven days. Android `Day7SurveyBanner`.
struct Day7SurveyBanner: View {
    var onSubscribe: () -> Void
    var onEnough: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text("premium.survey.title")
                .font(.appHeadline)
            Text("premium.survey.body")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Button("premium.survey.subscribe", action: onSubscribe)
                .buttonStyle(.softPrimary)
            Button("premium.survey.enough", action: onEnough)
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestTextSecondary)
        }
        .padding(Spacing.standard)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
    }
}

/// Welcome card shown when the journal has no loads yet: one clear way to add the first load.
struct JournalWelcomeCard: View {
    var onAdd: () -> Void

    var body: some View {
        VStack(spacing: Spacing.tight) {
            Image(systemName: "truck.box")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(Color.forestPrimary)
                .accessibilityHidden(true)
            Text("home.welcome.title")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
                .multilineTextAlignment(.center)
            Text("journal.empty.message")
                .font(.appBody)
                .foregroundStyle(Color.forestTextSecondary)
                .multilineTextAlignment(.center)
            Button(action: onAdd) {
                Label("home.welcome.add", systemImage: "plus")
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestOnPrimary)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 48)
                    .background(Color.forestPrimary, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            .accessibilityIdentifier("journal.addLoad")
        }
        .frame(maxWidth: .infinity)
        .padding(Spacing.standard)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}
