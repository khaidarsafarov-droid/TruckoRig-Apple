import SwiftUI

/// What the parser noticed about a pasted load: broker, appointment windows, warnings and fields to double-check.
struct LoadReviewSection: View {
    let review: LoadReview
    /// Names of the filled fields the parser is unsure about (already localized).
    let checkNames: [String]

    private var hasContent: Bool {
        review.broker != nil || review.pickupWindow?.summary != nil || review.deliveryWindow?.summary != nil
            || !review.flags.isEmpty || !checkNames.isEmpty
    }

    var body: some View {
        if hasContent {
            Section("load.review.title") {
                if let broker = review.broker {
                    Label(String(localized: "load.review.broker \(broker)"), systemImage: "building.2")
                }
                if let pickup = review.pickupWindow?.summary {
                    Label(String(localized: "load.review.pickupWindow \(pickup)"), systemImage: "arrow.up.circle")
                }
                if let delivery = review.deliveryWindow?.summary {
                    Label(String(localized: "load.review.deliveryWindow \(delivery)"), systemImage: "arrow.down.circle")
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
            }
            .font(.appCaption)
            .accessibilityIdentifier("addLoad.review")
        }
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
