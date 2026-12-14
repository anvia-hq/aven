import SwiftUI

struct ThreadReadOnlyBanner: View {
    let reason: ThreadReadOnlyReason
    var updatedAt: Date? = nil
    var onSignIn: (() -> Void)? = nil
    var onRetry: (() -> Void)? = nil

    var body: some View {
        switch reason {
        case .offline:
            TimelineView(.periodic(from: .now, by: 60)) { context in
                NoticeBanner(
                    tone: .warning,
                    systemImage: "wifi.slash",
                    message: offlineMessage(now: context.date),
                    action: onRetry.map { .init(title: "Retry", identifier: "offlineRetryButton", perform: $0) },
                    messageIdentifier: onRetry == nil ? nil : "offlineBanner"
                )
            }
            .accessibilityIdentifier(ifPresent: onRetry == nil ? "offlineBanner" : nil)
        case .sessionExpired:
            NoticeBanner(
                tone: .error,
                systemImage: "key.slash",
                message: Text(reason.message),
                action: onSignIn.map { .init(title: "Sign in", identifier: "sessionExpiredSignIn", perform: $0) }
            )
            .accessibilityIdentifier("sessionExpiredBanner")
        case .reconnecting:
            Label(reason.message, systemImage: "arrow.triangle.2.circlepath")
                .font(Font.aven.caption)
                .foregroundStyle(Color.aven.foregroundSoft)
                .multilineTextAlignment(.center)
                .padding(AvenSpacing.sm)
                .background(Color.aven.raised, in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("reconnecting")
        }
    }

    private func offlineMessage(now: Date) -> Text {
        guard let updatedAt else { return Text("Offline\n\(reason.message)") }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        let age = formatter.localizedString(for: min(updatedAt, now), relativeTo: now)
        return Text("Offline · updated \(age)\n\(reason.message)")
    }
}

#if DEBUG
#Preview("Read-only thread notices") {
    VStack(spacing: AvenSpacing.sm) {
        ThreadReadOnlyBanner(reason: .offline, updatedAt: .now.addingTimeInterval(-300))
        ThreadReadOnlyBanner(reason: .offline, updatedAt: .now.addingTimeInterval(-5400), onRetry: {})
        ThreadReadOnlyBanner(reason: .sessionExpired, onSignIn: {})
        ThreadReadOnlyBanner(reason: .reconnecting)
    }
    .previewCard()
}
#endif
