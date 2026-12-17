import AVFoundation
import CoreLocation
import SwiftUI
import UIKit
import UserNotifications

/// Where the journal lives. There is no account, no analytics and no server.
struct PrivacyView: View {
    var body: some View {
        List {
            Section {
                Label("privacy.badge", systemImage: "iphone")
                    .font(.appHeadline)
                    .foregroundStyle(Color.forestPrimary)
                Text("privacy.loads.title")
                    .font(.appBodyMedium)
                Text("privacy.loads.body")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            .listRowBackground(Color.forestCard)

            Section("privacy.notCollected") {
                Text("privacy.notCollected.body")
                    .font(.appCaption)
                    .foregroundStyle(Color.forestTextSecondary)
            }
            .listRowBackground(Color.forestCard)

            PermissionStatusSection()
                .listRowBackground(Color.forestCard)

            Section {
                LegalDocumentLinks()
                SupportContactRow()
            }
            .listRowBackground(Color.forestCard)
        }
        .scrollContentBackground(.hidden)
        .forestBackground()
        .navigationTitle("screen.privacy")
    }
}

/// GB-138 4.18: what the phone allows today, with a way to change it.
private struct PermissionStatusSection: View {
    enum Status { case allowed, denied, notAsked }

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var notifications: Status = .notAsked
    @State private var refresh = 0

    var body: some View {
        Section("privacy.permissions") {
            row("privacy.permission.camera", systemImage: "camera", status: camera)
            row("privacy.permission.location", systemImage: "location", status: location)
            row("privacy.permission.notifications", systemImage: "bell", status: notifications)
            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            } label: {
                Label("privacy.permission.openSettings", systemImage: "gear")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .accessibilityIdentifier("qa.privacy.openSettings")
        }
        .id(refresh)
        .task(id: refresh) { notifications = await notificationStatus() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refresh += 1 }
        }
    }

    private var camera: Status {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    private var location: Status {
        switch CLLocationManager().authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    private func notificationStatus() async -> Status {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    private func row(_ title: LocalizedStringKey, systemImage: String, status: Status) -> some View {
        LabeledContent {
            Text(statusKey(status))
                .font(.appCaptionMedium)
                .foregroundStyle(status == .allowed ? Color.forestSuccess : Color.forestTextSecondary)
        } label: {
            Label(title, systemImage: systemImage)
        }
    }

    private func statusKey(_ status: Status) -> LocalizedStringKey {
        switch status {
        case .allowed: return "privacy.permission.allowed"
        case .denied: return "privacy.permission.denied"
        case .notAsked: return "privacy.permission.notAsked"
        }
    }
}
