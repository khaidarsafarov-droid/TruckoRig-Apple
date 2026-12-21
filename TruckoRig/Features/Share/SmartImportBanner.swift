import SwiftUI

/// Compact chip on a pre-filled form: detected type and a Change action.
struct SmartImportBanner: View {
    var kind: InboundFileKind
    var onChange: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("share.smart.detected")
                .font(.appCaption)
                .foregroundStyle(Color.forestTextSecondary)
            Text(LocalizedStringKey(kind.titleKey))
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestText)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.brandGold.opacity(0.22), in: Capsule())
            Spacer(minLength: 0)
            Button("share.smart.change", action: onChange)
                .font(.appCaptionMedium)
                .foregroundStyle(Color.forestPrimary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.forestSurfaceMuted, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("qa.smartImport.banner")
    }
}
