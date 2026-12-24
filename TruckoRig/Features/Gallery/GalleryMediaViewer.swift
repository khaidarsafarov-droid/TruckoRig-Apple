import SwiftUI
import UIKit

/// One load's photos or scans. A tap opens the full-screen viewer; Select shares, moves, or deletes several files.
struct GalleryLoadGrid: View {
    let title: String
    let items: [GalleryItem]
    let store: MediaStore

    @Environment(AppState.self) private var appState
    @State private var viewerIndex: Int?
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var shareURLs: [URL] = []
    @State private var errorMessage: String?
    @State private var confirmingBulkDelete = false
    @State private var movingSelection = false
    @State private var sort: GalleryRules.Sort = .newest

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 8)]

    /// Items in the chosen order (newest or oldest first). The viewer pages in the same order.
    private var shown: [GalleryItem] {
        GalleryRules.sorted(items, by: sort, date: \.timestamp)
    }

    var body: some View {
        ScrollView {
            if items.isEmpty {
                EmptyStateView(
                    systemImage: "photo.on.rectangle",
                    title: "gallery.empty.title",
                    message: "gallery.empty.message"
                )
            } else {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                        Button {
                            if selecting {
                                toggle(item.id)
                            } else {
                                viewerIndex = index
                            }
                        } label: {
                            GallerySelectableThumbnail(
                                item: item,
                                store: store,
                                selecting: selecting,
                                isSelected: selected.contains(item.id)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(item.tripID.isEmpty ? item.fileName : item.tripID))
                        .accessibilityAddTraits(
                            selecting && selected.contains(item.id) ? .isSelected : AccessibilityTraits()
                        )
                    }
                }
                .padding(Spacing.standard)
            }
        }
        .forestBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        // Like Android BackHandler(selecting): Back leaves selection mode first, then the screen.
        .navigationBarBackButtonHidden(selecting)
        .background(SelectionPopGesture(locked: selecting))
        .toolbar { toolbarContent }
        .safeAreaInset(edge: .bottom) {
            if selecting {
                selectionBar
            }
        }
        .onChange(of: items.map(\.id)) { _, ids in
            selected = GalleryRules.prune(selected: selected, visible: ids)
            if ids.isEmpty { selecting = false }
        }
        .alert(
            Text(String(localized: "gallery.bulkDelete.title \(selected.count)")),
            isPresented: $confirmingBulkDelete
        ) {
            Button("action.delete", role: .destructive) { deleteSelected() }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("gallery.bulkDelete.message")
        }
        .sheet(isPresented: $movingSelection) {
            GalleryLoadPickerSheet(mode: .move, loads: appState.catalog.loads, counts: counts) { load in
                moveSelected(to: load)
            }
        }
        .fullScreenCover(isPresented: viewerPresented) {
            GalleryPageViewer(
                items: shown,
                index: viewerSelection,
                store: store,
                loads: appState.catalog.loads,
                counts: counts,
                onDelete: deleteFromViewer,
                onMove: moveFromViewer,
                onCategory: categoryFromViewer,
                onDocTag: docTagFromViewer,
                onClose: { viewerIndex = nil }
            )
            .environment(appState)
        }
        .sheet(isPresented: sharePresented) {
            ActivityShare(items: shareURLs)
        }
        .alert(
            "error.title",
            isPresented: .isPresented($errorMessage),
            actions: { Button("action.ok") {} },
            message: { Text(errorMessage ?? "") }
        )
    }

    private func endSelection() {
        selecting = false
        selected = []
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if selecting {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: endSelection) {
                    Image(systemName: "chevron.backward")
                        .fontWeight(.semibold)
                }
                .accessibilityLabel("action.back")
                .accessibilityIdentifier("qa.gallery.selectionBack")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(selecting ? "action.done" : "gallery.select") {
                selecting.toggle()
                if !selecting { selected = [] }
            }
            .disabled(items.isEmpty)
            .accessibilityIdentifier("qa.gallery.select")
        }
        if selecting {
            ToolbarItem(placement: .principal) {
                Text(String(localized: "gallery.selectedCount \(selected.count)"))
                    .font(.appBodyMedium)
                    .monospacedDigit()
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(allSelected ? "gallery.deselectAll" : "gallery.selectAll") {
                    selected = GalleryRules.toggleAll(selected: selected, all: items.map(\.id))
                }
                .accessibilityIdentifier("qa.gallery.selectAll")
            }
        } else if items.count > 1 {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("gallery.sort", selection: $sort) {
                        Text("gallery.sort.newest").tag(GalleryRules.Sort.newest)
                        Text("gallery.sort.oldest").tag(GalleryRules.Sort.oldest)
                    }
                } label: {
                    Label("gallery.sort", systemImage: "arrow.up.arrow.down")
                }
                .accessibilityIdentifier("qa.gallery.sort")
            }
        }
    }

    private var counts: [UUID: Int] {
        GalleryRules.countsByLoad(appState.catalog.photos.map(\.loadId) + appState.catalog.scans.map(\.loadId))
    }

    private var allSelected: Bool {
        !items.isEmpty && Set(items.map(\.id)).isSubset(of: selected)
    }

    private var selectedItems: [GalleryItem] {
        shown.filter { selected.contains($0.id) }
    }

    /// Thumb-reachable actions for the selected files: Share, Move to load, and Delete (with confirmation).
    private var selectionBar: some View {
        HStack(spacing: 8) {
            Button {
                share(selectedItems)
            } label: {
                Label("camera.share", systemImage: "square.and.arrow.up")
                    .labelStyle(.titleAndIcon)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.softSecondary)
            .disabled(selected.isEmpty)
            .accessibilityIdentifier("qa.gallery.shareSelected")
            Button {
                movingSelection = true
            } label: {
                Label("gallery.move", systemImage: "folder")
                    .labelStyle(.titleAndIcon)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.softSecondary)
            .disabled(selected.isEmpty)
            .accessibilityIdentifier("qa.gallery.moveSelected")
            Button(role: .destructive) {
                confirmingBulkDelete = true
            } label: {
                Label("action.delete", systemImage: "trash")
                    .labelStyle(.titleAndIcon)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.softDestructive)
            .disabled(selected.isEmpty)
            .accessibilityIdentifier("qa.gallery.deleteSelected")
        }
        .padding(.horizontal, Spacing.standard)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func deleteSelected() {
        var failure: String?
        for item in selectedItems {
            if let message = GalleryMediaActions.delete(item, appState: appState, store: store) {
                failure = failure ?? message
            } else {
                selected.remove(item.id)
            }
        }
        selected = []
        selecting = false
        errorMessage = failure
    }

    private func moveSelected(to load: Load?) {
        errorMessage = GalleryMediaActions.move(selectedItems, to: load, appState: appState, store: store)
        selected = []
        selecting = false
    }

    private var viewerPresented: Binding<Bool> {
        Binding(get: { viewerIndex != nil }, set: { if !$0 { viewerIndex = nil } })
    }

    private var viewerSelection: Binding<Int> {
        Binding(
            get: { min(viewerIndex ?? 0, max(items.count - 1, 0)) },
            set: { viewerIndex = $0 }
        )
    }

    private var sharePresented: Binding<Bool> {
        Binding(get: { !shareURLs.isEmpty }, set: { if !$0 { shareURLs = [] } })
    }

    private func toggle(_ id: UUID) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private func share(_ chosen: [GalleryItem]) {
        let urls = chosen.compactMap { item -> URL? in
            guard let url = store.url(for: item.fileName, kind: item.kind),
                  FileManager.default.fileExists(atPath: url.path) else { return nil }
            return url
        }
        if urls.isEmpty {
            errorMessage = String(localized: "gallery.fileMissing")
        } else {
            shareURLs = urls
        }
    }

    /// After the current file leaves this load (deleted or moved), stay on a neighbour or close.
    private func afterRemoving(_ index: Int) {
        if items.count <= 1 {
            viewerIndex = nil
        } else if index >= items.count - 1 {
            viewerIndex = items.count - 2
        }
    }

    private func deleteFromViewer(_ index: Int) {
        let list = shown
        guard list.indices.contains(index) else { return }
        if let message = GalleryMediaActions.delete(list[index], appState: appState, store: store) {
            errorMessage = message
            return
        }
        afterRemoving(index)
    }

    private func moveFromViewer(_ index: Int, _ load: Load?) {
        let list = shown
        guard list.indices.contains(index) else { return }
        let item = list[index]
        if let message = GalleryMediaActions.move([item], to: load, appState: appState, store: store) {
            errorMessage = message
            return
        }
        if load?.id != item.loadID { afterRemoving(index) }
    }

    private func categoryFromViewer(_ index: Int, _ category: ScanDocumentCategory) {
        let list = shown
        guard list.indices.contains(index) else { return }
        errorMessage = GalleryMediaActions.setCategory(list[index], category, appState: appState, store: store)
    }

    private func docTagFromViewer(_ index: Int, _ tag: LoadDocTag?) {
        let list = shown
        guard list.indices.contains(index) else { return }
        errorMessage = GalleryMediaActions.setDocTag(list[index], tag, appState: appState, store: store)
    }
}

