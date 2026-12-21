import PDFKit
import SwiftUI
import UIKit

/// Step 1 of Open In / share: look at the file, then Auto-fill or Back.
struct DocumentPreviewScreen: View {
    var file: OpenedInboundFile
    var remainingFree: Int?
    var onAutoFill: () -> Void
    var onCancel: () -> Void
    var onSaveToOther: () -> Void
    var onChangeCategory: () -> Void

    @State private var pdfFailed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                preview
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                actionBar
            }
            .forestBackground()
            .navigationTitle(file.fileName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("share.preview.back", action: onCancel)
                        .accessibilityIdentifier("qa.smartImport.back")
                }
            }
        }
        .onAppear(perform: inspectPDF)
    }

    @ViewBuilder
    private var preview: some View {
        if InboundFileCatalog.showsXlsHint(file.format) {
            hint("share.choose.xls")
        } else if pdfFailed {
            pdfError
        } else {
            switch file.format {
            case .pdf:
                VStack(alignment: .leading, spacing: 8) {
                    if let pages = SmartImportPDF.pageCount(url: file.fileURL) {
                        Text("share.preview.pages \(pages)")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                            .padding(.horizontal, Spacing.standard)
                            .padding(.top, Spacing.tight)
                    }
                    PDFKitPreview(url: file.fileURL)
                }
            case .image:
                ZoomableImagePreview(url: file.fileURL)
            case .xlsx, .csv, .text:
                TextPreview(text: file.text, fileName: file.fileName, format: file.format)
            case .xls:
                hint("share.choose.xls")
            case .other:
                hint("share.unsupported.body")
            }
        }
    }

    private var pdfError: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("share.preview.pdfError")
                .font(.appBody)
                .foregroundStyle(Color.forestText)
                .fixedSize(horizontal: false, vertical: true)
            Button("share.preview.saveOther", action: onSaveToOther)
                .buttonStyle(GoldButtonStyle())
        }
        .padding(Spacing.section)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            if file.verdict.showsCategoryPill, let kind = file.verdict.kind {
                Button(action: onChangeCategory) {
                    HStack {
                        Text(LocalizedStringKey(kind.titleKey))
                            .font(.appCaptionMedium)
                        Image(systemName: "chevron.down")
                            .font(.caption)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.brandGold.opacity(0.22), in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.forestText)
                .accessibilityIdentifier("qa.smartImport.category")
            }
            if let remainingFree {
                Text("share.smart.remaining \(remainingFree)")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            Button(action: onAutoFill) {
                Text("share.smart.autofill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(GoldButtonStyle())
            .accessibilityIdentifier("qa.smartImport.autofill")
            Button("share.preview.back", action: onCancel)
                .font(.appBodyMedium)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(Color.forestText)
        }
        .padding(Spacing.standard)
        .background(Color.forestCard)
    }

    private func hint(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(.appBody)
            .foregroundStyle(Color.forestTextSecondary)
            .padding(Spacing.section)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func inspectPDF() {
        guard file.format == .pdf else { return }
        let bytes = (try? Data(contentsOf: file.fileURL)) ?? Data()
        pdfFailed = SmartImportPDF.isLockedOrCorrupt(url: file.fileURL, bytes: bytes)
    }
}

private struct PDFKitPreview: UIViewRepresentable {
    var url: URL

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = PDFDocument(url: url)
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        if uiView.document == nil {
            uiView.document = PDFDocument(url: url)
        }
    }
}

private struct ZoomableImagePreview: View {
    var url: URL
    @State private var scale: CGFloat = 1

    var body: some View {
        Group {
            if let image = UIImage(contentsOfFile: url.path) {
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(scale)
                        .gesture(
                            MagnificationGesture()
                                .onChanged { scale = min(6, max(1, $0)) }
                        )
                }
            } else {
                Text("share.preview.unreadable")
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
        .padding(Spacing.standard)
    }
}

private struct TextPreview: View {
    var text: String
    var fileName: String
    var format: InboundFileFormat

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(displayText)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(Color.forestText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .padding(Spacing.standard)
        }
    }

    private var displayText: String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return String(localized: "share.preview.unreadable") }
        return String(trimmed.prefix(20_000))
    }
}
