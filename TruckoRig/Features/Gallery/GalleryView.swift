import SwiftUI

/// Photos and scans, grouped by the load they belong to.
struct GalleryView: View {

    var load: Load? = nil

    @Environment(AppState.self) private var appState

    @State private var section: GallerySection = .photos
    @State private var filter: GalleryTimeFilter = .all
    @State private var loadFilterID: UUID?
    @State private var query = ""
    @State private var capture: GalleryCapture?
    @State private var pickingLoad = false
    @State private var cleaningUp = false
    @State private var usage = GalleryRules.StorageUsage()

    private var store: MediaStore { MediaStore(scope: appState.persistence.scope) }

    var body: some View {
        Group {
            if let load {
                GalleryLoadGrid(
                    title: load.tripId,
                    items: items(for: load.id),
                    store: store
                )
            } else {
                library
            }
        }
        .forestBackground()
        .cabinEntranceScope()
        .cabinResultsReveal(id: "\(section)-\(query)")
        .navigationTitle(load == nil ? Text("screen.gallery") : Text(load?.tripId ?? ""))
        .sheet(item: $capture) { capture in
            NavigationStack {
                switch capture {
                case .camera: CameraView()
                case .scanner: ScannerView()
                case .importPhotos: CameraView(opensLibrary: true)
                case .importScans: ScannerView(opensLibrary: true)
                }
            }
            .environment(appState)
        }
        .sheet(isPresented: $pickingLoad) {
            GalleryLoadPickerSheet(
                mode: .filter,
                loads: appState.catalog.loads,
                counts: GalleryRules.countsByLoad(collected.map(\.loadID)),
                selectedID: loadFilterID
            ) { load in
                loadFilterID = load?.id
            }
        }
        .sheet(isPresented: $cleaningUp) {
            GalleryCleanupSheet(photos: photoItems, scans: scanItems, store: store)
                .environment(appState)
        }
        .task(id: storageKey) {
            usage = GalleryMediaActions.usage(photos: photoItems, scans: scanItems, store: store)
        }
    }

    private var photoItems: [GalleryItem] { GalleryItem.photos(mergedPhotos) }
    private var scanItems: [GalleryItem] { GalleryItem.scans(mergedScans) }

    /// Recount storage when files are added, removed, or moved.
    private var storageKey: Int {
        var hasher = Hasher()
        for photo in appState.catalog.photos { hasher.combine(photo.id) }
        for scan in appState.catalog.scans { hasher.combine(scan.id) }
        return hasher.finalize()
    }

    private var library: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.standard) {
                CabinPillPicker(
                    selection: $section,
                    options: GallerySection.allCases.map { CabinPillOption($0, title: $0.title) },
                    accessibilityName: "gallery.section"
                )

                filters
                searchField
                if usage.totalCount > 0 {
                    GalleryStorageBar(usage: usage) { cleaningUp = true }
                }
                switch GalleryRules.emptyKind(totalCount: collected.count, visibleCount: groups.count) {
                case .nothingYet:
                    GalleryEmptyActions(section: section) { capture = $0 }
                case .noMatches:
                    EmptyStateView(
                        systemImage: "magnifyingglass",
                        title: "gallery.noMatches.title",
                        message: "gallery.noMatches.message",
                        actionTitle: "gallery.clearFilters",
                        action: clearFilters,
                        actionIdentifier: "qa.gallery.clearFilters"
                    )
                case .hasItems:
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 16)], spacing: 16) {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                            NavigationLink {
                                GalleryLoadGrid(title: group.title, items: group.items, store: store)
                            } label: {
                                GalleryLoadCard(group: group, store: store, section: section)
                            }
                            .buttonStyle(.cabinPress)
                            .cabinStagger(index: index, id: group.id)
                        }
                    }
                }
            }
            .padding(Spacing.standard)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// Same search on Photos and Scans: Trip ID, route, file name, place, and on scans the recognized text.
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color.forestTextSecondary)
                .accessibilityHidden(true)
            TextField("gallery.search", text: $query)
                .font(.appBody)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityIdentifier("qa.gallery.search")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .minimumHitTarget()
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.forestTextSecondary)
                .accessibilityLabel("action.clear")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            Color.forestSurfaceMuted,
            in: RoundedRectangle(cornerRadius: Spacing.controlRadius, style: .continuous)
        )
    }

    private func clearFilters() {
        query = ""
        filter = .all
        loadFilterID = nil
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(GalleryTimeFilter.allCases) { item in
                        chip(chipTitle(item), selected: filter == item) {
                            filter = item
                            // By load opens a searchable list of loads with their file counts.
                            if item == .byLoad { pickingLoad = true }
                        }
                    }
                }
            }
        }
    }

    /// "By load ▾", or the chosen Trip ID once a load is picked.
    private func chipTitle(_ item: GalleryTimeFilter) -> String {
        guard item == .byLoad else { return String(localized: item.localizationKey) }
        if filter == .byLoad, let id = loadFilterID,
           let load = appState.catalog.loads.first(where: { $0.id == id }) {
            return "\(load.tripId.isEmpty ? load.route : load.tripId) ▾"
        }
        return String(localized: item.localizationKey) + " ▾"
    }

    private var groups: [GalleryLoadGroup] {
        let items = filteredItems.filter { item in
            guard filter == .byLoad, loadFilterID == nil else { return true }
            return item.loadID != nil
        }
        return GalleryLoadGroup.make(
            items: items,
            loads: appState.catalog.loads,
            onlyLoadID: filter == .byLoad ? loadFilterID : nil
        )
    }

    private func items(for loadID: UUID) -> [GalleryItem] {
        collected.filter { $0.loadID == loadID }
    }

    private var filteredItems: [GalleryItem] {
        let calendar = appState.settings.truckingWeek.calendar
        let now = Date()
        return collected.filter { item in
            guard GalleryRules.matches(query: query, fields: item.searchFields) else { return false }
            switch filter {
            case .all, .byLoad:
                return true
            case .today:
                return PhotoGalleryTimeBounds.isInToday(item.timestamp, now: now, calendar: calendar)
            case .week:
                return PhotoGalleryTimeBounds.isInThisWeek(item.timestamp, now: now, calendar: calendar)
            }
        }
    }

    /// Catalog rows plus anything already hanging off a load, so a just-saved photo is not missed.
    private var collected: [GalleryItem] {
        switch section {
        case .photos:
            return GalleryItem.photos(mergedPhotos)
        case .scans:
            return GalleryItem.scans(mergedScans)
        }
    }

    private var mergedPhotos: [Photo] {
        var byID: [UUID: Photo] = [:]
        for photo in appState.catalog.photos { byID[photo.id] = photo }
        for load in appState.catalog.loads {
            for photo in load.photos ?? [] {
                if photo.loadId == nil { photo.loadId = load.id }
                photo.load = load
                byID[photo.id] = photo
            }
        }
        return byID.values.sorted { $0.timestamp > $1.timestamp }
    }

    private var mergedScans: [Scan] {
        var byID: [UUID: Scan] = [:]
        for scan in appState.catalog.scans { byID[scan.id] = scan }
        for load in appState.catalog.loads {
            for scan in load.scans ?? [] {
                if scan.loadId == nil { scan.loadId = load.id }
                scan.load = load
                byID[scan.id] = scan
            }
        }
        return byID.values.sorted { $0.timestamp > $1.timestamp }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.appCaptionMedium)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: 44)
                .foregroundStyle(selected ? Color.forestOnPrimary : Color.forestText)
                .background(
                    selected ? AnyShapeStyle(Color.forestPrimary) : AnyShapeStyle(Color.forestSurfaceMuted),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : AccessibilityTraits())
    }
}

