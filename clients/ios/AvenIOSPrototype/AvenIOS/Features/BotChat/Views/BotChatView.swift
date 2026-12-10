import SwiftUI

struct BotChatView: View {
    @State private var model: BotChatViewModel
    @State private var focusRequest = 0
    @Environment(\.scenePhase) private var scenePhase

    init(model: BotChatViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let bot = model.bot { header(bot) }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let bot = model.bot, !model.isLoading, model.error == nil {
                BotComposer(model: model, botName: bot.name, focusRequest: focusRequest)
            }
        }
        .background(Color.aven.background)
        .navigationTitle("Bot chat")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: scenePhase == .active ? model.attempt : nil) {
            guard scenePhase == .active else { return }
            await model.observe()
        }
    }

    private func header(_ bot: ChatBot) -> some View {
        HStack(spacing: AvenSpacing.sm) {
            avatar(bot, size: 44)
            Text(bot.name)
                .font(Font.aven.panelTitle)
                .foregroundStyle(Color.aven.foreground)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AvenSpacing.screenInset)
        .padding(.vertical, AvenSpacing.sm)
        .background(Color.aven.card)
        .overlay(alignment: .bottom) { Divider().overlay(Color.aven.border) }
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("botChat.identity")
    }

    @ViewBuilder private var content: some View {
        if model.isLoading {
            VStack(spacing: AvenSpacing.sm) {
                ProgressView().accessibilityHidden(true)
                Text("Loading conversation…")
                    .foregroundStyle(Color.aven.foregroundSoft)
            }
        } else if let error = model.error, model.messages.isEmpty {
            StateView(
                title: "Couldn’t load the conversation",
                systemImage: "exclamationmark.triangle",
                message: Text(error),
                action: .init(title: "Retry", identifier: "botChat.retry", perform: model.retry)
            )
        } else if let bot = model.bot, model.messages.isEmpty, !model.isTyping, !model.isReconnecting {
            StateView(
                title: "No messages yet",
                systemImage: "bubble.left.and.bubble.right",
                message: Text("Messages from \(bot.name) will appear here.")
            )
        } else if let bot = model.bot {
            transcript(bot)
        }
    }

    private func transcript(_ bot: ChatBot) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: AvenSpacing.md) {
                    if model.isReconnecting {
                        NoticeBanner(tone: .info, systemImage: "arrow.clockwise", message: Text("Reconnecting…"))
                            .accessibilityIdentifier("botChat.reconnecting")
                    }
                    if let error = model.error {
                        NoticeBanner(
                            tone: .error, systemImage: "exclamationmark.triangle",
                            message: Text(error),
                            action: .init(title: "Retry", identifier: "botChat.retry", perform: model.retry)
                        )
                    }
                    ForEach(model.messages) { message in
                        messageRow(message, bot: bot)
                        if message.id == model.messages.last?.id, !message.questions.isEmpty {
                            replyChoices(message.questions)
                        }
                    }
                    if model.isTyping {
                        HStack(spacing: AvenSpacing.xs) {
                            Image(systemName: "ellipsis.bubble")
                                .foregroundStyle(Color.aven.mutedForeground)
                                .accessibilityHidden(true)
                            Text("\(bot.name) is typing…")
                                .font(Font.aven.caption)
                                .foregroundStyle(Color.aven.mutedForeground)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityIdentifier("botChat.typing")
                    }
                    Color.clear.frame(height: 1).id("botChat.bottom")
                }
                .padding(AvenSpacing.screenInset)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: model.messages.last?.id, initial: true) { _, _ in
                proxy.scrollTo("botChat.bottom", anchor: .bottom)
            }
        }
    }

    private func replyChoices(_ questions: [BotReplyQuestion]) -> some View {
        VStack(alignment: .leading, spacing: AvenSpacing.sm) {
            ForEach(questions) { question in
                VStack(alignment: .leading, spacing: AvenSpacing.xs) {
                    Text(question.text)
                        .font(Font.aven.body)
                        .foregroundStyle(Color.aven.foreground)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(question.choices) { choice in
                        Button {
                            model.draft = choice.value
                            focusRequest += 1
                        } label: {
                            Text(choice.label)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(!model.canCompose || model.isSending)
                        .accessibilityHint("Fills the reply field")
                        .accessibilityIdentifier("botChat.choice.\(choice.label)")
                    }
                }
            }
        }
    }

    private func messageRow(_ message: BotChatMessage, bot: ChatBot) -> some View {
        let isBot = message.role == .bot
        return VStack(alignment: isBot ? .leading : .trailing, spacing: AvenSpacing.xs) {
            HStack(spacing: AvenSpacing.xs) {
                if isBot { avatar(bot, size: 26) }
                Text(isBot ? bot.name : "You")
                    .font(Font.aven.caption)
                    .foregroundStyle(Color.aven.mutedForeground)
            }
            Text(message.text)
                .font(Font.aven.body)
                .foregroundStyle(Color.aven.foreground)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .padding(AvenSpacing.sm)
                .background(isBot ? Color.aven.card : Color.aven.raised, in: RoundedRectangle(cornerRadius: AvenSpacing.bubbleRadius))
        }
        .frame(maxWidth: .infinity, alignment: isBot ? .leading : .trailing)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("botChat.message.\(message.id)")
    }

    private func avatar(_ bot: ChatBot, size: CGFloat) -> some View {
        ZStack {
            if let hex = bot.circleColor {
                Circle().fill(Color(hex: hex))
                HStack(spacing: size * 0.14) {
                    Circle()
                    Circle()
                }
                .frame(width: size * 0.32, height: size * 0.09)
                .foregroundStyle(
                    0.213 * Double((hex >> 16) & 255) + 0.715 * Double((hex >> 8) & 255)
                        + 0.072 * Double(hex & 255) > 145 ? Color.black : Color.white)
            } else {
                Circle().fill(Color.aven.raised)
                Text(bot.initials)
                    .font(.system(size: size * 0.33, weight: .semibold))
                    .foregroundStyle(Color.aven.foreground)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

#if DEBUG
@MainActor
private func botPreview(_ fixture: MockBotChat.Fixture = .greeting, profileName: String? = nil) -> some View {
    NavigationStack {
        BotChatView(model: BotChatViewModel(service: MockBotChat(fixture: fixture, profileName: profileName, latency: .zero)))
    }
    .previewChrome()
}

#Preview("Bot avatar and greeting") {
    botPreview()
}

#Preview("Initials fallback") {
    botPreview(profileName: "Aven Studio")
}

#Preview("Empty conversation") {
    botPreview(.empty)
}

#Preview("Reply choices, AX3") {
    botPreview(.question).dynamicTypeSize(.accessibility3)
}

#Preview("Typing without animation") {
    botPreview(.typing)
}
#endif
