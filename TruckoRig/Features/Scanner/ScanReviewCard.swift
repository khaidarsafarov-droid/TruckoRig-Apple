import SwiftUI

/// The recognized fields of a scan (unified review, stage 3): the business date first, then the money, each with a
/// badge. Emerald = read from a label, amber = check it, red = not found. Mirrors Android `ScanReviewCard`.
/// Amber warning: the same amount is already saved on that day or the day next to it. Android `ScanDuplicateBanner`.
struct ScanDuplicateBanner: View {
    let match: SavedAmount

    var body: some View {
        let money = ScanReviewFormat.money(match.totalCents)
        let day = ScanReviewFormat.value(key: "date", raw: match.date)
        Text("scanner.duplicateWarning \(money) \(day)")
            .font(.appBody)
            .foregroundStyle(Color.forestText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color.forestWarning.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.forestWarning.opacity(0.6), lineWidth: 1))
            .accessibilityIdentifier("uitest.scanDuplicateBanner")
    }
}

struct ScanReviewCard: View {
    let review: ScanReview

    var body: some View {
        SoftCard {
            Text("scanner.review.title")
                .font(.appHeadline)
                .foregroundStyle(Color.forestText)
            ForEach(review.fields.filter { $0.key != "pickupOnly" }, id: \.key) { field in
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label(field.key))
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                        Text(field.value.map { ScanReviewFormat.value(key: field.key, raw: $0) } ?? "—")
                            .font(.appBodyMedium)
                            .foregroundStyle(Color.forestText)
                    }
                    Spacer()
                    badge(field.badge)
                }
                .frame(minHeight: 40)
            }
            if review.needsDeliveryConfirm {
                Text("scanner.review.confirmDelivery")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestWarning)
            }
        }
        .accessibilityIdentifier("uitest.scanReviewCard")
    }

    private func label(_ key: String) -> LocalizedStringKey {
        switch key {
        case "date", "weekEndDate":
            switch review.dateRole {
            case "fill_date": return "scanner.review.fillDate"
            case "week_ending": return "scanner.review.weekEnding"
            default: return "scanner.review.deliveryDate"
            }
        case "totalCents": return "scanner.review.total"
        case "gallonsMilli": return "scanner.review.gallons"
        case "ppgMilli": return "scanner.review.ppg"
        case "grossCents": return "scanner.review.gross"
        case "netCents": return "scanner.review.net"
        default: return LocalizedStringKey(key)
        }
    }

    private func badge(_ badge: ReviewBadge) -> some View {
        let (title, color): (LocalizedStringKey, Color) = {
            switch badge {
            case .confirmed: return ("scanner.badge.confirmed", .forestSuccess)
            case .check: return ("scanner.badge.check", .forestWarning)
            case .missing: return ("scanner.badge.missing", .forestError)
            }
        }()
        return Text(title)
            .font(.appCaptionMedium)
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
            .overlay(Capsule().stroke(color.opacity(0.6), lineWidth: 1))
    }
}
