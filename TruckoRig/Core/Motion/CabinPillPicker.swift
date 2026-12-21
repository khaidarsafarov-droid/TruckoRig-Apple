import SwiftUI

/// One choice in the sliding-pill selector.
struct CabinPillOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: Text

    var id: Value { value }

    init(_ value: Value, title: LocalizedStringKey) {
        self.value = value
        self.title = Text(title)
    }

    init(_ value: Value, verbatim: String) {
        self.value = value
        self.title = Text(verbatim: verbatim)
    }
}

/// Segmented control whose gold/indigo pill slides between tabs with a spring.
struct CabinPillPicker<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [CabinPillOption<Value>]
    var accessibilityName: LocalizedStringKey?

    @Namespace private var pill
    @Environment(\.cabinReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                Button {
                    select(option.value)
                } label: {
                    option.title
                        .font(.appCaptionMedium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(selection == option.value ? Color.forestOnPrimary : Color.forestText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.horizontal, 6)
                        .background {
                            if selection == option.value {
                                Capsule()
                                    .fill(Color.forestPrimary)
                                    .matchedGeometryEffect(id: "cabin.pill", in: pill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.cabinPress)
                .accessibilityAddTraits(selection == option.value ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color.forestSurfaceMuted, in: Capsule())
        .animation(reduceMotion ? nil : CabinMotionStyle.pillSpring, value: selection)
        .accessibilityElement(children: .contain)
        .modifier(CabinPillName(name: accessibilityName))
    }

    private func select(_ value: Value) {
        guard value != selection else { return }
        if reduceMotion {
            selection = value
        } else {
            withAnimation(CabinMotionStyle.pillSpring) { selection = value }
        }
    }
}

private struct CabinPillName: ViewModifier {
    var name: LocalizedStringKey?

    func body(content: Content) -> some View {
        if let name {
            content.accessibilityLabel(name)
        } else {
            content
        }
    }
}
