import SwiftUI
import UIKit

/// One completed service: shop, date, total, odometer, miles since the previous service,
/// items with prices and the photo gallery. Edit and Delete live here and in the list's ⋯ menu.
struct MaintenanceVisitDetailView: View {
    /// Visits are grouped by their creation stamp, which survives an edit.
    var createdAt: Int64

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var editor: ArchiveEditorRequest?
    @State private var viewingPhotos: MaintenancePhotoSelection?
    @State private var showsPhotoSource = false
    @State private var showsCamera = false
    @State private var showsLibrary = false
    @State private var confirmsDelete = false
    @State private var saveFailed = false

    private var visits: [MaintenanceVisit] { MaintenanceVisits.group(appState.catalog.maintenanceArchive) }
    private var visit: MaintenanceVisit? { visits.first { $0.createdAt == createdAt } }
    private var store: MediaStore { MediaStore(scope: appState.persistence.scope) }
    private var format: MaintenanceFormat {
        MaintenanceFormat(appState.settings)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let visit {
                    content(visit)
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .forestBackground()
            .navigationTitle("maintenance.detail.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            if let visit {
                                editor = ArchiveEditorRequest(
                                    draft: MaintenanceArchiveDraft(visit: visit),
                                    replacingIDs: visit.ids
                                )
                            }
                        } label: {
                            Label("action.edit", systemImage: "pencil")
                        }
                        Button(role: .destructive) { confirmsDelete = true } label: {
                            Label("action.delete", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("action.more")
                    .disabled(visit == nil)
                }
            }
        }
        .onChange(of: visit == nil) { _, gone in
            if gone { dismiss() }
        }
        .sheet(item: $editor) { request in
            MaintenanceArchiveEditor(draft: request.draft, isEditing: true) { entries, _ in
                try appState.financeRepository().updateVisit(ids: request.replacingIDs ?? [], with: entries)
            }
        }
        .sheet(item: $viewingPhotos) { selection in
            MaintenancePhotoViewer(selection: selection, store: store) { ids, path in
                if (try? appState.financeRepository().removeVisitPhoto(ids: ids, path: path, store: store)) == nil {
                    saveFailed = true
                }
            }
        }
        .confirmationDialog("maintenance.photo.add", isPresented: $showsPhotoSource, titleVisibility: .visible) {
            Button("maintenance.camera") { showsCamera = true }
            Button("maintenance.gallery") { showsLibrary = true }
            Button("action.cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showsCamera) {
            MaintenancePhotoCameraSheet { image in attach([image]) }
        }
        .sheet(isPresented: $showsLibrary) {
            MaintenancePhotoLibraryPicker { images in attach(images) }
        }
        .alert("maintenance.error.save", isPresented: $saveFailed) {
            Button("action.ok") {}
        }
        .alert("maintenance.delete.visit.title", isPresented: $confirmsDelete) {
            Button("action.delete", role: .destructive) { deleteVisit() }
            Button("action.cancel", role: .cancel) {}
        } message: {
            Text("maintenance.delete.visit.message")
        }
    }

