import StoreKit
import SwiftUI
import UIKit

/// About: version (tap to copy), quick actions, a searchable Quick Guide in four groups with links
/// into the screens it describes, and the legal links. Same structure as the Android About screen.
struct AboutView: View {

    @Environment(\.requestReview) private var requestReview
    @State private var query = ""
    @State private var expanded: Set<AboutGuide.Group> = []
    @State private var copied = false
    @State private var showingWhatsNew = false

    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }

    var body: some View {
        List {
            header
            quickActions
            guideSearch
            ForEach(AboutGuide.Group.allCases) { group in
                let articles = AboutGuide.articles(in: group, matching: query)
                if !articles.isEmpty {
                    guideSection(group, articles: articles)
                }
            }
            if noGuideMatches {
                Section {
                    Text("about.guide.noMatches")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                .listRowBackground(Color.forestCard)
            }
            legal
        }
        .scrollContentBackground(.hidden)
        .forestBackground()
        .navigationTitle("screen.about")
        .sheet(isPresented: $showingWhatsNew) {
            AboutWhatsNewSheet()
        }
    }

    private var noGuideMatches: Bool {
        !query.isEmpty && AboutGuide.Group.allCases.allSatisfy { AboutGuide.articles(in: $0, matching: query).isEmpty }
    }

    private var header: some View {
        Section {
            VStack(spacing: 8) {
                Image(systemName: "truck.box.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(Color.brandGoldInk)
                    .accessibilityHidden(true)
                Text(verbatim: "TruckoRig")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                Button {
                    UIPasteboard.general.string = versionInfo
                    copied = true
                } label: {
                    Text(String(localized: "about.version.tap \(version)"))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestPrimary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("qa.about.version")
                .accessibilityHint(Text("about.version.copyHint"))
                if copied {
                    Text("about.version.copied")
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
                Text("about.intro")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .listRowBackground(Color.forestCard)
    }

    /// Copied on an explicit tap only: "TruckoRig 1.6.5 (7) • iOS 18.4".
    private var versionInfo: String {
        "TruckoRig \(version) • iOS \(UIDevice.current.systemVersion)"
    }

    private var quickActions: some View {
        Section("about.quickActions") {
            Button {
                showingWhatsNew = true
            } label: {
                SettingsRowLabel(title: "about.whatsNew.title", systemImage: "sparkles")
            }
            .accessibilityIdentifier("qa.about.whatsNew")
            NavigationLink {
                ImprovementFeedbackView()
            } label: {
                SettingsRowLabel(title: "improve.title", systemImage: "envelope")
            }
            .accessibilityIdentifier("qa.about.feedback")
            SupportContactRow()
            Button {
                requestReview()
            } label: {
                SettingsRowLabel(title: "improve.rate.button", systemImage: "star")
            }
            .accessibilityIdentifier("qa.about.rate")
        }
        .listRowBackground(Color.forestCard)
    }

    private var guideSearch: some View {
        Section("about.guide.title") {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color.forestTextSecondary)
                    .accessibilityHidden(true)
                TextField("about.guide.search", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .accessibilityIdentifier("qa.about.search")
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.forestTextSecondary)
                    .accessibilityLabel("action.clear")
                }
            }
            .frame(minHeight: 44)
        }
        .listRowBackground(Color.forestCard)
    }

    /// Collapsed by default; opens by itself while searching.
    private func guideSection(_ group: AboutGuide.Group, articles: [AboutGuide.Article]) -> some View {
        Section {
            DisclosureGroup(isExpanded: expansion(group)) {
                ForEach(articles) { article in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(article.title)
                            .font(.appBodyMedium)
                            .foregroundStyle(Color.forestText)
                        Text(article.body)
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let link = article.link {
                            NavigationLink {
                                AboutGuideDestination(link: link)
                            } label: {
                                Text(String(localized: "about.guide.open \(article.shortTitle)"))
                                    .font(.appCaptionMedium)
                                    .foregroundStyle(Color.forestPrimary)
                            }
                            .accessibilityIdentifier("qa.about.open.\(article.id)")
                        }
                    }
                    .padding(.vertical, 4)
                }
            } label: {
                Text(String(localized: "about.guide.group \(group.title) \(articles.count)"))
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.forestText)
            }
            .tint(Color.forestPrimary)
            .accessibilityIdentifier("qa.about.group.\(group.rawValue)")
        }
        .listRowBackground(Color.forestCard)
    }

    private func expansion(_ group: AboutGuide.Group) -> Binding<Bool> {
        Binding(
            get: { !query.isEmpty || expanded.contains(group) },
            set: { isOpen in
                if isOpen { expanded.insert(group) } else { expanded.remove(group) }
            }
        )
    }

    private var legal: some View {
        Section("about.legal") {
            LegalDocumentLinks()
            NavigationLink {
                LicenseNoticesView()
            } label: {
                Text("about.licenses")
            }
        }
        .listRowBackground(Color.forestCard)
    }
}

/// The Quick Guide: the same 15 articles as before, in four groups, each with an optional link to its screen.
enum AboutGuide {
    enum Group: String, CaseIterable, Identifiable, Hashable {
        case loads, money, documents, setup

        var id: String { rawValue }

        var title: String {
            switch self {
            case .loads: return String(localized: "about.group.loads")
            case .money: return String(localized: "about.group.money")
            case .documents: return String(localized: "about.group.documents")
            case .setup: return String(localized: "about.group.setup")
            }
        }
    }

