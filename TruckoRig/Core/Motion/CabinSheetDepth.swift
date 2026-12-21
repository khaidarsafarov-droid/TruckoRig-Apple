import SwiftUI
import UIKit

/// Scales and dims the presenter while a sheet, cover, or preview is open.
struct CabinSheetDepthModifier: ViewModifier {
    @Environment(\.cabinReduceMotion) private var reduceMotion
    @State private var presented = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(CGFloat(CabinMotion.sheetScale(presented: presented, reduceMotion: reduceMotion)))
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
                CabinModalProbe { presented = $0 }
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
    var onChange: (Bool) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.onChange = onChange
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        uiView.onChange = onChange
        uiView.report()
    }

    final class ProbeView: UIView {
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
            let next = Self.modalPresented(from: window?.rootViewController)
            guard next != last else { return }
            last = next
            DispatchQueue.main.async { [onChange] in
                onChange?(next)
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