/// What the Gallery empty state opens.
enum GalleryCapture: String, Identifiable {
    case camera, scanner, importPhotos, importScans

    var id: String { rawValue }
}

/// Nothing captured yet: big buttons to take a photo, scan a document, or import from the library (Android parity).
struct GalleryEmptyActions: View {
    let section: GallerySection
    var onAction: (GalleryCapture) -> Void

    var body: some View {
        VStack(spacing: Spacing.standard) {
            Image(systemName: section == .scans ? "doc.viewfinder" : "photo.on.rectangle")
                .font(.system(size: 44))
                .foregroundStyle(Color.forestAccent)
                .accessibilityHidden(true)
            Text(section == .scans ? "gallery.empty.scans.title" : "gallery.empty.photos.title")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            Text("gallery.empty.message")
                .font(.appCallout)
                .foregroundStyle(Color.forestTextSecondary)
                .multilineTextAlignment(.center)
            VStack(spacing: 10) {
                if section == .scans {
                    scanButton(primary: true)
                    photoButton(primary: false)
                } else {
                    photoButton(primary: true)
                    scanButton(primary: false)
                }
                actionButton(
                    "gallery.action.import",
                    systemImage: "photo.on.rectangle.angled",
                    primary: false,
                    id: "qa.gallery.import"
                ) {
                    onAction(section == .scans ? .importScans : .importPhotos)
                }
            }
            .padding(.horizontal, 24)
        }
        .padding(Spacing.section)
        .frame(maxWidth: .infinity)
    }

    private func photoButton(primary: Bool) -> some View {
        actionButton("gallery.action.photo", systemImage: "camera", primary: primary, id: "qa.gallery.camera") {
            onAction(.camera)
        }
    }

    private func scanButton(primary: Bool) -> some View {
        actionButton("gallery.action.scan", systemImage: "doc.viewfinder", primary: primary, id: "qa.gallery.scan") {
            onAction(.scanner)
        }
    }

    @ViewBuilder
    private func actionButton(
        _ title: LocalizedStringKey,
        systemImage: String,
        primary: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        if primary {
            Button(action: action) {
                Label(title, systemImage: systemImage)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.softPrimary)
            .accessibilityIdentifier(id)
        } else {
            Button(action: action) {
                Label(title, systemImage: systemImage)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.softSecondary)
            .accessibilityIdentifier(id)
        }
    }
}

enum GallerySection: String, CaseIterable, Identifiable {
    case photos
    case scans

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .photos: return "gallery.photos"
        case .scans: return "gallery.scans"
        }
    }
}

enum GalleryTimeFilter: String, CaseIterable, Identifiable {
    case all, today, week, byLoad

    var id: String { rawValue }

    var localizationKey: String.LocalizationValue {
        switch self {
        case .all: return "gallery.filter.all"
        case .today: return "gallery.filter.today"
        case .week: return "gallery.filter.week"
        case .byLoad: return "gallery.filter.load"
        }
    }
}
