import SwiftUI

/// Compact Midnight & Gold sheet shown inside the system share panel.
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

            if model.phase != .checking && model.phase != .chooseType {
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

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("share.choose.title")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.heroText)
            Text("share.choose.body")
                .font(.callout)
                .foregroundStyle(Color.heroText.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            if InboundFileCatalog.showsXlsHint(model.fileFormats) {
                Text("share.choose.xls")
                    .font(.callout)
                    .foregroundStyle(Color.heroText.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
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
            .background(
                Color.white.opacity(model.selectedKind == nil ? 0.08 : 0.16),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            Button(action: model.finish) {
                Text("share.done")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.heroText)
        }
    }

    private var showsOpen: Bool {
        switch model.phase {
        case .added:
            return true
        case .duplicate, .filed:
            return true
        case .checking, .chooseType, .unsupported, .unavailable:
            return false
        case .failed:
            return false
        }
    }

    private var message: LocalizedStringKey {
        switch model.phase {
        case .checking:
            return "share.checking"
        case .added(let partial, let many):
            if many { return "share.added.many" }
            return partial ? "share.added.partial" : "share.added"
        case .duplicate:
            return "share.duplicate"
        case .chooseType:
            return "share.choose.title"
        case .filed:
            return "share.filed"
        case .unsupported:
            return "share.unsupported.body"
        case .unavailable:
            return "share.unavailable"
        case .failed:
            return "share.failed"
        }
    }
}
