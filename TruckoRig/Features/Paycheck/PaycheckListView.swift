import QuickLook
import SwiftUI
import UIKit

/// Settlements received: period tabs, a summary card, missing weeks, and one card per pay week.
struct PaycheckListView: View {

    @Environment(AppState.self) private var appState

    @State private var period: PaycheckPeriod = .ytd
    @State private var offset = 0
    @State private var adding: PaycheckAddRequest?
    @State private var detail: Paycheck?
    @State private var pendingDelete: Paycheck?
    @State private var undo: PaycheckUndo?
    @State private var exportFile: PaycheckExportFile?
    @State private var pdfPreview: PDFPreviewItem?
    @State private var errorMessage: String?
    @State private var preview: PaycheckPreview?

    private var trucking: TruckingWeek { appState.settings.truckingWeek }
    private var paychecks: [Paycheck] { appState.catalog.paychecks }

    private var visible: [Paycheck] {
        let ids = Set(
            PaycheckLedger.filter(paychecks.map(\.figures), period: period, offset: offset, trucking: trucking)
                .map(\.id)
        )
        return paychecks
            .filter { ids.contains($0.id.uuidString) }
            .sorted { lhs, rhs in
                lhs.weekRef == rhs.weekRef ? lhs.date > rhs.date : lhs.weekRef > rhs.weekRef
            }
    }

    private var loadsByWeek: [WeekRef: PaycheckWeekLoads] {
        PaycheckWeekLoads.group(appState.catalog.loads)
    }

    private var missing: [WeekRef] {
        PaycheckLedger.missingWeeks(
            paid: paychecks.map(\.weekRef),
            offDuty: Set(appState.settings.paycheckOffDutyWeeks),
            trucking: trucking
        )
    }

