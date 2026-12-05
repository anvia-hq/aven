import SwiftUI

/// The main Bot entry shows attention metadata without putting the conversation in Activity.
struct BotAttentionRow: View {
    let reason: BotAttentionReason?

    var body: some View {
        VStack(alignment: .leading, spacing: AvenSpacing.xxs) {
            Label("Bot chat", systemImage: "bubble.left.and.bubble.right")
                .foregroundStyle(Color.aven.foreground)
            if let reason {
                Label(reason.label, systemImage: reason.symbolName)
                    .font(Font.aven.caption)
                    .foregroundStyle(reason == .message ? Color.aven.info : Color.aven.needsYou)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(minHeight: AvenSpacing.minTapTarget, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reason.map { "Bot chat, \($0.label)" } ?? "Bot chat")
    }
}

#if DEBUG
#Preview("Bot attention reasons") {
    VStack(alignment: .leading, spacing: AvenSpacing.md) {
        ForEach(BotAttentionReason.allCases, id: \.self) { reason in
            BotAttentionRow(reason: reason)
        }
    }
    .previewCard()
}

#Preview("Blocked goal at AX3") {
    BotAttentionRow(reason: .goal)
        .previewCard()
        .dynamicTypeSize(.accessibility3)
}
#endif
