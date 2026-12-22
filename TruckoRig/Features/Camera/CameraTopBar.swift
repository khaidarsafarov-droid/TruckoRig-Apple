import SwiftUI

/// Live camera top bar: Cancel on the left, Photo library in the middle, Done (N) on the right.
/// The system navigation bar draws the middle (principal) item as bare text, which disappears
/// over a bright or textured preview, so the live camera draws its own bar of matching dark pills.
struct CameraTopBar: View {
    var photoCount: Int
    var onCancel: () -> Void
    var onLibrary: () -> Void
    var onDone: () -> Void

    var body: some View {
        ZStack {
            // The middle pill stays centered on the screen whether or not Done is showing.
            libraryButton
                .padding(.horizontal, 112)
            HStack(spacing: 8) {
                pillButton("action.cancel", identifier: "qa.camera.cancel", action: onCancel)
                Spacer(minLength: 8)
                if photoCount > 0 {
                    doneButton
                }
            }
        }
        .padding(.horizontal, Spacing.standard)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
    }

    private var libraryButton: some View {
        Button(action: onLibrary) {
            Text("camera.openLibrary")
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .modifier(CameraPillStyle(emphasized: false))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("qa.camera.openLibrary")
    }

    private var doneButton: some View {
        Button(action: onDone) {
            Text("camera.finishBatch \(photoCount)")
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .modifier(CameraPillStyle(emphasized: true))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("qa.camera.finishBatch")
    }

    private func pillButton(
        _ title: LocalizedStringKey,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .modifier(CameraPillStyle(emphasized: false))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// Dark translucent capsule with gold text, readable on any camera background.
/// Done is emphasized with bold text and a gold outline.
private struct CameraPillStyle: ViewModifier {
    var emphasized: Bool

    func body(content: Content) -> some View {
        content
            .font(.body.weight(emphasized ? .bold : .semibold))
            .foregroundStyle(Color.goldStart)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.black.opacity(0.62), in: Capsule())
            .overlay {
                Capsule().strokeBorder(
                    emphasized ? Color.goldStart.opacity(0.9) : Color.white.opacity(0.14),
                    lineWidth: emphasized ? 1.5 : 1
                )
            }
            .contentShape(Capsule())
    }
}
