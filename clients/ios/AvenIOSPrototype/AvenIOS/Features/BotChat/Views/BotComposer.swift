import SwiftUI

struct BotComposer: View {
    @Bindable var model: BotChatViewModel
    let botName: String
    let focusRequest: Int

    @FocusState private var isEditing: Bool
    @AccessibilityFocusState(for: .voiceOver) private var isReplyFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: AvenSpacing.xs) {
            if let error = model.sendError {
                NoticeBanner(
                    tone: .error, systemImage: "exclamationmark.triangle",
                    message: Text(error),
                    action: .init(title: "Retry", identifier: "botChat.sendRetry", perform: send),
                    messageIdentifier: "botChat.sendError"
                )
            }
            if model.isSending {
                Text("Sending reply…")
                    .font(Font.aven.caption)
                    .foregroundStyle(Color.aven.foregroundSoft)
                    .accessibilityIdentifier("botChat.sending")
            } else if model.exceedsMessageLimit {
                Text("Use 4,000 characters or fewer.")
                    .font(Font.aven.caption)
                    .foregroundStyle(Color.aven.destructive)
            }

            HStack(alignment: .bottom, spacing: AvenSpacing.xs) {
                TextField("Reply", text: $model.draft, axis: .vertical)
                    .font(Font.aven.body)
                    .foregroundStyle(Color.aven.foreground)
                    .lineLimit(1...3)
                    .padding(.horizontal, AvenSpacing.sm)
                    .padding(.vertical, AvenSpacing.xs)
                    .frame(minHeight: AvenSpacing.minTapTarget)
                    .background(Color.aven.raised, in: RoundedRectangle(cornerRadius: AvenSpacing.composerRadius))
                    .focused($isEditing)
                    .accessibilityLabel("Reply to \(botName)")
                    .accessibilityFocused($isReplyFocused)
                    .accessibilityIdentifier("botChat.replyField")

                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.body.bold())
                        .foregroundStyle(model.canSend ? Color.aven.onPrimary : Color.aven.mutedForeground)
                        .frame(width: AvenSpacing.minTapTarget, height: AvenSpacing.minTapTarget)
                        .background(model.canSend ? Color.aven.primary : Color.aven.control, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!model.canSend)
                .accessibilityLabel("Send reply")
                .accessibilityIdentifier("botChat.send")
            }
        }
        .padding(.horizontal, AvenSpacing.screenInset)
        .padding(.vertical, AvenSpacing.xs)
        .background(Color.aven.card)
        .overlay(alignment: .top) { Divider().overlay(Color.aven.border) }
        .onChange(of: focusRequest) { _, _ in
            isEditing = true
            isReplyFocused = true
        }
    }

    private func send() {
        Task { await model.send() }
    }
}

#if DEBUG
#Preview("Bot reply composer") {
    BotComposer(model: BotChatViewModel(service: MockBotChat()), botName: "Aven Guide", focusRequest: 0)
        .previewCard()
}
#endif
