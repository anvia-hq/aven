import AvenKit
import SwiftUI

struct BotsView: View {
    @Environment(AppModel.self) private var model
    @Binding var selectedBotId: String?
    var onOpenSidebar: () -> Void

    @State private var showSettings = false

    private var activeBot: Bot? {
        model.bot(for: selectedBotId)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let bot = activeBot, let client = model.client {
                    BotWorkspaceView(
                        bot: bot,
                        bots: model.bots,
                        working: model.workingBotIds.contains(bot.id),
                        client: client,
                        appModel: model,
                        onOpenSidebar: onOpenSidebar,
                        onSelectBot: { selectedBotId = $0 },
                        onOpenSettings: { showSettings = true }
                    )
                    .id(bot.id)
                } else {
                    ProgressView("Loading bot…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.systemGroupedBackground).ignoresSafeArea())
                        .navigationTitle("Bots")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button(action: onOpenSidebar) {
                                    Image(systemName: "sidebar.left")
                                }
                                .accessibilityLabel("Open sidebar")
                                .accessibilityIdentifier("sidebarToggle")
                            }
                        }
                }
            }
            .sheet(isPresented: $showSettings) {
                if let bot = activeBot {
                    BotSettingsSheet(bot: bot) {
                        selectedBotId = model.mainBot?.id
                    }
                }
            }
        }
        .task {
            await model.observeWorkingBots()
        }
    }
}

private struct BotWorkspaceView: View {
    let bot: Bot
    let bots: [Bot]
    let working: Bool
    let client: APIClient
    let appModel: AppModel
    var onOpenSidebar: () -> Void
    var onSelectBot: (String) -> Void
    var onOpenSettings: () -> Void

    @State private var chatModel: BotModel
    @State private var draft = ""
    @State private var quoting: BotChatQuote?
    @State private var sending = false
    @FocusState private var composerFocused: Bool

    init(
        bot: Bot,
        bots: [Bot],
        working: Bool,
        client: APIClient,
        appModel: AppModel,
        onOpenSidebar: @escaping () -> Void,
        onSelectBot: @escaping (String) -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.bot = bot
        self.bots = bots
        self.working = working
        self.client = client
        self.appModel = appModel
        self.onOpenSidebar = onOpenSidebar
        self.onSelectBot = onSelectBot
        self.onOpenSettings = onOpenSettings
        _chatModel = State(initialValue: BotModel(botId: bot.id, client: client, appModel: appModel))
    }

    private var messages: [BotChatMessage] {
        chatModel.allMessages
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 12)

                        if messages.isEmpty && !chatModel.typing {
                            ContentUnavailableView(
                                "Say hello to \(bot.name)",
                                systemImage: "bubble.left.and.text.bubble.right",
                                description: Text("Send a message to start chatting.")
                            )
                            .padding(.top, 36)
                        }

                        ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                            let before = index > 0 ? messages[index - 1] : nil
                            let after = index + 1 < messages.count ? messages[index + 1] : nil
                            let together = before != nil && before?.role == message.role && before?.peer == nil && message.peer == nil
                            let joinedAbove = together
                            let joinedBelow = after != nil && after?.role == message.role && after?.peer == nil && message.peer == nil