    private func content(_ visit: MaintenanceVisit) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.standard) {
                SoftCard {
                    HStack(spacing: Spacing.tight) {
                        Image(systemName: visit.category.systemImage)
                            .foregroundStyle(Color.forestPrimary)
                        Text(visit.category.titleKey)
                            .font(.appCaptionMedium)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    Text(visitTitle(visit))
                        .font(.appTitle)
                        .foregroundStyle(Color.forestText)
                    if !visit.shopName.isEmpty, let first = visit.lines.first?.description, first != visit.shopName {
                        Text(first)
                            .font(.appBody)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    Text(format.date(visit.serviceDate))
                        .font(.appBody)
                        .foregroundStyle(Color.forestTextSecondary)
                    Text(format.money(visit.totalCents))
                        .font(.appNumberLarge)
                        .foregroundStyle(Color.forestPrimary)
                }
                SoftCard {
                    Label("maintenance.detail.odometer", systemImage: "gauge.with.dots.needle.33percent")
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.forestTextSecondary)
                    if let odometer = visit.odometer {
                        Text(format.distance(Double(odometer)))
                            .font(.appHeadline)
                            .foregroundStyle(Color.forestText)
                        if let since = MaintenanceSummary.milesSincePrevious(visit, in: visits) {
                            let distance = format.distance(Double(since))
                            Text(String(localized: "maintenance.detail.sincePrevious \(distance)"))
                                .font(.appCaption)
                                .foregroundStyle(Color.forestTextSecondary)
                        }
                    } else {
                        Text("maintenance.detail.noOdometer")
                            .font(.appBody)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                SoftCard {
                    Text("maintenance.items")
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.forestTextSecondary)
                    ForEach(visit.lines) { line in
                        HStack(alignment: .firstTextBaseline) {
                            Text(lineName(line))
                                .font(.appBody)
                                .foregroundStyle(Color.forestText)
                            Spacer()
                            Text(format.money(line.amount))
                                .font(.appBodyMedium)
                                .foregroundStyle(Color.forestText)
                        }
                    }
                    Divider()
                    HStack {
                        Text("maintenance.detail.total")
                            .font(.appBodyMedium)
                        Spacer()
                        Text(format.money(visit.totalCents))
                            .font(.appBodyMedium)
                    }
                    .foregroundStyle(Color.forestPrimary)
                }
                SoftCard {
                    Text("maintenance.photos")
                        .font(.appCaptionMedium)
                        .foregroundStyle(Color.forestTextSecondary)
                    LazyVGrid(columns: photoColumns, spacing: Spacing.tight) {
                        ForEach(Array(visit.photoPaths.enumerated()), id: \.element) { index, path in
                            Button {
                                viewingPhotos = MaintenancePhotoSelection(
                                    visitIDs: visit.ids,
                                    paths: visit.photoPaths,
                                    index: index
                                )
                            } label: {
                                thumbnail(store.receiptThumbnail(relativePath: path))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("maintenance.receipt.photo")
                        }
                        Button {
                            showsPhotoSource = true
                        } label: {
                            Image(systemName: "photo.badge.plus")
                                .font(.title3)
                                .foregroundStyle(Color.forestPrimary)
                                .frame(width: 88, height: 88)
                                .background(RoundedRectangle(cornerRadius: 8).stroke(Color.forestPrimary, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("maintenance.photo.add")
                    }
                }
                Button {
                    editor = ArchiveEditorRequest(draft: MaintenanceArchiveDraft(visit: visit), replacingIDs: visit.ids)
                } label: {
                    Label("action.edit", systemImage: "pencil")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.softSecondary)
            }
            .padding(Spacing.standard)
        }
    }

    private func lineName(_ line: MaintenanceArchiveEntry) -> String {
        line.description.isEmpty ? String(localized: "maintenance.line.name") : line.description
    }

    private var photoColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 88), spacing: Spacing.tight)]
    }

    @ViewBuilder
    private func thumbnail(_ image: UIImage?) -> some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            Image(systemName: "photo")
                .foregroundStyle(Color.forestTextSecondary)
                .frame(width: 88, height: 88)
        }
    }

    /// Saves each picked or captured image as its own JPEG copy in the app's storage.
    private func attach(_ images: [UIImage]) {
        guard let ids = visit?.ids else { return }
        for image in images {
            guard let data = image.jpegData(compressionQuality: 0.85),
                  (try? appState.financeRepository().addVisitPhoto(ids: ids, jpeg: data, store: store)) != nil
            else {
                saveFailed = true
                continue
            }
        }
    }

    private func deleteVisit() {
        guard let ids = visit?.ids else { return }
        // The view closes itself once the visit is gone (see `onChange`).
        if (try? appState.financeRepository().deleteVisit(ids: ids, store: store)) == nil {
            saveFailed = true
        }
    }
}
