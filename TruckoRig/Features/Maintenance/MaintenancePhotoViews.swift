import PhotosUI
import SwiftUI
import UIKit

/// Camera for one shop-visit photo. The photo is only kept; nothing reads it.
struct MaintenancePhotoCameraSheet: View {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var captureID = 0

    var body: some View {
        NavigationStack {
            ZStack {
                if CameraPreviewController.isCameraAvailable {
                    CameraCaptureController(
                        flash: .off,
                        captureID: captureID,
                        onImage: { image in
                            onImage(image)
                            dismiss()
                        },
                        onFailure: {}
                    )
                    .ignoresSafeArea()
                } else {
                    Text("camera.unavailable")
                        .foregroundStyle(Color.forestTextSecondary)
                }
            }
            .forestBackground()
            .navigationTitle("maintenance.camera")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        captureID += 1
                    } label: {
                        Image(systemName: "record.circle")
                    }
                    .disabled(!CameraPreviewController.isCameraAvailable)
                }
            }
        }
    }
}

/// Photo library with no limit on how many photos are picked at once.
struct MaintenancePhotoLibraryPicker: UIViewControllerRepresentable {
    var onImages: ([UIImage]) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration(photoLibrary: .shared())
        configuration.filter = .images
        configuration.selectionLimit = 0
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onImages: onImages)
    }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        var onImages: ([UIImage]) -> Void

        init(onImages: @escaping ([UIImage]) -> Void) {
            self.onImages = onImages
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            let providers = results.map(\.itemProvider).filter { $0.canLoadObject(ofClass: UIImage.self) }
            guard !providers.isEmpty else { return }
            let group = DispatchGroup()
            let lock = NSLock()
            var loaded = [Int: UIImage]()
            for (index, provider) in providers.enumerated() {
                group.enter()
                provider.loadObject(ofClass: UIImage.self) { object, _ in
                    if let image = object as? UIImage {
                        lock.lock()
                        loaded[index] = image
                        lock.unlock()
                    }
                    group.leave()
                }
            }
            group.notify(queue: .main) { [onImages] in
                onImages(loaded.keys.sorted().compactMap { loaded[$0] })
            }
        }
    }
}

/// Which photo of a visit is open.
struct MaintenancePhotoSelection: Identifiable {
    let id = UUID()
    var visitIDs: [String]
    var paths: [String]
    var index: Int
}

/// Full-screen photos of one visit. Swipe between photos; delete one at a time.
struct MaintenancePhotoViewer: View {
    var selection: MaintenancePhotoSelection
    var store: MediaStore
    var onDelete: ([String], String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var paths: [String] = []
    @State private var current = 0
    @State private var confirmsDelete = false

    var body: some View {
        NavigationStack {
            Group {
                if paths.isEmpty {
                    Color.clear
                } else {
                    TabView(selection: $current) {
                        ForEach(Array(paths.enumerated()), id: \.element) { index, path in
                            page(path)
                                .tag(index)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: paths.count > 1 ? .automatic : .never))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .forestBackground()
            .navigationTitle("maintenance.receipt.photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    Button(role: .destructive) {
                        confirmsDelete = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("action.delete")
                    .disabled(paths.isEmpty)
                }
            }
            .cabinDragDismiss { dismiss() }
            .alert("maintenance.photo.delete.title", isPresented: $confirmsDelete) {
                Button("action.delete", role: .destructive) { deleteCurrent() }
                Button("action.cancel", role: .cancel) {}
            } message: {
                Text("maintenance.photo.delete.message")
            }
        }
        .onAppear {
            paths = selection.paths
            current = min(max(0, selection.index), max(0, paths.count - 1))
        }
    }

    @ViewBuilder
    private func page(_ path: String) -> some View {
        if let image = store.receiptImage(relativePath: path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .accessibilityLabel("maintenance.receipt.photo")
        } else {
            Text("maintenance.error.save")
                .foregroundStyle(Color.forestTextSecondary)
        }
    }

    private func deleteCurrent() {
        guard paths.indices.contains(current) else { return }
        let path = paths[current]
        onDelete(selection.visitIDs, path)
        paths.remove(at: current)
        if paths.isEmpty {
            dismiss()
        } else {
            current = min(current, paths.count - 1)
        }
    }
}
