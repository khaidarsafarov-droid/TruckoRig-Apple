import SwiftUI
import UIKit

/// A receipt to open full screen.
struct ExpenseReceiptItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Full-screen receipt: pinch to zoom, drag when zoomed, double-tap to reset, Share photo (free).
struct ExpenseReceiptViewer: View {
    let item: ExpenseReceiptItem

    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                Group {
                    if let image = receiptImage(item.url) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .scaleEffect(scale)
                            .offset(offset)
                            .gesture(zoom.simultaneously(with: pan))
                            .onTapGesture(count: 2) { reset() }
                            .accessibilityLabel(Text("expense.receipt"))
                    } else {
                        Text("expense.receipt.missing")
                            .font(.appBodyMedium)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .background(Color.black.ignoresSafeArea())
            .cabinDragDismiss(enabled: scale <= 1.01) { dismiss() }
            .navigationTitle("expense.receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: item.url) {
                        Label("expense.receipt.share", systemImage: "square.and.arrow.up")
                    }
                }
            }
        }
    }

    private var zoom: some Gesture {
        MagnificationGesture()
            .onChanged { value in scale = min(6, max(1, lastScale * value)) }
            .onEnded { _ in
                lastScale = scale
                if scale <= 1 { reset() }
            }
    }

    private var pan: some Gesture {
        DragGesture()
            .onChanged { value in
                guard scale > 1 else { return }
                offset = CGSize(
                    width: lastOffset.width + value.translation.width,
                    height: lastOffset.height + value.translation.height
                )
            }
            .onEnded { _ in lastOffset = offset }
    }

    private func reset() {
        withAnimation(.spring) {
            scale = 1
            lastScale = 1
            offset = .zero
            lastOffset = .zero
        }
    }

    private func receiptImage(_ url: URL) -> UIImage? {
        if url.pathExtension.lowercased() == "pdf" {
            return ScanPDFWriter.firstPageImage(at: url)
        }
        return UIImage(contentsOfFile: url.path)
    }
}
