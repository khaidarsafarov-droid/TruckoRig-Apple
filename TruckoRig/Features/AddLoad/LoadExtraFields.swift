import SwiftUI

/// Equipment and deadhead miles. Driven miles are loaded miles plus deadhead, as on Android.
struct LoadExtraFields: View {
    @Binding var draft: LoadDraft
    /// Deadhead is stored in miles; the field shows and accepts the user's unit (Android C18 parity).
    var system: MeasurementSystem = .miles

    var body: some View {
        Section("load.equipment") {
            Picker("load.equipment", selection: equipmentBinding) {
                Text("load.equipment.none").tag("")
                ForEach(EquipmentType.allCases) { type in
                    Text(title(type)).tag(type.rawValue)
                }
            }
            SoftNumberField(
                title: "load.deadhead",
                value: UnitEntry.distance(stored: $draft.deadheadMiles, system: system)
            )
            LabeledContent(UnitCopy.distanceStat(system)) {
                Text(Formatters.miles(draft.drivenMiles, system: system))
            }
        }
        // Broker and appointment times (GB-138 1.12, same fields as Android Add/Edit).
        Section {
            SoftTextField(title: "load.booking.broker", text: $draft.broker, autocapitalization: .words)
            HStack(spacing: Spacing.tight) {
                SoftTextField(
                    title: "load.booking.pickupTime",
                    text: $draft.pickupWindow,
                    placeholder: "load.booking.windowHint",
                    keyboard: .numbersAndPunctuation,
                    autocapitalization: .never
                )
                SoftTextField(
                    title: "load.booking.deliveryTime",
                    text: $draft.deliveryWindow,
                    placeholder: "load.booking.windowHint",
                    keyboard: .numbersAndPunctuation,
                    autocapitalization: .never
                )
            }
        }
    }

    private var equipmentBinding: Binding<String> {
        Binding(
            get: { draft.equipmentType ?? "" },
            set: { draft.equipmentType = $0.isEmpty ? nil : $0 }
        )
    }

    private func title(_ type: EquipmentType) -> LocalizedStringKey {
        switch type {
        case .dryVan: return "load.equipment.dryVan"
        case .reefer: return "load.equipment.reefer"
        case .flatbed: return "load.equipment.flatbed"
        case .powerOnly: return "load.equipment.powerOnly"
        case .amazonRelay: return "load.equipment.amazonRelay"
        case .boxTruck: return "load.equipment.boxTruck"
        case .cargoVan: return "load.equipment.cargoVan"
        case .other: return "load.equipment.other"
        }
    }
}
