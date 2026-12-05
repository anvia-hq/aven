import SwiftUI

struct NotificationRouteStateView: View {
    let failure: NotificationRouteFailure?
    let onRecover: () -> Void

    var body: some View {
        NavigationStack {
            Group {
                if let failure {
                    switch failure {
                    case .signInRequired:
                        recovery(
                            "Sign in required", message: "Sign in to the server in Settings.",
                            icon: "lock", action: "Open Settings")
                    case .missingProfile:
                        recovery(
                            "Server profile unavailable", message: "Add or choose a server in Settings.",
                            icon: "server.rack", action: "Open Settings")
                    case .unavailable, .denied:
                        recovery(
                            "Thread unavailable", message: "This thread can’t be opened from the notification.",
                            icon: "bubble.left.and.exclamationmark.bubble.right", action: "Back to Threads")
                    }
                } else {
                    ProgressView("Opening thread…")
                        .padding(AvenSpacing.lg)
                        .accessibilityIdentifier("notificationRoute.loading")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.aven.background)
            .navigationTitle("Notification")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func recovery(
        _ title: LocalizedStringKey, message: LocalizedStringKey, icon: String, action: LocalizedStringKey
    ) -> some View {
        StateView(
            title: title, systemImage: icon, message: Text(message),
            action: .init(title: action, identifier: "notificationRoute.recover", perform: onRecover)
        )
    }
}

#if DEBUG
#Preview("Opening a notification") {
    NotificationRouteStateView(failure: nil) {}
        .previewChrome()
}

#Preview("Access revoked, AX3") {
    NotificationRouteStateView(failure: .denied) {}
        .previewChrome()
        .dynamicTypeSize(.accessibility3)
}
#endif
