import SwiftUI

/// Small dot in front of a thread, as in Aven's web list (`thread-status.ts`):
/// `attention` when the thread needs the person (question, secret, failed run, mention) and
/// `finished` when a run ended while the thread was not open. VoiceOver reads the label, so the
/// dot never carries meaning by colour alone.
struct StatusDot: View {
    enum Kind {
        case attention, finished

        var tint: Color {
            switch self {
            case .attention: Color.aven.needsYou
            case .finished: Color.aven.info
            }
        }

        var accessibilityLabel: String {
            switch self {
            case .attention: "Needs attention"
            case .finished: "New"
            }
        }
    }

    let kind: Kind

    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(kind.tint)
            .frame(width: size, height: size)
            .accessibilityElement()
            .accessibilityLabel(kind.accessibilityLabel)
    }
}

#if DEBUG
#Preview("Kinds") {
    VStack(alignment: .leading, spacing: AvenSpacing.sm) {
        HStack(spacing: AvenSpacing.xs) {
            StatusDot(kind: .attention)
            Text("Fix auth refresh").foregroundStyle(Color.aven.foreground)
        }
        HStack(spacing: AvenSpacing.xs) {
            StatusDot(kind: .finished)
            Text("Update landing copy").foregroundStyle(Color.aven.foreground)
        }
    }
    .font(Font.aven.body)
    .previewCard()
}

#Preview("Kinds, AX3") {
    HStack(spacing: AvenSpacing.xs) {
        StatusDot(kind: .attention)
        StatusDot(kind: .finished)
    }
    .previewCard()
    .dynamicTypeSize(.accessibility3)
}
#endif