/// Thumbnail with a high-contrast selection mark: gold ring, slight inset, solid gold check that reads on light and dark photos.
struct GallerySelectableThumbnail: View {
    let item: GalleryItem
    let store: MediaStore
    let selecting: Bool
    let isSelected: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            GalleryThumbnail(item: item, store: store)
                .scaleEffect(selecting && isSelected ? 0.94 : 1)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.brandGold, lineWidth: selecting && isSelected ? 3 : 0)
                )
            if selecting {
                ZStack {
                    Circle()
                        .fill(isSelected ? Color.brandGold : Color.black.opacity(0.45))
                    Circle()
                        .strokeBorder(Color.white, lineWidth: 2)
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color.black.opacity(0.85))
                    }
                }
                .frame(width: 26, height: 26)
                .padding(6)
                .accessibilityHidden(true)
            }
        }
        .animation(.easeOut(duration: 0.12), value: isSelected)
    }
}

/// Paged viewer: pinch zoom, swipe between items, swipe down to close, delete, and share.
struct GalleryPageViewer: View {
    let items: [GalleryItem]
    @Binding var index: Int
    let store: MediaStore
    var loads: [Load] = []
    var counts: [UUID: Int] = [:]
    var onDelete: (Int) -> Void
    var onMove: (Int, Load?) -> Void = { _, _ in }
    var onCategory: (Int, ScanDocumentCategory) -> Void = { _, _ in }
    var onDocTag: (Int, LoadDocTag?) -> Void = { _, _ in }
    var onClose: () -> Void

