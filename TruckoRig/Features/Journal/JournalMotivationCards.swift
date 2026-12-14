import SwiftUI

/// "Quick setup" checklist shown until the first load is saved (home-screen contract section 5).
/// Four steps, starting at "0 of 4": add the first load, set a weekly goal, log a fuel stop, add your name.
struct ActivationChecklistCard: View {
    var profileComplete: Bool
    var hasGoal: Bool
    var hasDiesel: Bool
    var onClose: () -> Void = {}

    private struct Row: Identifiable {
        var id: String
        var title: LocalizedStringKey
        var done: Bool
    }

    private var rows: [Row] {
        [
            Row(id: "load", title: "home.checklist.load", done: false),
            Row(id: "goal", title: "journal.checklist.goal", done: hasGoal),
            Row(id: "diesel", title: "journal.checklist.diesel", done: hasDiesel),
            Row(id: "name", title: "journal.checklist.profile", done: profileComplete),
        ]
    }

    private var doneCount: Int { rows.filter(\.done).count }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(spacing: 8) {
                Text("home.checklist.title")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                Text(verbatim: String(localized: "home.checklist.progress \(doneCount) \(rows.count)"))
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.forestPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.forestSurfaceMuted, in: Capsule())
                    .accessibilityIdentifier("qa.checklist.progress")
                Spacer(minLength: 8)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.forestTextSecondary)
                        .minimumHitTarget()
                }
                .accessibilityLabel("action.close")
                .accessibilityIdentifier("qa.checklist.close")
            }
            ProgressView(value: Double(doneCount), total: Double(rows.count))
                .tint(Color.forestPrimary)
                .accessibilityHidden(true)
            ForEach(rows) { row in
                Label(row.title, systemImage: row.done ? "checkmark.circle.fill" : "circle")
                    .font(.appBody)
                    .foregroundStyle(row.done ? Color.forestSuccess : Color.forestText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(row.title))
                    .accessibilityValue(row.done ? Text("home.checklist.done") : Text("home.checklist.notDone"))
            }
        }
        .padding(Spacing.standard)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
        .accessibilityIdentifier("qa.checklist")
    }
}

/// One-line checklist after the first load: "Quick setup · 2 of 4 · Next: Log a fuel stop".
/// Hidden at 4 of 4 or after the close button.
struct ActivationChecklistBanner: View {
    var profileComplete: Bool
    var hasGoal: Bool
    var hasDiesel: Bool
    var onClose: () -> Void

    private var steps: [(LocalizedStringKey, Bool)] {
        [
            ("home.checklist.load", true),
            ("journal.checklist.goal", hasGoal),
            ("journal.checklist.diesel", hasDiesel),
            ("journal.checklist.profile", profileComplete),
        ]
    }

    var doneCount: Int { steps.filter(\.1).count }
    var isComplete: Bool { doneCount == steps.count }

    private var nextTitle: LocalizedStringKey? {
        steps.first(where: { !$0.1 })?.0
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checklist")
                .foregroundStyle(Color.forestPrimary)
                .accessibilityHidden(true)
            HStack(spacing: 4) {
                Text("home.checklist.title")
                Text(verbatim: "·")
                Text(verbatim: String(localized: "home.checklist.progress \(doneCount) \(steps.count)"))
                if let nextTitle {
                    Text(verbatim: "·")
                    Text("home.checklist.next")
                    Text(nextTitle)
                }
            }
            .font(.appCaptionMedium)
            .foregroundStyle(Color.forestText)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.forestTextSecondary)
                    .minimumHitTarget()
            }
            .accessibilityLabel("action.close")
            .accessibilityIdentifier("qa.checklist.close")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.forestCard, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("qa.checklist.banner")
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
            Text("home.welcome.message")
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
            Button(action: onAdd) {
                Label("home.welcome.paste", systemImage: "doc.on.clipboard")
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestPrimary)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("qa.journal.welcomePaste")
        }
        .frame(maxWidth: .infinity)
        .padding(Spacing.standard)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// Empty result inside a journal that has loads (contract section 5):
/// search: "No matching loads" + "Clear search"; filter: "No loads in Last week" + "Show This week" + "Add load".
struct JournalNoResultsCard: View {
    let isSearch: Bool
    let periodName: String
    var onClearSearch: () -> Void
    var onShowThisWeek: () -> Void
    var onAdd: () -> Void

    var body: some View {
        VStack(spacing: Spacing.tight) {
            Image(systemName: isSearch ? "magnifyingglass" : "calendar")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Color.forestPrimary)
                .accessibilityHidden(true)
            if isSearch {
                Text("home.noSearch.title")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                Text("home.noSearch.message")
                    .font(.appBody)
                    .foregroundStyle(Color.forestTextSecondary)
                    .multilineTextAlignment(.center)
                Button("home.search.clear", action: onClearSearch)
                    .buttonStyle(.softPrimary)
                    .accessibilityIdentifier("journal.noResults.reset")
            } else {
                Text(verbatim: String(localized: "home.noFilter.title \(periodName)"))
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                    .multilineTextAlignment(.center)
                Text("home.noFilter.message")
                    .font(.appBody)
                    .foregroundStyle(Color.forestTextSecondary)
                    .multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button("home.noFilter.showThisWeek", action: onShowThisWeek)
                        .buttonStyle(.softPrimary)
                        .accessibilityIdentifier("journal.noResults.reset")
                    Button("journal.addLoad", action: onAdd)
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestPrimary)
                        .accessibilityIdentifier("qa.journal.noResultsAdd")
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(Spacing.standard)
        .background(Color.forestCard, in: RoundedRectangle(cornerRadius: Spacing.cardRadius, style: .continuous))
    }
}
