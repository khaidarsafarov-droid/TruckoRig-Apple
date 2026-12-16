import SwiftUI

/// Full trip card: route, money, stops, penalties and attached media.
struct LoadDetailView: View {

    private let loadID: UUID
    private let fallback: Load

    init(load: Load) {
        loadID = load.id
        fallback = load
    }

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var isEditing = false
    @State private var editorFocus: LoadEditorFocus?
    @State private var isConfirmingDelete = false
    @State private var errorMessage: String?
    @State private var isCancelSheetShown = false
    @State private var isConfirmingRestore = false

    /// The catalog instance, so a reload of photos and scans does not leave a stale copy on screen.
    private var load: Load {
        appState.catalog.loads.first { $0.id == loadID } ?? fallback
    }

    private var band: RPMBand {
        RPMCalculator.band(for: load.ratePerMile, thresholds: appState.settings.rpmThresholds)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Spacing.section) {
                headerCard
                if load.isCancelled {
                    LoadCancelledCard(
                        load: load,
                        onEdit: { isCancelSheetShown = true },
                        onRestore: { isConfirmingRestore = true }
                    )
                }
                stopsCard
                if !(load.penalties ?? []).isEmpty { penaltiesCard }
                if load.isDispute { disputeCard }
                mediaCard
                if let rawMessage = load.rawMessage?.nonEmpty { sourceCard(rawMessage) }
            }
            .padding(Spacing.standard)
            // iPad pushes the load full width from the sidebar journal; keep the phone column.
            .padReadable(maxWidth: 800)
        }
        .forestBackground()
        .navigationTitle(load.tripId)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { isEditing = true } label: {
                        Label("action.edit", systemImage: "pencil")
                    }
                    Button(role: .destructive) { isConfirmingDelete = true } label: {
                        Label("action.delete", systemImage: "trash")
                    }
                } label: {
                    Label("action.more", systemImage: "ellipsis.circle")
                }
                .accessibilityIdentifier("qa.load.more")
            }
        }
        .sheet(isPresented: $isEditing) {
            EditLoadView(load: load)
        }
        .sheet(item: $editorFocus) { focus in
            EditLoadView(load: load, focus: focus)
        }
        .sheet(isPresented: $isCancelSheetShown) {
            LoadCancelSheet(load: load) { tonu in cancelLoad(tonu: tonu) }
        }
        .confirmationDialog(
            "load.cancel.undo.title",
            isPresented: $isConfirmingRestore,
            titleVisibility: .visible
        ) {
            Button("load.cancel.undo") { restoreLoad() }
            Button("action.back", role: .cancel) {}
        } message: {
            Text(restoreMessage)
        }
        .confirmationDialog("journal.delete.confirm", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("action.delete", role: .destructive) {
                FeedbackManager.play(.deleteGesture)
                delete()
            }
            Button("action.cancel", role: .cancel) {}
        }
        .alert(
            "error.title",
            isPresented: .isPresented($errorMessage),
            actions: { Button("action.ok") {} },
            message: { Text(errorMessage ?? "") }
        )
    }

    // MARK: - Cards

    private var headerCard: some View {
        SoftCard {
            Text(load.route)
                .font(.appTitle)
                .foregroundStyle(Color.forestText)

            Text(DateUtils.weekdayShortDay(load.date))
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)

            Divider().padding(.vertical, 4)

            HStack {
                StatTile(
                    title: load.isCancelled ? "load.cancel.stat.tonu" : "stat.gross",
                    value: Formatters.moneyPrecise(load.totalRate)
                )
                StatTile(
                    title: UnitCopy.distanceStat(appState.settings.measurementSystem),
                    value: Formatters.miles(load.drivenMiles, system: appState.settings.measurementSystem)
                )
                StatTile(
                    title: "stat.rpm",
                    value: Formatters.ratePerMile(load.ratePerMile, system: appState.settings.measurementSystem),
                    tint: band.tint
                )
            }

            HStack {
                StatTile(title: "stat.duration", value: DateUtils.durationDays(load.durationDays))
                StatTile(
                    title: "stat.pace",
                    value: load.isCancelled ? "—" : Formatters.perDay(LoadYieldCalculator.pace(of: load.summary))
                )
                StatTile(title: "stat.stops", value: "\(load.stopCount)")
            }
            if load.deadheadMiles > 0 || load.equipmentType != nil {
                if load.deadheadMiles > 0 {
                    LabeledContent("load.deadhead") {
                        Text(Formatters.miles(load.deadheadMiles, system: appState.settings.measurementSystem))
                    }
                }
                if let equipment = load.equipmentType, let type = EquipmentType.fromStorage(equipment) {
                    LabeledContent("load.equipment") {
                        Text(equipmentTitle(type))
                    }
                }
            }

            LoadDetailActionChips(
                load: load,
                onMiles: { editorFocus = .miles },
                onDeadhead: { editorFocus = .deadhead },
                onFinish: { editorFocus = .finish },
                onDispute: { editorFocus = .dispute },
                onCancel: { isCancelSheetShown = true }
            )
            .padding(.top, 4)
        }
    }

    private func equipmentTitle(_ type: EquipmentType) -> LocalizedStringKey {
        switch type {
        case .dryVan: return "load.equipment.dryVan"
        case .reefer: return "load.equipment.reefer"
        case .flatbed: return "load.equipment.flatbed"
        case .powerOnly: return "load.equipment.powerOnly"
        case .amazonRelay: return "load.equipment.amazonRelay"
        case .boxTruck: return "load.equipment.boxTruck"
        case .cargoVan: return "load.equipment.cargoVan"
        case .other: return "load.equipment.other"
        }
    }

    private var stopsCard: some View {
        SoftCard {
            SectionHeader(title: "load.stops")
            ForEach(load.sortedStops) { stop in
                HStack(alignment: .top, spacing: Spacing.tight) {
                    VStack(spacing: 0) {
                        Circle()
                            .fill(stop.type == .pickup ? Color.forestPrimary : Color.forestAccent)
                            .frame(width: 10, height: 10)
                        if stop.id != load.sortedStops.last?.id {
                            Rectangle()
                                .fill(Color.forestSeparator)
                                .frame(width: 2)
                                .frame(maxHeight: .infinity)
                        }
                    }
                    .frame(minHeight: 44)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(stop.cityState)
                            .font(.appBodyMedium)
                            .foregroundStyle(Color.forestText)
                        if let facility = stop.facility {
                            Text(facility)
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
                        if let scheduled = stop.scheduledTime {
                            Text(stopClock(scheduled, zone: stop.timezone))
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
                        if let note = stop.note {
                            Text(note)
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
                    }
                    Spacer()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var penaltiesCard: some View {
        SoftCard {
            SectionHeader(title: "load.penalties")
            ForEach(load.penalties ?? []) { penalty in
                HStack {
                    Text(penalty.summary)
                        .font(.appBody)
                    Spacer()
                    Text(Formatters.moneyPrecise(-penalty.amount))
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.forestError)
                }
            }
            Divider()
            HStack {
                Text("load.net")
                    .font(.appCaptionMedium)
                Spacer()
                Text(Formatters.moneyPrecise(load.summary.netRate))
                    .font(.appNumber)
            }
        }
    }

    private var disputeCard: some View {
        SoftCard {
            SectionHeader(title: "load.dispute")
            Label(
                load.disputeCompleted ? "load.dispute.completed" : "load.dispute.open",
                systemImage: load.disputeCompleted ? "checkmark.seal" : "clock"
            )
            .font(.appBody)
            .foregroundStyle(load.disputeCompleted ? Color.forestSuccess : Color.forestWarning)

            if let amount = load.disputeAmount {
                LabeledContent("load.dispute.amount") {
                    Text(Formatters.moneyPrecise(amount))
                }
            }
            if let responseDate = load.disputeResponseDate {
                LabeledContent("load.dispute.responseDate") {
                    Text(DateUtils.mediumDate(responseDate))
                }
            }
        }
    }

    private var mediaCard: some View {
        SoftCard {
            SectionHeader(title: "load.media")
            let photos = load.photos ?? []
            let scans = load.scans ?? []

            if photos.isEmpty && scans.isEmpty {
                Text("load.media.empty")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            } else {
                NavigationLink {
                    GalleryView(load: load)
                } label: {
                    Label("load.media.count \(photos.count) \(scans.count)", systemImage: "photo.on.rectangle")
                        .font(.appBody)
                }
            }

            HStack(spacing: Spacing.tight) {
                NavigationLink {
                    CameraView(load: load)
                } label: {
                    mediaButtonLabel("screen.camera", systemImage: "camera")
                }
                NavigationLink {
                    ScannerView(load: load)
                } label: {
                    mediaButtonLabel("screen.scanner", systemImage: "doc.viewfinder")
                }
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
    }

    /// Camera and scanner are big, glove-friendly buttons, like on Android.
    private func mediaButtonLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.appBodyMedium)
            .foregroundStyle(Color.brandGold)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.brandGold.opacity(0.6), lineWidth: 1)
            )
            .contentShape(Rectangle())
    }

    private func sourceCard(_ rawMessage: String) -> some View {
        SoftCard {
            DisclosureGroup {
                Text(rawMessage)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
                    .textSelection(.enabled)
            } label: {
                Text("load.source")
                    .font(.appHeadline)
            }
        }
    }

    private var restoreMessage: String {
        let rate = Formatters.moneyPrecise(load.originalRate ?? load.totalRate)
        let miles = Formatters.miles(load.originalMiles ?? 0, system: appState.settings.measurementSystem)
        return String(localized: "load.cancel.undo.body \(rate) \(miles)")
    }

    private func cancelLoad(tonu: Double) {
        do {
            try appState.loadRepository().cancel(load, tonu: tonu)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func restoreLoad() {
        do {
            try appState.loadRepository().restore(load)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func stopClock(_ date: Date, zone: String?) -> String {
        let clock = DateUtils.dateTime(date)
        guard let label = USTimeZoneLabel.shortLabel(zone) else { return clock }
        return "\(clock) \(label)"
    }

    private func delete() {
        let repository = appState.loadRepository()
        do {
            try repository.delete(load, mediaStore: MediaStore(scope: appState.persistence.scope))
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