    @State private var zoomed = false
    @State private var shareURLs: [URL] = []
    @State private var confirmingDelete: Int?
    @State private var moving = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TabView(selection: $index) {
                ForEach(Array(items.enumerated()), id: \.element.id) { position, item in
                    GalleryZoomPage(item: item, store: store) { zoomed = $0 }
                        .tag(position)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: items.count > 1 ? .automatic : .never))
            VStack {
                HStack {
                    viewerButton("xmark", label: "action.cancel", action: onClose)
                    Spacer()
                    if items.indices.contains(index) {
                        viewerButton("square.and.arrow.up", label: "camera.share") {
                            shareCurrent()
                        }
                        moreMenu
                    }
                    viewerButton("trash", label: "action.delete") { confirmingDelete = index }
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                Spacer()
            }
        }
        .preferredColorScheme(.dark)
        .cabinDragDismiss(enabled: !zoomed, onDismiss: onClose)
        .sheet(isPresented: sharePresented) {
            ActivityShare(items: shareURLs)
        }
        .sheet(isPresented: $moving) {
            GalleryLoadPickerSheet(
                mode: .move,
                loads: loads,
                counts: counts,
                selectedID: items.indices.contains(index) ? items[index].loadID : nil
            ) { load in
                onMove(index, load)
            }
            .preferredColorScheme(nil)
        }
        .onChange(of: index) { _, _ in zoomed = false }
        // Nothing is deleted until the driver confirms (Android audit A5).
        .alert(
            "gallery.delete.title",
            isPresented: Binding(get: { confirmingDelete != nil }, set: { if !$0 { confirmingDelete = nil } }),
            presenting: confirmingDelete
        ) { position in
            Button("action.delete", role: .destructive) {
                confirmingDelete = nil
                onDelete(position)
            }
            Button("action.cancel", role: .cancel) { confirmingDelete = nil }
        } message: { _ in
            Text("gallery.delete.message")
        }
    }

    private var sharePresented: Binding<Bool> {
        Binding(get: { !shareURLs.isEmpty }, set: { if !$0 { shareURLs = [] } })
    }

    /// ⋯ menu: Move to load, and on scans the document type.
    private var moreMenu: some View {
        Menu {
            Button {
                moving = true
            } label: {
                Label("gallery.move", systemImage: "folder")
            }
            .accessibilityIdentifier("qa.gallery.viewer.move")
            docTagMenu
            if items[index].kind == .scan {
                Menu {
                    ForEach(ScanDocumentCategory.allCases, id: \.self) { category in
                        Button {
                            onCategory(index, category)
                        } label: {
                            Text(category.title)
                        }
                    }
                } label: {
                    Label("gallery.docType", systemImage: "tag")
                }
                .accessibilityIdentifier("qa.gallery.viewer.docType")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.white)
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.18), in: Circle())
        }
        .accessibilityLabel(Text("gallery.more"))
        .accessibilityIdentifier("qa.gallery.viewer.more")
    }

    /// GB-138 2.7: BOL, rate con, lumper, scale ticket, receipt or other, on photos and scans.
    private var docTagMenu: some View {
        let current = LoadDocTag.fromStored(items[index].docTag)
        return Menu {
            Button {
                onDocTag(index, nil)
            } label: {
                if current == nil {
                    Label("load.docTag.none", systemImage: "checkmark")
                } else {
                    Text("load.docTag.none")
                }
            }
            ForEach(LoadDocTag.allCases, id: \.self) { tag in
                Button {
                    onDocTag(index, tag)
                } label: {
                    if current == tag {
                        Label(tag.shortTitle, systemImage: "checkmark")
                    } else {
                        Text(tag.shortTitle)
                    }
                }
            }
        } label: {
            Label("load.docTag.menu", systemImage: "tag")
        }
        .accessibilityIdentifier("qa.gallery.viewer.docTag")
    }

    private func shareCurrent() {
        guard items.indices.contains(index) else { return }
        let item = items[index]
        guard let url = store.url(for: item.fileName, kind: item.kind),
              FileManager.default.fileExists(atPath: url.path) else { return }
        shareURLs = [url]
    }

    private func viewerButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.white)
                .frame(width: 44, height: 44)
                .background(Color.white.opacity(0.18), in: Circle())
        }
        .accessibilityLabel(label)
    }
}

