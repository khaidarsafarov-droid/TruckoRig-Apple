import SwiftUI

/// Edits a single pickup or delivery.
struct StopEditorView: View {

    @Binding var stop: StopDraft
    @Environment(\.dismiss) private var dismiss

    @State private var draft: StopDraft
    @State private var hasSchedule: Bool
    @State private var scheduledTime: Date
    @FocusState private var focus: StopField?

    private enum StopField: Hashable {
        case facility, city, state, zip, note
    }

    init(stop: Binding<StopDraft>) {
        _stop = stop
        _draft = State(initialValue: stop.wrappedValue)
        _hasSchedule = State(initialValue: stop.wrappedValue.scheduledTime != nil)
        _scheduledTime = State(initialValue: stop.wrappedValue.scheduledTime ?? Date())
    }

    var body: some View {
        NavigationStack {
            FocusedForm(focus: $focus) {
                Section {
                    CabinPillPicker(
                        selection: $draft.type,
                        options: [
                            CabinPillOption(StopType.pickup, title: "stop.type.pickup"),
                            CabinPillOption(StopType.delivery, title: "stop.type.delivery"),
                        ],
                        accessibilityName: "stop.type"
                    )
                }

                Section("stop.location") {
                    TextField("stop.facility", text: facilityBinding)
                        .textInputAutocapitalization(.characters)
                        .focused($focus, equals: .facility)
                        .id(StopField.facility)
                    TextField("stop.city", text: $draft.city)
                        .focused($focus, equals: .city)
                        .id(StopField.city)
                    TextField("stop.state", text: stateBinding)
                        .textInputAutocapitalization(.characters)
                        .focused($focus, equals: .state)
                        .id(StopField.state)
                    TextField("stop.zip", text: $draft.zip)
                        .keyboardType(.numbersAndPunctuation)
                        .focused($focus, equals: .zip)
                        .id(StopField.zip)
                }

                Section("stop.schedule") {
                    Toggle("stop.hasSchedule", isOn: $hasSchedule)
                    if hasSchedule {
                        DatePicker("stop.scheduledTime", selection: $scheduledTime)
                    }
                }

                Section("stop.notes") {
                    TextField("stop.note", text: noteBinding, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($focus, equals: .note)
                        .id(StopField.note)
                        .accessibilityIdentifier(KeyboardField.stopNote)
                }
            }
            .navigationTitle(draft.type == .pickup ? "stop.type.pickup" : "stop.type.delivery")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("action.done") {
                        apply()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("action.cancel") { dismiss() }
                }
            }
        }
    }

    private func apply() {
        var updated = draft
        updated.state = USStates.normalize(updated.state)
        updated.scheduledTime = hasSchedule ? scheduledTime : nil
        // The raw Relay text no longer describes the appointment once it is edited by hand.
        if hasSchedule { updated.scheduledTimeRaw = "" }
        let locationChanged = updated.city != stop.city
            || updated.state != stop.state
            || updated.zip != stop.zip
        if locationChanged || updated.fullAddress.isEmpty {
            updated.fullAddress = StopDraft.rebuiltAddress(
                city: updated.city,
                state: updated.state,
                zip: updated.zip
            )
        }
        stop = updated
    }

    private var facilityBinding: Binding<String> {
        Binding(get: { draft.facility ?? "" }, set: { draft.facility = $0.nonEmpty })
    }

    private var stateBinding: Binding<String> {
        Binding(get: { draft.state }, set: { draft.state = String($0.prefix(20)) })
    }

    private var noteBinding: Binding<String> {
        Binding(get: { draft.note ?? "" }, set: { draft.note = $0.nonEmpty })
    }
}

/// Compact stop row used inside the add and edit forms.
struct StopRowView: View {
    let stop: StopDraft

    var body: some View {
        HStack(spacing: Spacing.tight) {
            Text(stop.type.shortLabel)
                .font(.appCaptionMedium)
                .foregroundStyle(stop.type == .pickup ? Color.forestPrimary : Color.forestAccent)
                .frame(width: 40, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(stop.cityState.isEmpty ? String(localized: "stop.unnamed") : stop.cityState)
                    .font(.appBody)
                    .foregroundStyle(Color.forestText)
                if let schedule = stop.scheduledTime {
                    Text(DateUtils.dateTime(schedule))
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                } else if !stop.scheduledTimeRaw.isEmpty {
                    Text(stop.scheduledTimeRaw)
                        .font(.appCaption)
                        .foregroundStyle(Color.forestTextSecondary)
                }
            }
            Spacer()
            if let facility = stop.facility {
                Text(facility)
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    @Previewable @State var stop = StopDraft(
        type: .pickup,
        facility: "SWF2",
        city: "Garner",
        state: "NC",
        scheduledTime: Date()
    )

    StopEditorView(stop: $stop)
}
