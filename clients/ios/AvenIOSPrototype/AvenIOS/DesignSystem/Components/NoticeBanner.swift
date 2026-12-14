import SwiftUI

/// A one-line-ish notice above content: offline, session expired, server unreachable.
/// The tone sets the icon colour and the word VoiceOver reads first, so the meaning never rests
/// on colour alone (PRD §12).
struct NoticeBanner: View {
    enum Tone {
        case info, warning, error

        var tint: Color {
            switch self {
            case .info: Color.aven.info
            case .warning: Color.aven.warning
            case .error: Color.aven.destructive
            }
        }

        var spokenName: String {
            switch self {
            case .info: "Note"
            case .warning: "Warning"
            case .error: "Error"
            }
        }
    }

    struct Action {
        let title: LocalizedStringKey
        var identifier: String?
        let perform: () -> Void
    }

    let tone: Tone
    let systemImage: String
    let message: Text
    var action: Action?
    var messageIdentifier: String? = nil

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout =
            dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AvenSpacing.xs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: AvenSpacing.xs))

        layout {
            HStack(alignment: .firstTextBaseline, spacing: AvenSpacing.xs) {
                Image(systemName: systemImage)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(tone.tint)
                    .accessibilityHidden(true)
                message
                    .font(Font.aven.caption)
                    .foregroundStyle(Color.aven.foregroundSoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(Text("\(tone.spokenName): \(message)"))
                    .accessibilityIdentifier(ifPresent: messageIdentifier)
            }
            if let action {
                Button(action.title, action: action.perform)
                    .font(Font.aven.button)
                    .buttonStyle(.bordered)
                    // Large: the button itself is at least 44 pt tall, not just its frame.
                    .controlSize(.large)
                    .accessibilityIdentifier(ifPresent: action.identifier)
            }
        }
        .padding(AvenSpacing.sm)
        .background(Color.aven.card, in: RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AvenSpacing.cardRadius, style: .continuous)
                .strokeBorder(Color.aven.border, lineWidth: 1)
        }
        // One element when it's only a message; keep the button reachable when there is one.
        .accessibilityElement(children: action == nil ? .combine : .contain)
    }
}

#if DEBUG
#Preview("Tones") {
    VStack(spacing: AvenSpacing.sm) {
        NoticeBanner(tone: .warning, systemImage: "wifi.slash", message: Text("Offline"))
        NoticeBanner(
            tone: .error,
            systemImage: "key.slash",
            message: Text("Your session ended. Sign in again to keep following your threads."),
            action: .init(title: "Sign in") {}
        )
        NoticeBanner(
            tone: .info,
            systemImage: "arrow.triangle.2.circlepath",
            message: Text("Reconnecting to the server…")
        )
    }
    .previewCard()
}

#Preview("With action, AX3") {
    NoticeBanner(
        tone: .error,
        systemImage: "key.slash",
        message: Text("Your session ended. Sign in again to keep following your threads."),
        action: .init(title: "Sign in") {}
    )
    .previewCard()
    .dynamicTypeSize(.accessibility3)
}
#endif