    enum Link: Hashable {
        case tool(JournalTool)
        case goal, widget, backup, telegram, settings
    }

    struct Article: Identifiable {
        let id: String
        let group: Group
        let title: String
        let body: String
        let link: Link?

        /// "5. Diesel" → "Diesel" for the Open button.
        var shortTitle: String {
            guard let dot = title.firstIndex(of: "."), title[..<dot].allSatisfy(\.isNumber) else { return title }
            return title[title.index(after: dot)...].trimmingCharacters(in: .whitespaces)
        }
    }

    static var all: [Article] {
        [
            Article(id: "loads", group: .loads, title: String(localized: "about.loads.title"),
                    body: String(localized: "about.loads.body"), link: nil),
            Article(id: "home", group: .loads, title: String(localized: "about.home.title"),
                    body: String(localized: "about.home.body"), link: nil),
            Article(id: "dispute", group: .loads, title: String(localized: "about.dispute.title"),
                    body: String(localized: "about.dispute.body"), link: nil),
            Article(id: "telegram", group: .loads, title: String(localized: "about.telegram.title"),
                    body: String(localized: "about.telegram.body"), link: .telegram),
            Article(id: "goal", group: .money, title: String(localized: "about.goal.title"),
                    body: String(localized: "about.goal.body"), link: .goal),
            Article(id: "diesel", group: .money, title: String(localized: "about.diesel.title"),
                    body: String(localized: "about.diesel.body"), link: .tool(.diesel)),
            Article(id: "paycheck", group: .money, title: String(localized: "about.paycheck.title"),
                    body: String(localized: "about.paycheck.body"), link: .tool(.paycheck)),
            Article(id: "tax", group: .money, title: String(localized: "about.tax.title"),
                    body: String(localized: "about.tax.body"), link: .tool(.tax)),
            Article(id: "reports", group: .money, title: String(localized: "about.reports.title"),
                    body: String(localized: "about.reports.body"), link: .tool(.analytics)),
            Article(id: "docs", group: .documents, title: String(localized: "about.docs.title"),
                    body: String(localized: "about.docs.body"), link: .tool(.gallery)),
            Article(id: "maintenance", group: .documents, title: String(localized: "about.maintenance.title"),
                    body: String(localized: "about.maintenance.body"), link: .tool(.maintenance)),
            Article(id: "map", group: .documents, title: String(localized: "about.map.title"),
                    body: String(localized: "about.map.body"), link: .tool(.map)),
            Article(id: "widget", group: .setup, title: String(localized: "about.widget.title"),
                    body: String(localized: "about.widget.body"), link: .widget),
            Article(id: "backup", group: .setup, title: String(localized: "about.backup.title"),
                    body: String(localized: "about.backup.body"), link: .backup),
            Article(id: "settings", group: .setup, title: String(localized: "about.settings.title"),
                    body: String(localized: "about.settings.body"), link: .settings),
        ]
    }

    static func articles(in group: Group, matching query: String) -> [Article] {
        all.filter { $0.group == group && GalleryRules.matches(query: query, fields: [$0.title, $0.body]) }
    }
}

/// Short list of what changed in this update.
struct AboutWhatsNewSheet: View {
    @Environment(\.dismiss) private var dismiss

    private struct Item: Identifiable {
        let symbol: String
        let text: LocalizedStringKey
        var id: String { symbol }
    }

    private let items: [Item] = [
        Item(symbol: "gearshape", text: "about.whatsNew.settings"),
        Item(symbol: "photo.on.rectangle", text: "about.whatsNew.gallery"),
        Item(symbol: "envelope", text: "about.whatsNew.feedback"),
        Item(symbol: "book", text: "about.whatsNew.guide"),
    ]

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    Label {
                        Text(item.text)
                            .font(.appBody)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: item.symbol)
                            .foregroundStyle(Color.brandGoldInk)
                            .accessibilityHidden(true)
                    }
                    .listRowBackground(Color.forestCard)
                }
            }
            .scrollContentBackground(.hidden)
            .forestBackground()
            .navigationTitle("about.whatsNew.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Where an "Open … →" link in the guide goes.
struct AboutGuideDestination: View {
    let link: AboutGuide.Link

    var body: some View {
        switch link {
        case .tool(let tool): JournalToolScreen(tool: tool)
        case .goal: WeeklyGoalView()
        case .widget: WidgetSettingsView()
        case .backup: SettingsBackupPage()
        case .telegram: SettingsTelegramPage()
        case .settings: SettingsView()
        }
    }
}

/// DM Sans, Roboto, GRDB, SQLCipher, and the Maps terms, read from the app bundle.
struct LicenseNoticesView: View {
    private var notice: String {
        let names = ["NOTICE", "DMSans-OFL", "Roboto-LICENSE"]
        let parts = names.compactMap { name -> String? in
            guard let url = Bundle.main.url(forResource: name, withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return nil }
            return text
        }
        if parts.count == names.count {
            return parts.joined(separator: "\n\n")
        }
        return String(localized: "about.licenses.missing")
    }

    var body: some View {
        ScrollView {
            Text(notice)
                .font(.body)
                .foregroundStyle(Color.forestText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(Spacing.standard)
        }
        .forestBackground()
        .navigationTitle("about.licenses")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The one support address, opened in the system mail app.
struct SupportContactRow: View {
    var body: some View {
        LabeledContent("about.support") {
            Link(
                ImprovementFeedbackMail.supportEmail,
                destination: URL(string: "mailto:\(ImprovementFeedbackMail.supportEmail)")!
            )
        }
    }
}
