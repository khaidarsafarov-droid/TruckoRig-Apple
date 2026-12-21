import SwiftUI

/// Type list for a file opened from Files, Mail, or another app.
struct InboundTypePicker: View {
    var fileName: String
    var format: InboundFileFormat
    var suggested: InboundFileKind?
    var looksLike: InboundFileKind? = nil
    var onImport: (InboundFileKind) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: InboundFileKind?

    init(
        fileName: String,
        format: InboundFileFormat,
        suggested: InboundFileKind? = nil,
        looksLike: InboundFileKind? = nil,
        onImport: @escaping (InboundFileKind) -> Void
    ) {
        self.fileName = fileName
        self.format = format
        self.suggested = suggested
        self.looksLike = looksLike
        self.onImport = onImport
        let rows = InboundFileCatalog.rows(for: format)
        _selected = State(initialValue: InboundFileCatalog.selection(rows, preselect: suggested))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("share.choose.body")
                        .font(.appBody)
                        .foregroundStyle(Color.forestTextSecondary)
                    Text(fileName)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                    if InboundFileCatalog.showsXlsHint(format) {
                        Text("share.choose.xls")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                    if let looksLike {
                        Text("share.smart.looksLike \(looksLikeTitle(looksLike))")
                            .font(.appCaption)
                            .foregroundStyle(Color.forestTextSecondary)
                    }
                }
                Section {
                    ForEach(InboundFileCatalog.rows(for: format), id: \.kind) { row in
                        Button {
                            selected = row.kind
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(LocalizedStringKey(row.kind.titleKey))
                                    .font(.appBodyMedium)
                                if !row.enabled {
                                    Text("share.choose.unavailable")
                                        .font(.appCaption)
                                }
                            }
                        }
                        .disabled(!row.enabled)
                        .foregroundStyle(row.enabled ? Color.forestText : Color.forestTextSecondary)
                    }
                }
            }
            .navigationTitle("share.choose.title")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                Button {
                    guard let selected else { return }
                    onImport(selected)
                    dismiss()
                } label: {
                    Text("share.choose.import")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .disabled(selected == nil)
                .padding()
            }
        }
    }

    private func looksLikeTitle(_ kind: InboundFileKind) -> String {
        String(localized: String.LocalizationValue(kind.titleKey))
    }
}
