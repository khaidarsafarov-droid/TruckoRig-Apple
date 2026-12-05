import SwiftUI

/// Type list for a file opened from Files, Mail, or another app.
struct InboundTypePicker: View {
    var fileName: String
    var onPick: (InboundFileKind) -> Void
    @Environment(\.dismiss) private var dismiss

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
                }
                Section {
                    ForEach(InboundFileKind.pickerOrder, id: \.self) { kind in
                        Button {
                            onPick(kind)
                            dismiss()
                        } label: {
                            Text(LocalizedStringKey(kind.titleKey))
                                .font(.appBodyMedium)
                                .foregroundStyle(Color.forestText)
                        }
                    }
                }
            }
            .navigationTitle("share.choose.title")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
