import PDFKit
import SwiftUI

/// Unified in-app PDF preview shown before sharing any generated report.
/// Uses native iOS 17 `ShareLink(item:)` so presenting the OS share sheet from
/// inside this modal never triggers `UIActivityViewController` presentation collisions.
struct PDFSharePreviewSheet: View {
    let item: PDFPreviewItem
    @Environment(\.dismiss) private var dismiss
    @State private var currentPage = 1
    @State private var pageCount = 0
    @State private var loadFailed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if loadFailed {
                    ContentUnavailableView(
                        "share.pdf.preview.unavailable",
                        systemImage: "doc.text.fill"
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    PDFKitPreviewView(
                        url: item.url,
                        currentPage: $currentPage,
                        pageCount: $pageCount,
                        loadFailed: $loadFailed
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                bottomBar
            }
            .background(Color.forestBackground)
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.close") { dismiss() }
                        .accessibilityIdentifier("qa.pdfPreview.close")
                }
                if pageCount > 0 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Text(String(localized: "share.pdf.preview.page \(currentPage) \(pageCount)"))
                            .font(.appCaptionMedium)
                            .foregroundStyle(Color.forestTextSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.thinMaterial, in: Capsule())
                    }
                }
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Divider()
            ShareLink(item: item.url, subject: Text(item.title)) {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.up")
                    Text("share.pdf.preview.send")
                }
                .font(.appHeadline)
                .foregroundStyle(Color.goldOnGold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.brandGold, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .accessibilityIdentifier("qa.pdfPreview.share")
            .disabled(loadFailed)
            .padding(.horizontal, Spacing.standard)
            .padding(.vertical, 12)
        }
        .background(Color.forestBackground)
    }
}

private struct PDFKitPreviewView: UIViewRepresentable {
    let url: URL
    @Binding var currentPage: Int
    @Binding var pageCount: Int
    @Binding var loadFailed: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(currentPage: $currentPage)
    }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = .secondarySystemBackground
        context.coordinator.observe(view)
        loadDocument(into: view)
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document?.documentURL != url {
            loadDocument(into: uiView)
        }
    }

    static func dismantleUIView(_ uiView: PDFView, coordinator: Coordinator) {
        coordinator.stopObserving()
        uiView.document = nil
    }

    private func loadDocument(into view: PDFView) {
        guard let document = PDFDocument(url: url) else {
            DispatchQueue.main.async {
                loadFailed = true
                pageCount = 0
            }
            return
        }
        view.document = document
        let count = document.pageCount
        DispatchQueue.main.async {
            loadFailed = false
            pageCount = count
            currentPage = count > 0 ? 1 : 0
        }
    }

    final class Coordinator: NSObject {
        @Binding var currentPage: Int
        private var observer: NSObjectProtocol?

        init(currentPage: Binding<Int>) {
            self._currentPage = currentPage
        }

        func observe(_ pdfView: PDFView) {
            observer = NotificationCenter.default.addObserver(
                forName: .PDFViewPageChanged,
                object: pdfView,
                queue: .main
            ) { [weak pdfView, weak self] _ in
                guard let pdfView,
                      let doc = pdfView.document,
                      let page = pdfView.currentPage else { return }
                let index = doc.index(for: page)
                if index >= 0 {
                    self?.currentPage = index + 1
                }
            }
        }

        func stopObserving() {
            if let observer {
                NotificationCenter.default.removeObserver(observer)
                self.observer = nil
            }
        }

        deinit {
            stopObserving()
        }
    }
}
