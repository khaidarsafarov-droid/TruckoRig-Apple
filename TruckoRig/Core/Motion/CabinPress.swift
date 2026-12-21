import SwiftUI

/// Spring press used by primary buttons and tappable cards. Reduce Motion keeps the control still.
struct CabinPressButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = CGFloat(CabinMotion.pressScale)
    @Environment(\.cabinReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressedScale : 1)
            .animation(reduceMotion ? nil : CabinMotionStyle.pressSpring, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == CabinPressButtonStyle {
    static var cabinPress: CabinPressButtonStyle { CabinPressButtonStyle() }
}

enum CabinMotionStyle {
    static let pressSpring = Animation.spring(response: 0.28, dampingFraction: 0.62)
    static let pillSpring = Animation.spring(response: 0.38, dampingFraction: 0.72)
    static let sheetEase = Animation.timingCurve(0.3, 0, 0.1, 1, duration: 0.32)
    static let settleSpring = Animation.spring(response: 0.34, dampingFraction: 0.78)
}
