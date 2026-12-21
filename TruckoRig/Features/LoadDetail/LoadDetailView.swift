import SwiftUI
import UniformTypeIdentifiers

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

    @Environment(\.openURL) private var openURL
    @State private var isEditing = false
    @State private var editorFocus: LoadEditorFocus?
    @State private var isConfirmingDelete = false
    @State private var errorMessage: String?
    @State private var isCancelSheetShown = false
    @State private var isConfirmingRestore = false
    @State private var notice: String?
    @State private var isImportingFiles = false
    @State private var pdfPreview: PDFPreviewItem?
    @State private var isExportingPDF = false
    @State private var isAttachingFiles = false

    /// The catalog instance, so a reload of photos and scans does not leave a stale copy on screen.
    private var load: Load {
        appState.catalog.loads.first { $0.id == loadID } ?? fallback
    }

    /// GB-138 2.10: no made-up duration and pace while an unfinished load has no delivery time.
    private var measured: Bool { LoadYieldCalculator.hasMeasuredDuration(of: load.summary) }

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
                    Button { shareLoadPDF() } label: {
                        Label("load.share.pdf", systemImage: "doc.richtext")
                    }
                    .disabled(isExportingPDF)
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
        .sheet(item: $pdfPreview) { item in
            PDFSharePreviewSheet(item: item)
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
        .overlay(alignment: .bottom) {
            if let notice {
                Text(notice)
                    .font(.appCaptionMedium)
                    .foregroundStyle(Color.forestText)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.forestSurfaceMuted, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.brandGold.opacity(0.6), lineWidth: 1))
                    .padding(.bottom, 24)
                    .accessibilityIdentifier("qa.load.notice")
                    .task(id: notice) {
                        try? await Task.sleep(for: .seconds(3))
                        self.notice = nil
                    }
            }
        }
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
                StatTile(title: "stat.duration", value: measured ? DateUtils.durationDays(load.durationDays) : "—")
                StatTile(
                    title: "stat.pace",
                    value: load.isCancelled || !measured
                        ? "—"
                        : Formatters.perDay(LoadYieldCalculator.pace(of: load.summary))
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
                onFinish: {
                    if load.actualFinishDate == nil { completeNow() } else { editorFocus = .finish }
                },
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

    /// GB-138 2.6 (Android completeNow): one tap marks the load delivered at the last DEL time, or now.
    /// Tapping Delivered again opens the editor to change the time.
    private func completeNow() {
        var draft = LoadDraft(load: load)
        draft.actualFinishDate = load.lastDeliveryAt ?? Date()
        do {
            try appState.loadRepository().update(load, with: draft)
            notice = String(localized: "load.markedDelivered")
            appState.noteCabinWin(.loadCompleted)
        } catch {
            errorMessage = error.localizedDescription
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
                        // Street line and PU# (GB-138 2.4), without repeating the city line.
                        if let street = StopAddress.street(of: stop) {
                            Text(street)
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                                .textSelection(.enabled)
                        }
                        if let pu = stop.puNumber?.nonEmpty {
                            Text("load.stop.puNumber \(pu)")
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                                .textSelection(.enabled)
                        }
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
                    .accessibilityElement(children: .combine)
                    Spacer()
                    stopActions(stop)
                }
            }
        }
    }

    /// Directions and copy on every stop, 44 pt targets (GB-138 2.5).
    private func stopActions(_ stop: Stop) -> some View {
        HStack(spacing: 0) {
            if let url = StopAddress.mapsURL(for: stop) {
                Button { openURL(url) } label: {
                    Image(systemName: "arrow.triangle.turn.up.right.diamond")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .tint(Color.brandGold)
                .accessibilityLabel("load.stop.navigate")
            }
            Button {
                UIPasteboard.general.string = StopAddress.copyText(for: stop)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } label: {
                Image(systemName: "doc.on.doc")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .tint(Color.forestTextSecondary)
            .accessibilityLabel("load.stop.copy")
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

    private var mediaStore: MediaStore { MediaStore(scope: appState.persistence.scope) }

    /// Newest photos and scans first, at most 12, for the strip on the media card.
    private var mediaPreviewItems: [GalleryItem] {
        let photos = (load.photos ?? []).map { photo in
            GalleryItem(
                id: photo.id, loadID: load.id, tripID: load.tripId, route: "", loadDate: load.date,
                fileName: photo.fileName, filePath: photo.filePath, kind: .photo,
                timestamp: photo.timestamp, subtitle: nil, docTag: photo.docTag
            )
        }
        let scans = (load.scans ?? []).map { scan in
            GalleryItem(
                id: scan.id, loadID: load.id, tripID: load.tripId, route: "", loadDate: load.date,
                fileName: scan.fileName, filePath: scan.filePath, kind: .scan,
                timestamp: scan.timestamp, subtitle: nil, docTag: scan.docTag
            )
        }
        return Array((photos + scans).sorted { $0.timestamp > $1.timestamp }.prefix(12))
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
                    VStack(alignment: .leading, spacing: Spacing.tight) {
                        Label("load.media.count \(photos.count) \(scans.count)", systemImage: "photo.on.rectangle")
                            .font(.appBody)
                        // Inline previews (GB-138 2.12), like Android's 96 dp strip.
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(mediaPreviewItems) { item in
                                    GalleryThumbnail(item: item, store: mediaStore, side: 88)
                                }
                            }
                        }
                        .accessibilityHidden(true)
                    }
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
                Spacer()
                // A PDF or photo from Files (broker rate con, lumper receipt): GB-138 2.7.
                Button { isImportingFiles = true } label: {
                    Label("load.media.importFile", systemImage: "folder")
                        .font(.appCaptionMedium)
                }
                .buttonStyle(.borderless)
                .disabled(isAttachingFiles)
                .accessibilityIdentifier("qa.load.importFile")
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            if isAttachingFiles { ProgressView() }

            Button { shareLoadPDF() } label: {
                HStack(spacing: 6) {
                    if isExportingPDF {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "doc.richtext")
                    }
                    Text("load.share.pdf")
                }
                .font(.appCaptionMedium)
                .foregroundStyle(Color.brandGold)
            }
            .buttonStyle(.plain)
            .disabled(isExportingPDF)
            .accessibilityIdentifier("qa.load.sharePdf")

            let packet = packetURLs
            if !packet.isEmpty {
                // Every attached file in one share sheet for the broker or dispatcher (GB-138 2.7).
                ShareLink(items: packet) {
                    Label("load.media.sharePacket \(packet.count)", systemImage: "square.and.arrow.up")
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.brandGold)
                }
                .accessibilityIdentifier("qa.load.sharePacket")
            }
        }
        .fileImporter(
            isPresented: $isImportingFiles,
            allowedContentTypes: [.pdf, .image],
            allowsMultipleSelection: true
        ) { result in
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            Task { await attachFiles(urls) }
        }
    }

    private func shareLoadPDF() {
        guard !isExportingPDF else { return }
        let urls = packetURLs
        let snapshot = LoadDetailPDFMapper.snapshot(from: load, attachmentCount: urls.count)
        let system = appState.settings.measurementSystem
        let slug = PDFShareFiles.safeSlug(load.tripId)
        let name = "TruckoRig_Load_\(slug)_\(DateUtils.isoDay(load.date)).pdf"
        let title = String(localized: "share.pdf.load.title \(load.tripId)")
        isExportingPDF = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                Result {
                    let data = LoadDetailPDFMapper.pdfData(
                        snapshot,
                        system: system,
                        attachmentURLs: urls
                    )
                    return try PDFShareFiles.write(data: data, fileName: name)
                }
            }.value
            isExportingPDF = false
            switch result {
            case .success(let url):
                pdfPreview = PDFPreviewItem(url: url, title: title)
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Files of this load that exist on the phone: photos first, then scans.
    private var packetURLs: [URL] {
        let store = mediaStore
        let photos = (load.photos ?? []).compactMap {
            store.existingFile(fileName: $0.fileName, filePath: $0.filePath, kind: .photo)
        }
        let scans = (load.scans ?? []).compactMap {
            store.existingFile(fileName: $0.fileName, filePath: $0.filePath, kind: .scan)
        }
        return photos + scans
    }

    /// Files each picked PDF or image with this load as a scan (same path as a rate con on Add load).
    private func attachFiles(_ urls: [URL]) async {
        isAttachingFiles = true
        defer { isAttachingFiles = false }
        var attached = 0
        for url in urls {
            guard let source = await LoadSourceReader.read(url: url) else { continue }
            if LoadSourceAttachment.attach(source, to: load, appState: appState) != nil { attached += 1 }
        }
        if attached > 0 {
            notice = String(localized: "load.media.attached \(attached)")
        } else {
            errorMessage = String(localized: "load.media.attachFailed")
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

/// Stop address text for the detail card, directions and copy (GB-138 2.4 / 2.5).
enum StopAddress {
    /// The street part of fullAddress, or nil when it only repeats the city line.
    static func street(of stop: Stop) -> String? {
        street(fullAddress: stop.fullAddress, city: stop.city, cityState: stop.cityState)
    }

    static func street(fullAddress: String, city: String, cityState: String) -> String? {
        var street = fullAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if !city.isEmpty, let range = street.range(of: ", " + city, options: [.caseInsensitive, .backwards]) {
            street = String(street[..<range.lowerBound])
        }
        street = street.trimmingCharacters(in: CharacterSet(charactersIn: ", ").union(.whitespaces))
        guard !street.isEmpty,
              street.caseInsensitiveCompare(cityState) != .orderedSame,
              street.caseInsensitiveCompare(city) != .orderedSame,
              !startsWithCityLine(street, city: city, cityState: cityState)
        else { return nil }
        return street
    }

    /// "Garner, NC 27529" is the city line plus a ZIP, not a street.
    private static func startsWithCityLine(_ text: String, city: String, cityState: String) -> Bool {
        let lower = text.lowercased()
        if !cityState.isEmpty, lower.hasPrefix(cityState.lowercased()) { return true }
        return !city.isEmpty && lower.hasPrefix(city.lowercased() + ",")
    }

    static func query(for stop: Stop) -> String {
        let address = stop.fullAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        if !address.isEmpty { return address }
        return [stop.cityState, stop.zip ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func mapsURL(for stop: Stop) -> URL? {
        let query = query(for: stop)
        guard !query.isEmpty else { return nil }
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [URLQueryItem(name: "q", value: query)]
        return components?.url
    }

    /// "PU# 1A2B3C", facility and address, one per line.
    static func copyText(for stop: Stop) -> String {
        let pu = stop.puNumber?.nonEmpty.map { "PU# " + $0 }
        return [pu, stop.facility?.nonEmpty, query(for: stop)]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}
