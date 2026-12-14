import SwiftUI
import UIKit

struct NotificationsSettingsSection: View {
    let model: NotificationSettingsModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section("Notifications") {
            switch model.state {
            case .unsupported:
                status("This server doesn’t support notifications. Check Activity for updates.", icon: "bell.slash", id: "unsupported")
            case .off:
                Button {
                    setEnabled(true)
                } label: {
                    Label("Enable notifications", systemImage: "bell")
                        .frame(minHeight: AvenSpacing.minTapTarget)
                }
                .accessibilityIdentifier("notifications.enable")
            case .pending(let enabling):
                ProgressView(enabling ? "Enabling notifications…" : "Turning off notifications…")
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notifications.pending")
            case .enabled:
                status("Notifications enabled", icon: "checkmark.circle", id: "enabled")
                Button("Turn off notifications") { setEnabled(false) }
                    .frame(minHeight: AvenSpacing.minTapTarget)
                    .accessibilityIdentifier("notifications.disable")
            case .failed:
                notice(
                    "Couldn’t enable notifications.", tone: .error, icon: "exclamationmark.triangle", id: "failed",
                    action: .init(title: "Try again", identifier: "notifications.retry") { setEnabled(true) })
            case .denied:
                notice(
                    "Allow notifications for Aven in iOS Settings.", tone: .warning, icon: "bell.slash", id: "denied",
                    action: .init(title: "Open Settings", identifier: "notifications.openSettings", perform: openNotificationSettings))
            }
        }
        .listRowBackground(Color.aven.card)
    }

    private func status(_ title: LocalizedStringKey, icon: String, id: String) -> some View {
        Label(title, systemImage: icon)
            .foregroundStyle(Color.aven.foregroundSoft)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("notifications.\(id)")
    }

    private func notice(
        _ message: LocalizedStringKey, tone: NoticeBanner.Tone, icon: String, id: String, action: NoticeBanner.Action
    ) -> some View {
        NoticeBanner(tone: tone, systemImage: icon, message: Text(message), action: action, messageIdentifier: "notifications.\(id)")
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
    }

    private func setEnabled(_ enabled: Bool) {
        Task { await model.setEnabled(enabled) }
    }

    private func openNotificationSettings() {
        guard let notifications = URL(string: UIApplication.openNotificationSettingsURLString) else { return }
        openURL(notifications) { accepted in
            if !accepted, let appSettings = URL(string: UIApplication.openSettingsURLString) {
                openURL(appSettings)
            }
        }
    }
}

#if DEBUG
#Preview("Notification errors, AX3") {
    List {
        NotificationsSettingsSection(
            model: NotificationSettingsModel(state: .failed, changePreference: { _ in .enabled }))
        NotificationsSettingsSection(model: MockNotificationSettings.denied.makeModel())
    }
    .listStyle(.insetGrouped)
    .scrollContentBackground(.hidden)
    .background(Color.aven.background)
    .previewChrome()
    .dynamicTypeSize(.accessibility3)
}
#endif
