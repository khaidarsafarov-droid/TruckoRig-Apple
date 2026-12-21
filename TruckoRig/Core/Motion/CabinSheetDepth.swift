import SwiftUI
import UIKit

/// Scales and dims the presenter while a sheet, cover, or preview is open.
/// The transform is applied to the root controller only, so the presented sheet
/// keeps its own size and still scrolls.
struct CabinSheetDepthModifier: ViewModifier {
    @Environment(\.cabinReduceMotion) private var reduceMotion
    @State private var presented = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if presented {
                    Color.black
                        .opacity(reduceMotion ? 0.12 : CabinMotion.sheetDim)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
            .animation(reduceMotion ? nil : CabinMotionStyle.sheetEase, value: presented)
            .background {
                CabinModalProbe(reduceMotion: reduceMotion) { presented = $0 }
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

extension View {
    func cabinSheetDepth() -> some View {
        modifier(CabinSheetDepthModifier())
    }
}

/// Reads the window's presented controller after layout. Presentation changes layout,
/// so this stays event-driven and does not poll.
private struct CabinModalProbe: UIViewRepresentable {
    var reduceMotion: Bool
    var onChange: (Bool) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.reduceMotion = reduceMotion
        view.onChange = onChange
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.reduceMotion = reduceMotion
        uiView.onChange = onChange
        uiView.report()
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: ()) {
        uiView.window?.rootViewController?.view.transform = .identity
    }

    final class ProbeView: UIView {
        var reduceMotion = false
        var onChange: ((Bool) -> Void)?
        private var last = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        func report() {
            let root = window?.rootViewController
            let next = Self.modalPresented(from: root)
            applyDepth(on: root, presented: next)
            guard next != last else { return }
            last = next
            DispatchQueue.main.async { [onChange] in
                onChange?(next)
            }
        }

        private func applyDepth(on root: UIViewController?, presented: Bool) {
            guard let view = root?.view else { return }
            let scale = CGFloat(CabinMotion.sheetScale(presented: presented, reduceMotion: reduceMotion))
            let transform = scale == 1 ? CGAffineTransform.identity : CGAffineTransform(scaleX: scale, y: scale)
            guard view.transform != transform else { return }
            let animations = {
                view.transform = transform
            }
            if reduceMotion || !UIView.areAnimationsEnabled {
                animations()
            } else {
                UIView.animate(
                    withDuration: 0.32,
                    delay: 0,
                    options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState],
                    animations: animations
                )
            }
        }

        static func modalPresented(from root: UIViewController?) -> Bool {
            var current = root
            var sawModal = false
            while let presented = current?.presentedViewController {
                if !(presented is UIAlertController) {
                    sawModal = true
                }
                current = presented
            }
            return sawModal
        }
    }
}
