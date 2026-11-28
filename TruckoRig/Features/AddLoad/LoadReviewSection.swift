import SwiftUI

/// What the parser noticed about a pasted load: broker, appointment windows, warnings and fields to double-check.
struct LoadReviewSection: View {
    let review: LoadReview
    let details: LoadDetails?
    /// Names of the filled fields the parser is unsure about (already localized).
    let checkNames: [String]

    private var hasContent: Bool {
        !(details?.stops.isEmpty ?? true) || review.pickupWindow?.summary != nil
            || review.deliveryWindow?.summary != nil || !review.flags.isEmpty || !checkNames.isEmpty
            || details != nil
    }

    var body: some View {
        if hasContent {
            Section("load.review.title") {
                if let stops = details?.stops, !stops.isEmpty {
                    ForEach(Array(stops.enumerated()), id: \.offset) { _, stop in
                        Label(stopText(stop), systemImage: stop.role == .intermediate
                              ? "circle.dotted" : (stop.role == .pickup ? "arrow.up.circle" : "arrow.down.circle"))
                    }
                } else {
                    if let pickup = review.pickupWindow?.summary {
                        Label(String(localized: "load.review.pickupWindow \(pickup)"), systemImage: "arrow.up.circle")
                    }
                    if let delivery = review.deliveryWindow?.summary {
                        Label(String(localized: "load.review.deliveryWindow \(delivery)"),
                              systemImage: "arrow.down.circle")
                    }
                }
                ForEach(ReviewFlag.allCases.filter { review.flags.contains($0) }, id: \.self) { flag in
                    Label(Self.text(for: flag), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.forestWarning)
                }
                if !checkNames.isEmpty {
                    Label(String(localized: "load.review.check \(checkNames.joined(separator: ", "))"),
                          systemImage: "eye")
                        .foregroundStyle(Color.forestWarning)
                }
                if let details {
                    AdditionalInfoView(details: details, broker: review.broker)
                }
            }
            .font(.appCaption)
            .accessibilityIdentifier("addLoad.review")
        }
    }

    private func stopText(_ stop: StopDetail) -> String {
        [stop.displayLocation, stop.windowSummary].compactMap { $0 }.joined(separator: " · ")
    }

    static func text(for flag: ReviewFlag) -> String {
        switch flag {
        case .rpmLow: return String(localized: "load.review.flag.rpmLow")
        case .rpmHigh: return String(localized: "load.review.flag.rpmHigh")
        case .revised: return String(localized: "load.review.flag.revised")
        case .pickupAfterDelivery: return String(localized: "load.review.flag.pickupAfterDelivery")
        case .stopOrder: return String(localized: "load.review.flag.stopOrder")
        }
    }
}