    var body: some View {
        let rows = visible
        let loads = loadsByWeek
        List {
            if paychecks.isEmpty {
                EmptyStateView(
                    systemImage: "dollarsign.circle",
                    title: "paycheck.empty.title",
                    message: "paycheck.empty.message",
                    actionTitle: "paycheck.add",
                    action: { adding = PaycheckAddRequest() }
                )
                .listRowBackground(Color.clear)
            } else {
                Section {
                    PaycheckPeriodBar(period: $period, offset: $offset, trucking: trucking)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                Section {
                    PaycheckHeroCard(
                        title: PaycheckFormat.periodTitle(period, offset: offset, trucking: trucking),
                        summary: PaycheckLedger.summary(rows.map(\.figures))
                    )
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                if let week = missing.first {
                    Section {
                        PaycheckMissingBanner(
                            week: week,
                            moreWeeks: missing.count - 1,
                            loads: loads[week],
                            trucking: trucking,
                            onAdd: { addMissing(week) },
                            onOffDuty: { markOffDuty(week) }
                        )
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if rows.isEmpty {
                    Text("paycheck.period.empty")
                        .font(.appCallout)
                        .foregroundStyle(Color.forestTextSecondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, Spacing.section)
                        .listRowBackground(Color.clear)
                }

                ForEach(rows) { paycheck in
                    Button { detail = paycheck } label: {
                        PaycheckRow(
                            paycheck: paycheck,
                            check: check(paycheck, loads: loads),
                            trucking: trucking
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("paycheck.detail.hint"))
                    .listRowBackground(Color.forestCard)
                    .swipeActions {
                        Button(role: .destructive) { pendingDelete = paycheck } label: {
                            Label("action.delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .forestBackground()
        .safeAreaInset(edge: .bottom) { bottomBar }
        .navigationTitle("screen.paycheck")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { export(.csv) } label: {
                        Label("paycheck.export.csv", systemImage: "tablecells")
                    }
                    Button { export(.pdf) } label: {
                        Label("paycheck.export.pdf", systemImage: "doc.richtext")
                    }
                } label: {
                    Label("paycheck.export", systemImage: "square.and.arrow.up")
                }
                .disabled(rows.isEmpty)
                .accessibilityLabel("paycheck.export")
            }
        }
        .sheet(item: $adding) { request in
            PaycheckEditorView(paycheck: nil, dateSeed: request.date)
        }
        .sheet(item: $detail) { paycheck in
            PaycheckDetailView(
                paycheck: paycheck,
                check: check(paycheck, loads: loads),
                onDelete: { delete(paycheck) }
            )
        }
        .sheet(item: $exportFile) { file in
            ShareSheet(items: [file.url])
        }
        .sheet(item: $pdfPreview) { item in
            PDFSharePreviewSheet(item: item)
        }
        .sheet(item: $preview) { item in
            PaycheckQuickLookSheet(url: item.url)
        }
        .confirmationDialog(
            "paycheck.delete.title",
            isPresented: .isPresented($pendingDelete),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { paycheck in
            Button("action.delete", role: .destructive) { delete(paycheck) }
            Button("action.cancel", role: .cancel) {}
        } message: { _ in
            Text("paycheck.delete.message")
        }
        .alert(
            "error.title",
            isPresented: .isPresented($errorMessage),
            actions: { Button("action.ok") {} },
            message: { Text(errorMessage ?? "") }
        )
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        VStack(spacing: Spacing.tight) {
            if let undo {
                PaycheckUndoToast(onUndo: { restore(undo) })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            HStack {
                Spacer()
                Button { adding = PaycheckAddRequest() } label: {
                    Label("paycheck.add.short", systemImage: "plus")
                        .font(.appBodyMedium)
                        .foregroundStyle(Color.forestOnPrimary)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 14)
                        .background(Color.forestPrimary, in: Capsule())
                        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                }
                .accessibilityLabel("paycheck.add")
                .accessibilityIdentifier("paycheck.add")
            }
        }
        .padding(.horizontal, Spacing.standard)
        .padding(.bottom, Spacing.tight)
    }

    // MARK: - Actions

    private func check(_ paycheck: Paycheck, loads: [WeekRef: PaycheckWeekLoads]) -> PaycheckLoadsCheck {
        let week = loads[paycheck.weekRef]
        return PaycheckLedger.reconcile(
            gross: paycheck.grossAmount,
            loadsTotal: week?.total ?? 0,
            loadsCount: week?.count ?? 0
        )
    }

    private func addMissing(_ week: WeekRef) {
        adding = PaycheckAddRequest(date: PaycheckDates.defaultPayDate(for: week, trucking: trucking))
    }

    private func markOffDuty(_ week: WeekRef) {
        guard let key = PaycheckOffDuty.key(for: week, trucking: trucking) else { return }
        var weeks = Set(appState.settings.paycheckOffDutyWeeks)
        weeks.insert(key)
        appState.settings.paycheckOffDutyWeeks = weeks.sorted()
    }

    private func delete(_ paycheck: Paycheck) {
        let copy = paycheck.copy()
        do {
            try appState.financeRepository().delete(paycheck)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        let token = UUID()
        withAnimation { undo = PaycheckUndo(paycheck: copy, token: token) }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(PaycheckUndo.seconds))
            if undo?.token == token {
                withAnimation { undo = nil }
            }
        }
    }

    private func restore(_ pending: PaycheckUndo) {
        do {
            try appState.financeRepository().restore(pending.paycheck)
        } catch {
            errorMessage = error.localizedDescription
        }
        withAnimation { undo = nil }
    }

    private func export(_ format: PaycheckExportFormat) {
        let figures = visible.map(\.figures)
        let title = PaycheckFormat.periodTitle(period, offset: offset, trucking: trucking)
        let week = trucking
        let system = appState.settings.measurementSystem
        if format == .pdf {
            let sheetTitle = String(localized: "paycheck.export.pdf.title")
            Task {
                let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                    Result {
                        try PaycheckExport.write(
                            figures,
                            format: .pdf,
                            title: title,
                            trucking: week,
                            system: system
                        ).url
                    }
                }.value
                switch result {
                case .success(let url):
                    pdfPreview = PDFPreviewItem(url: url, title: sheetTitle)
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
            return
        }
        do {
            exportFile = try PaycheckExport.write(
                figures,
                format: format,
                title: title,
                trucking: week,
                system: system
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// "+ Add" (optionally for a missing week, with its pay date already filled in).
struct PaycheckAddRequest: Identifiable {
    let id = UUID()
    var date: Date?
}

/// A deleted paycheck that Undo can still put back.
struct PaycheckUndo {
    static let seconds = 5
    let paycheck: Paycheck
    let token: UUID
}

/// Loads logged for one pay week.
struct PaycheckWeekLoads: Equatable {
    var count: Int
    var total: Double

    static func group(_ loads: [Load]) -> [WeekRef: PaycheckWeekLoads] {
        var result: [WeekRef: PaycheckWeekLoads] = [:]
        for load in loads {
            let key = WeekRef(weekNumber: load.weekNumber, year: load.year)
            var entry = result[key] ?? PaycheckWeekLoads(count: 0, total: 0)
            entry.count += 1
            entry.total += load.totalRate
            result[key] = entry
        }
        return result
    }
}

struct PaycheckPreview: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// Full-screen settlement preview. Swipe down follows the finger and springs back if cancelled.
struct PaycheckQuickLookSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        PaycheckQuickLook(url: url)
            .ignoresSafeArea()
            .cabinDragDismiss { dismiss() }
    }
}

/// Opens a saved settlement photo or PDF.
struct PaycheckQuickLook: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}
