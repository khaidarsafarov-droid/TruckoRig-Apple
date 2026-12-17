import SwiftUI

/// A saved new load whose pickup is still ahead; the driver chooses its alarm (area 1 parity 10).
struct LoadAlarmOffer: Identifiable {
    let load: Load
    let offer: LoadAlarmPlanner.Offer
    var id: UUID { load.id }
}

/// Midnight & Gold card like the restore preview: 2 h before (suggested, gold), 1 h before,
/// a custom time, or no alarm. Same choices as Android AddLoadAlarmOfferDialog.
struct AddLoadAlarmOfferView: View {
    let prompt: LoadAlarmOffer
    let onChoose: (Date) -> Void
    let onSkip: () -> Void

    @State private var pickingCustom = false
    @State private var customDate = Date()
    @State private var customError = false

    var body: some View {
        ZStack {
            Color.forestBackground.opacity(0.72)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                Text("load.alarm.offer.title")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(.appBody)
                    .foregroundStyle(Color.forestTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if pickingCustom {
                    customPicker
                } else {
                    choices
                }
            }
            .padding(20)
            .background(Color.forestCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("addLoad.alarmOffer")
    }

    private var message: String {
        let start = prompt.offer.pickup.formatted(date: .abbreviated, time: .shortened)
        let trip = prompt.load.tripId.trimmingCharacters(in: .whitespacesAndNewlines)
        if trip.isEmpty { return String(localized: "load.alarm.offer.messageNoTrip \(start)") }
        return String(localized: "load.alarm.offer.message \(trip) \(start)")
    }

    @ViewBuilder
    private var choices: some View {
        ForEach(prompt.offer.availablePresets, id: \.self) { preset in
            let at = LoadAlarmPlanner.trigger(pickup: prompt.offer.pickup, preset: preset)
            optionButton(presetLabel(preset, at: at), suggested: preset == .twoHours,
                         id: "addLoad.alarm.\(preset.hoursBefore)h") {
                onChoose(at)
            }
        }
        optionButton(Text("load.alarm.offer.custom"), suggested: false, id: "addLoad.alarm.custom") {
            customDate = defaultCustomDate
            customError = false
            pickingCustom = true
        }
        Button(action: onSkip) {
            Text("load.alarm.offer.skip")
                .font(.appBody)
                .foregroundStyle(Color.forestTextSecondary)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("addLoad.alarm.skip")
    }

    @ViewBuilder
    private var customPicker: some View {
        let now = Date()
        DatePicker(
            "load.alarm.offer.customTitle",
            selection: $customDate,
            in: now...max(now, prompt.offer.pickup),
            displayedComponents: [.date, .hourAndMinute]
        )
        .datePickerStyle(.compact)
        .tint(Color.brandGold)
        .foregroundStyle(Color.forestText)
        .accessibilityIdentifier("addLoad.alarm.customPicker")
        if customError {
            Text("load.alarm.offer.invalidCustom")
                .font(.appCaption)
                .foregroundStyle(Color.forestError)
        }
        HStack(spacing: 12) {
            Button {
                pickingCustom = false
            } label: {
                Text("action.cancel")
                    .font(.appBody)
                    .foregroundStyle(Color.forestText)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Color.forestSurfaceMuted, in: Capsule())
            }
            .buttonStyle(.plain)
            Button {
                if LoadAlarmPlanner.isValid(trigger: customDate, pickup: prompt.offer.pickup) {
                    onChoose(customDate)
                } else {
                    customError = true
                }
            } label: {
                Text("load.alarm.offer.set")
                    .font(.appBodyMedium)
                    .foregroundStyle(Color.goldOnGold)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Color.brandGold, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("addLoad.alarm.customSet")
        }
    }

    private var defaultCustomDate: Date {
        let twoHours = LoadAlarmPlanner.trigger(pickup: prompt.offer.pickup, preset: .twoHours)
        let candidate = max(twoHours, Date().addingTimeInterval(5 * 60))
        return min(candidate, prompt.offer.pickup.addingTimeInterval(-60))
    }

    private func presetLabel(_ preset: LoadAlarmPlanner.Preset, at: Date) -> Text {
        let name = preset == .twoHours
            ? String(localized: "load.alarm.offer.twoHours")
            : String(localized: "load.alarm.offer.oneHour")
        return Text(name) + Text(verbatim: " · ") + Text(at.formatted(date: .omitted, time: .shortened))
    }

    private func optionButton(_ label: Text, suggested: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label
                .font(suggested ? .appBodyMedium : .appBody)
                .foregroundStyle(suggested ? Color.goldOnGold : Color.forestText)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background {
                    if suggested {
                        Capsule().fill(Color.brandGold)
                    } else {
                        Capsule().fill(Color.forestSurfaceMuted)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}