private struct GalleryZoomPage: View {
    let item: GalleryItem
    let store: MediaStore
    var onZoomed: (Bool) -> Void

    @State private var image: UIImage?
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
            } else {
                Text(item.fileName)
                    .font(.appCaption)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.horizontal, Spacing.standard)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .gesture(
            MagnifyGesture()
                .onChanged { value in
                    let next = min(max(baseScale * value.magnification, 1), 4)
                    scale = next
                    onZoomed(next > 1.01)
                }
                .onEnded { _ in
                    if scale <= 1.01 {
                        scale = 1
                        baseScale = 1
                        onZoomed(false)
                    } else {
                        baseScale = scale
                        onZoomed(true)
                    }
                }
        )
        .task(id: item.id) {
            image = store.loadImage(named: item.fileName, filePath: item.filePath, kind: item.kind)
        }
    }
}

/// While selection mode is on, the edge swipe does not pop the screen (Back leaves selection first).
/// When selection ends or the screen leaves, the swipe is handed back to the navigation controller.
private struct SelectionPopGesture: UIViewControllerRepresentable {
    var locked: Bool

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.locked = locked
        controller.apply()
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.locked = false
        controller.apply()
    }

    final class Controller: UIViewController {
        var locked = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            apply()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        }

        func apply() {
            guard let navigationController else { return }
            navigationController.interactivePopGestureRecognizer?.isEnabled = !locked
        }
    }
}
