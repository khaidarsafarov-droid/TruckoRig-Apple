import SwiftUI

/// Collapsible block of everything the parser found that the driver does not need for money or the route:
/// reference numbers, street/ZIP, weight, equipment and broker. Plain read-only text, never used in calculations.
struct AdditionalInfoView: View {
    let details: LoadDetails
    let broker: String?
    @State private var isExpanded = false

    private var referenceLine: String? {
        let refs = details.references
        let parts = [
            refs.pickupNumber.map { "PU# \($0)" }, refs.bolNumber.map { "BOL# \($0)" },
            refs.poNumber.map { "PO# \($0)" }, refs.apptNumber.map { "Appt# \($0)" },
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var addressLines: [String] {
        details.stops.compactMap { stop in
            let parts = [stop.street, stop.zip].compactMap { $0 }
            return parts.isEmpty ? nil : "\(stop.displayLocation): \(parts.joined(separator: ", "))"
        }
    }

    private var lines: [String] {
        var out: [String] = []
        if let broker { out.append(String(localized: "load.review.broker \(broker)")) }
        if let line = referenceLine { out.append(line) }
        if details.warnings.contains(.pickupNumberUsedAsId) { out.append(String(localized: "load.info.puAsId")) }
        if let weight = details.weightLbs {
            out.append(String(localized: "load.info.weight \(weight.formatted())"))
        }
        if let equipment = details.equipment { out.append(String(localized: "load.info.equipment \(equipment)")) }
        return out + addressLines
    }

    var body: some View {
        if !lines.isEmpty {
            DisclosureGroup(isExpanded: $isExpanded) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(lines, id: \.self) { line in
                        Text(line)
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, 4)
            } label: {
                Text("load.info.title")
                    .font(.appHeadline)
            }
            .tint(Color.brandGold)
            .accessibilityIdentifier("loadDetail.additionalInfo")
        }
    }
}

/// The text exactly as it was received, for checking the parsed numbers against the source.
struct OriginalSourceView: View {
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestText)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Spacing.standard)
            }
            .forestBackground()
            .navigationTitle("load.source")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("action.done") { dismiss() }
                }
            }
        }
    }
}