                            Group {
                                if message.peer != nil {
                                    BotPeerActivityRow(message: message)
                                        .padding(.top, index > 0 ? 12 : 0)
                                } else {
                                    BotBubbleRow(
                                        bot: bot,
                                        bots: bots,
                                        message: message,
                                        isPending: message.id.hasPrefix("pending-"),
                                        joinedAbove: joinedAbove,
                                        joinedBelow: joinedBelow,
                                        onQuote: {
                                            quoting = BotChatQuote(
                                                id: message.id,
                                                role: message.role,
                                                text: message.text,
                                                peer: message.peer)
                                            composerFocused = true
                                        }
                                    )
                                    .padding(.top, index == 0 ? 0 : (together ? 6 : 20))
                                }
                            }
                            .id(message.id)
                        }

                        if chatModel.typing {
                            BotTypingRow(bot: bot, activity: chatModel.activity)
                                .padding(.top, 14)
                                .id("typing-indicator")
                        }

                        if let error = chatModel.error {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.red)
                                Text(error)
                                    .font(.footnote)
                                    .foregroundStyle(.red)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                Color(.secondarySystemGroupedBackground),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .padding(.top, 16)
                        }

                        Color.clear
                            .frame(height: 16)
                            .id("bottom-anchor")
                    }
                    .padding(.horizontal, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo("bottom-anchor", anchor: .bottom)
                    }
                }
                .onChange(of: chatModel.typing) { _, isTyping in
                    if isTyping {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("bottom-anchor", anchor: .bottom)
                        }
                    }
                }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            composerBar
        }
        .navigationTitle(bot.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: onOpenSidebar) {
                    Image(systemName: "sidebar.left")
                }
                .accessibilityLabel("Open sidebar")
                .accessibilityIdentifier("sidebarToggle")
            }

            ToolbarItem(placement: .principal) {
                if bots.count > 1 {
                    Menu {
                        ForEach(bots) { item in
                            Button {
                                onSelectBot(item.id)
                            } label: {
                                if item.id == bot.id {
                                    Label(item.name, systemImage: "checkmark")
                                } else {
                                    Text(item.name)
                                }
                            }
                        }
                        Divider()
                        Button(action: onOpenSettings) {
                            Label("Bot settings", systemImage: "gearshape")
                        }
                    } label: {
                        botTitleLabel(showChevron: true)
                    }
                    .accessibilityLabel("Switch bot or open settings")
                } else {
                    Button(action: onOpenSettings) {
                        botTitleLabel(showChevron: false)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(bot.name) settings")
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Bot settings")
            }
        }
        .task(id: bot.id) {
            await chatModel.observe()
        }
    }

    private func botTitleLabel(showChevron: Bool) -> some View {
        HStack(spacing: 6) {
            BotAvatarView(
                botId: bot.id,
                avatar: bot.avatar,
                mood: (working || chatModel.typing) ? .working : .idle,
                size: 24
            )
            Text(bot.name)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(1)
            if showChevron {
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var composerBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                if let quoting {
                    quotePreview(quoting)
                }

                HStack(alignment: .bottom, spacing: 8) {
                    TextField(
                        "Message \(bot.name)…",
                        text: $draft,
                        axis: .vertical
                    )
                    .font(.body)
                    .lineLimit(1...6)
                    .focused($composerFocused)
                    .frame(minHeight: 34, alignment: .center)
                    .padding(.leading, 6)

                    let canSend = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending
                    Button {
                        Task { await sendDraft() }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(canSend ? Color.primary : Color(.tertiaryLabel))
                            .frame(width: 36, height: 36)
                    }
                    .disabled(!canSend)
                    .accessibilityLabel("Send message")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private func quotePreview(_ quote: BotChatQuote) -> some View {
        let author = quoteAuthorName(quote, bot: bot, bots: bots)
        let isMine = quote.role == "user"

        return HStack(spacing: 10) {
            if isMine {
                Text(String(author.prefix(1)).uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 26, height: 26)
                    .background(Color.primary.opacity(0.10), in: Circle())
            } else {
                BotAvatarView(botId: bot.id, avatar: bot.avatar, size: 26)
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(author)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("· Replying")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Text(quote.text.isEmpty ? "A file" : quote.text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button {
                quoting = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop quoting")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func sendDraft() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let currentQuote = quoting
        draft = ""
        quoting = nil
        sending = true
        defer { sending = false }

        let ok = await chatModel.send(text, quote: currentQuote)
        if !ok && draft.isEmpty {
            draft = text
            quoting = currentQuote
        }
    }
}

private struct BotBubbleRow: View {
    let bot: Bot
    let bots: [Bot]
    let message: BotChatMessage
    let isPending: Bool
    let joinedAbove: Bool
    let joinedBelow: Bool
    var onQuote: () -> Void

    private var isMine: Bool {
        message.role == "user"
    }

    private var hex: String {
        BotAvatarStyle.hexColor(for: bot.id, avatar: bot.avatar)
    }

    private var tint: Color {
        BotAvatarStyle.color(hex: hex)
    }

    @State private var swipeOffset: CGFloat = 0
    @State private var didTriggerHaptic = false

    private let replyThreshold: CGFloat = 54

    private var userInk: Color {
        BotAvatarStyle.isLightTint(hex: hex) ? Color(red: 0.08, green: 0.08, blue: 0.10) : .white
    }

    var body: some View {
        ZStack(alignment: .leading) {
            if swipeOffset > 2 {
                let progress = min(1, swipeOffset / replyThreshold)
                let ready = swipeOffset >= replyThreshold
                Image(systemName: "arrowshape.turn.up.left.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ready ? Color.primary : Color.secondary)
                    .frame(width: 30, height: 30)
                    .background(
                        Color(.secondarySystemGroupedBackground),
                        in: Circle()
                    )
                    .scaleEffect(0.65 + 0.35 * progress)
                    .opacity(Double(progress))
                    .padding(.leading, 4)
            }

            VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
            if let quote = message.quote {
                HStack(spacing: 5) {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(quoteAuthorName(quote, bot: bot, bots: bots))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(quote.text.isEmpty ? "A file" : quote.text)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .padding(.horizontal, 10)
            }

            if !message.text.isEmpty {
                bubbleContent
                    .opacity(isPending ? 0.72 : 1.0)
                    .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .contextMenu {
                        Button {
                            onQuote()
                        } label: {
                            Label("Reply", systemImage: "arrowshape.turn.up.left")
                        }
                        Button {
                            UIPasteboard.general.string = message.text
                        } label: {
                            Label("Copy", systemImage: "doc.on.doc")
                        }
                    }
            }

            if let artifacts = message.artifacts, !artifacts.isEmpty {
                VStack(alignment: isMine ? .trailing : .leading, spacing: 6) {
                    ForEach(artifacts, id: \.name) { artifact in
                        HStack(spacing: 8) {
                            Image(systemName: "doc.text")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(artifact.title ?? artifact.name)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Color(.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                }
            }

            if let reactions = message.reactions, !reactions.isEmpty {
                HStack(spacing: 4) {
                    ForEach(reactions, id: \.self) { emoji in
                        Text(emoji)
                            .font(.caption)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                    }
                }
            }
        }
                .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
                .offset(x: swipeOffset)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 16, coordinateSpace: .local)
                .onChanged { value in
                    let dx = value.translation.width
                    let dy = value.translation.height
                    guard dx > 0, abs(dx) > abs(dy) * 1.35 else { return }
                    let clamped = dx <= 68 ? dx : 68 + (dx - 68) * 0.25
                    swipeOffset = clamped
                    if clamped >= replyThreshold && !didTriggerHaptic {
                        didTriggerHaptic = true
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    } else if clamped < replyThreshold - 6 {
                        didTriggerHaptic = false
                    }
                }
                .onEnded { _ in
                    let shouldReply = swipeOffset >= replyThreshold
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        swipeOffset = 0
                    }
                    didTriggerHaptic = false
                    if shouldReply {
                        onQuote()
                    }
                }
        )
    }

    @ViewBuilder
    private var bubbleContent: some View {
        if isMine {
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .font(.body)
                    .foregroundStyle(userInk)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        tint,
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                    )
            }
        } else {
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: joinedAbove ? 6 : 20,
                bottomLeadingRadius: joinedBelow ? 6 : 20,
                bottomTrailingRadius: 20,
                topTrailingRadius: 20,
                style: .continuous
            )

            HStack {
                markdownText(message.text)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemGroupedBackground), in: shape)
                Spacer(minLength: 48)
            }
        }
    }

    private func markdownText(_ source: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: source,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attributed)
        }
        return Text(source)
    }
}

private struct BotPeerActivityRow: View {
    let message: BotChatMessage

    var body: some View {
        if let peer = message.peer {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(peer.direction == "to" ? "Messaged @\(peer.handle)" : "From @\(peer.handle)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                if !message.text.isEmpty {
                    Text("· \(message.text)")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }
}

private struct BotTypingRow: View {
    let bot: Bot
    let activity: String?

    @State private var phase = 0

    var body: some View {
        HStack(spacing: 10) {
            BotAvatarView(botId: bot.id, avatar: bot.avatar, mood: .working, size: 24)

            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { dot in
                    Circle()
                        .fill(Color.secondary)
                        .frame(width: 5, height: 5)
                        .opacity(phase == dot ? 1.0 : 0.35)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground), in: Capsule())

            if let activity, !activity.isEmpty {
                Text(activity)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(320))
                phase = (phase + 1) % 3
            }
        }
    }
}

private func quoteAuthorName(_ quote: BotChatQuote, bot: Bot, bots: [Bot]) -> String {
    if let peer = quote.peer {
        if let matched = bots.first(where: { $0.id == peer.id || $0.handle == peer.handle }) {
            return matched.name
        }
        return peer.name
    }
    return quote.role == "user" ? "You" : bot.name
}
