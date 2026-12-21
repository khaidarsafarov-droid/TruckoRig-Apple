import SwiftUI

/// Midnight & Gold win: a bouncy check and a short gold fleck burst. Does not loop.
struct CabinCelebrationOverlay: View {
    let win: CabinWin
    var onFinished: () -> Void

    @Environment(\.cabinReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var popped = false
    @State private var burst = false

    var body: some View {
        ZStack {
            if !reduceMotion {
                flecks
            }
            check
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .onAppear(perform: play)
    }

    private var check: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 64, weight: .semibold))
            .foregroundStyle(Color.brandGold)
            .shadow(color: Color.brandGold.opacity(colorScheme == .dark ? 0.55 : 0.28), radius: 12)
            .scaleEffect(popped || reduceMotion ? 1 : 0.4)
            .opacity(popped || reduceMotion ? 1 : 0)
    }

    private var flecks: some View {
        ForEach(0..<CabinMotion.celebrationFlecks, id: \.self) { index in
            Circle()
                .fill(index.isMultiple(of: 2) ? Color.goldStart : Color.brandGold)
                .frame(width: 7, height: 7)
                .offset(fleckOffset(index))
                .opacity(burst ? 0 : 0.95)
        }
    }

    private func fleckOffset(_ index: Int) -> CGSize {
        let angle = (Double(index) / Double(CabinMotion.celebrationFlecks)) * .pi * 2
        let radius: Double = burst ? 78 : 8
        return CGSize(width: cos(angle) * radius, height: sin(angle) * radius)
    }

    private var label: Text {
        switch win {
        case .goalReached: return Text("goal.status.met")
        case .loadCompleted: return Text("load.markedDelivered")
        case .loadSaved, .imported: return Text("action.save")
        }
    }

    private func play() {
        if reduceMotion {
            popped = true
        } else {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.58)) { popped = true }
            withAnimation(.easeOut(duration: 0.55).delay(0.08)) { burst = true }
        }
        let wait = Double(CabinMotion.durationMs(reduceMotion: reduceMotion, normalMs: CabinMotion.celebrationMs))
        let nanos = UInt64(max(wait, reduceMotion ? 450 : wait) * 1_000_000)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: nanos)
            onFinished()
        }
    }
}
