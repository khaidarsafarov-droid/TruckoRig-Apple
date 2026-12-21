import SwiftUI

/// Interruptible swipe-down dismiss for full-screen photo, receipt, and document viewers.
struct CabinDragDismissModifier: ViewModifier {
    var enabled: Bool
    var onDismiss: () -> Void

    @Environment(\.cabinReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    @State private var dragging = false

    func body(content: Content) -> some View {
        let progress = CabinMotion.dismissProgress(translation: Double(offset))
        content
            .offset(y: offset)
            .opacity(dragging || offset > 0 ? 0.55 + 0.45 * (1 - progress) : 1)
            .background {
                Color.black
                    .opacity(CabinMotion.backdropOpacity(progress: progress))
                    .ignoresSafeArea()
            }
            .simultaneousGesture(drag)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard enabled else { return }
                let down = value.translation.height
                guard down > 0, down > abs(value.translation.width) else { return }
                dragging = true
                offset = down
            }
            .onEnded { value in
                guard enabled else {
                    settle(dismiss: false)
                    return
                }
                let dismiss = CabinMotion.shouldDismiss(
                    translation: Double(value.translation.height),
                    velocity: Double(value.velocity.height),
                    horizontal: Double(value.translation.width)
                )
                if dismiss {
                    if reduceMotion {
                        onDismiss()
                    } else {
                        withAnimation(CabinMotionStyle.settleSpring) {
                            offset = 640
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: onDismiss)
                    }
                } else {
                    settle(dismiss: false)
                }
            }
    }

    private func settle(dismiss: Bool) {
        dragging = false
        if reduceMotion {
            offset = 0
            if dismiss { onDismiss() }
            return
        }
        withAnimation(CabinMotionStyle.settleSpring) {
            offset = 0
        }
    }
}

extension View {
    func cabinDragDismiss(enabled: Bool = true, onDismiss: @escaping () -> Void) -> some View {
        modifier(CabinDragDismissModifier(enabled: enabled, onDismiss: onDismiss))
    }
}
