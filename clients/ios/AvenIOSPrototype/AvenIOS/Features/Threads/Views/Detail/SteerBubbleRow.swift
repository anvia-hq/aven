import SwiftUI

/// A message sent while the agent works, under the transcript until the agent takes it (web
/// `queued-message`): dimmed, with "Queued: the agent reads it at its next step". One that was not
/// delivered says why and offers Send again or Discard.
struct SteerBubbleRow: View {
    let bubble: SteerBubble
    var readOnlyReason: ThreadReadOnlyReason? = nil
    let onResend: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            VStack(alignment: .trailing, spacing: 6) {
                if !bubble.text.isEmpty { Text(bubble.text).font(Font.aven.message) }
                ForEach(bubble.photos) { photo in
                    Label(photo.name, systemImage: "photo").font(Font.aven.caption)
                }
            }
            .foregroundStyle(Color.aven.foreground)
            .padding(.horizontal, AvenSpacing.sm)
            .padding(.vertical, 10)
            .background(Color.aven.raised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.aven.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            .opacity(isFailed ? 1 : 0.7)
            .fixedSize(horizontal: false, vertical: true)
            status
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 48)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("steer.\(bubble.id)")
    }

    private var isFailed: Bool {
        if case .failed = bubble.state { true } else { false }
    }

    @ViewBuilder
    private var status: some View {
        switch bubble.state {
        case .sending:
            Label("Sending…", systemImage: "arrow.up.circle")
                .labelStyle(CompactLabelStyle())
                .font(Font.aven.caption)
                .foregroundStyle(Color.aven.mutedForeground)
                .accessibilityIdentifier("steerSending")
        case .queued:
            Label("Queued: the agent reads it at its next step", systemImage: "clock")
                .labelStyle(CompactLabelStyle())
                .font(Font.aven.caption)
                .foregroundStyle(Color.aven.mutedForeground)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("steerQueued")
        case .failed(let reason):
            VStack(alignment: .trailing, spacing: 2) {
                Label(reason, systemImage: "exclamationmark.triangle")
                    .labelStyle(CompactLabelStyle())
                    .font(Font.aven.caption)
                    .foregroundStyle(Color.aven.failed)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("steerFailed")
                HStack(spacing: AvenSpacing.sm) {
                    Button("Discard", action: onDiscard)
                        .buttonStyle(TapTargetStyle())
                        .foregroundStyle(Color.aven.mutedForeground)
                        .accessibilityIdentifier("steerDiscard")
                    Button("Send again", action: onResend)
                        .buttonStyle(TapTargetStyle())
                        .foregroundStyle(Color.aven.foreground)
                        .disabled(readOnlyReason != nil)
                        .accessibilityHint(readOnlyReason?.message ?? "")
                        .accessibilityIdentifier("steerResend")
                }
                .font(Font.aven.chip)
            }
        }
    }
}

#if DEBUG
#Preview("Sending, queued, not delivered") {
    VStack(spacing: 16) {
        SteerBubbleRow(bubble: SteerBubble(id: "1", text: "Use the existing token bucket.", state: .sending), onResend: {}, onDiscard: {})
        SteerBubbleRow(
            bubble: SteerBubble(id: "2", text: "Also add a test for the 429 path.", state: .queued), onResend: {}, onDiscard: {})
        SteerBubbleRow(
            bubble: SteerBubble(
                id: "3", text: "Skip the e2e suite.", state: .failed("The agent is finishing this step and can't take a message now.")),
            onResend: {}, onDiscard: {})
    }
    .padding()
    .previewChrome()
}

#Preview("AX3") {
    SteerBubbleRow(
        bubble: SteerBubble(id: "2", text: "Also add a test for the 429 path.", state: .queued), onResend: {}, onDiscard: {}
    )
    .padding()
    .previewChrome()
    .dynamicTypeSize(.accessibility3)
}
#endif
