import SwiftUI
import UIKit

/// Compact Midnight & Gold sheet: preview first, then Auto-fill or Cancel.
struct ShareExtensionScreen: View {
    @Bindable var model: ShareExtensionModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Image(systemName: "truck.box.fill")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color.brandGoldInk)
                    Text("share.title")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color.heroText)
                    Spacer(minLength: 0)
                }

                Group {
                    if model.phase == .checking {
                        HStack(spacing: 12) {
                            ProgressView()
                                .tint(Color.brandGoldInk)
                            Text("share.checking")
                                .font(.body)
                                .foregroundStyle(Color.heroText)
                        }
                    } else if model.phase == .preview {
                        preview
                    } else if model.phase == .chooseType {
                        typePicker
                    } else if model.phase == .unsupported {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("share.unsupported.title")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.heroText)
                            Text("share.unsupported.body")
                                .font(.body)
                                .foregroundStyle(Color.heroText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Text(message)
                            .font(.body)
                            .foregroundStyle(Color.heroText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                if model.phase != .checking && model.phase != .chooseType && model.phase != .preview {
                    VStack(spacing: 10) {
                        if showsOpen {
                            Button(action: model.openHost) {
                                Text("share.open")
                                    .font(.body.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.goldOnGold)
                            .background(
                                LinearGradient(
                                    colors: [Color.goldStart, Color.goldEnd],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                        }
                        Button(action: model.finish) {
                            Text("share.done")
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.heroText)
                    }
                }
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(hex: "0D0F1E"))
        .preferredColorScheme(.dark)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.previewName)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.heroText)
            if let pages = model.pdfPages {
                Text("share.preview.pages \(pages)")
                    .font(.caption)
                    .foregroundStyle(Color.heroText.opacity(0.8))
            }
            if InboundFileCatalog.showsXlsHint(model.previewFormat) {
                Text("share.choose.xls")
                    .font(.callout)
                    .foregroundStyle(Color.heroText.opacity(0.8))
            }
            if let image = model.previewImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else if !model.previewText.isEmpty {
                Text(String(model.previewText.prefix(1200)))
                    .font(.callout)
                    .foregroundStyle(Color.heroText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.verdict.showsCategoryPill, let kind = model.verdict.kind {
                Text(LocalizedStringKey(kind.titleKey))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.16), in: Capsule())
                    .foregroundStyle(Color.heroText)
            }
            if let remaining = model.remainingFree {
                Text("share.smart.remaining \(remaining)")
                    .font(.caption)
                    .foregroundStyle(Color.heroText.opacity(0.8))
            }
            Button(action: model.autoFill) {
                Text("share.smart.autofill")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.goldOnGold)
            .background(
                LinearGradient(
                    colors: [Color.goldStart, Color.goldEnd],
                    startPoint: .leading,
                    endPoint: .trailing
                ),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            Button(action: model.cancel) {
                Text("share.preview.back")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.heroText)
        }
    }

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("share.choose.title")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.heroText)
            if let kind = model.verdict.kind {
                Text("share.smart.looksLike \(looksLikeTitle(kind))")
                    .font(.callout)
                    .foregroundStyle(Color.heroText.opacity(0.8))
            }
            ForEach(InboundFileCatalog.rows(for: model.fileFormats), id: \.kind) { row in
                Button {
                    model.select(row.kind)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LocalizedStringKey(row.kind.titleKey))
                            .font(.body.weight(.semibold))
                        if !row.enabled {
                            Text("share.choose.unavailable")
                                .font(.caption)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                }
                .buttonStyle(.plain)
                .disabled(!row.enabled)
                .foregroundStyle(row.enabled ? Color.goldOnGold : Color.heroText.opacity(0.38))
                .background(
                    model.selectedKind == row.kind ? Color.white.opacity(0.16) : Color.white.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
            Button {
                Task { await model.confirm() }
            } label: {
                Text("share.choose.import")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.plain)
            .disabled(model.selectedKind == nil)
            .foregroundStyle(Color.goldOnGold)
            Button(action: model.cancel) {
                Text("share.preview.back")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.heroText)
        }
    }

    private func looksLikeTitle(_ kind: InboundFileKind) -> String {
        String(localized: String.LocalizationValue(kind.titleKey))
    }

    private var showsOpen: Bool {
        switch model.phase {
        case .handedOff, .paywall:
            return true
        case .checking, .preview, .chooseType, .unsupported, .unavailable, .failed:
            return false
        }
    }

    private var message: LocalizedStringKey {
        switch model.phase {
        case .checking:
            return "share.checking"
        case .preview:
            return "share.preview.title"
        case .chooseType:
            return "share.choose.title"
        case .paywall:
            return "share.smart.paywall"
        case .handedOff:
            return "share.smart.handedOff"
        case .unsupported:
            return "share.unsupported.body"
        case .unavailable:
            return "share.unavailable"
        case .failed:
            return "share.failed"
        }
    }
}
