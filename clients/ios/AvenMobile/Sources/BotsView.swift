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
            ZStack {
                Theme.background.ignoresSafeArea()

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
                } else if model.bots.isEmpty {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Loading bot…")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        HStack {
                            Button(action: onOpenSidebar) {
                                Image("myna-panel-left")
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 18, height: 18)
                                    .foregroundStyle(Theme.foreground)
                                    .frame(width: 36, height: 36)
                                    .background(Color.white.opacity(0.06), in: Circle())
                                    .overlay(Circle().stroke(Theme.border, lineWidth: 1))
                            }
                            .accessibilityLabel("Open sidebar")
                            .accessibilityIdentifier("sidebarToggle")
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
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
                            Text("Say hello to \(bot.name).")
                                .font(.subheadline)
                                .foregroundStyle(Theme.mutedForeground)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 64)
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
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(Theme.destructive)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    Theme.destructive.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(Theme.destructive.opacity(0.3), lineWidth: 1)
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
        .safeAreaInset(edge: .top, spacing: 0) {
            frostedHeaderBar
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            composerBar
        }
        .task(id: bot.id) {
            await chatModel.observe()
        }
    }

    private var frostedHeaderBar: some View {
        HStack(alignment: .center, spacing: 12) {
            Button(action: onOpenSidebar) {
                Image("myna-panel-left")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(Theme.foreground)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.06), in: Circle())
                    .overlay(Circle().stroke(Theme.border, lineWidth: 1))
            }
            .accessibilityLabel("Open sidebar")
            .accessibilityIdentifier("sidebarToggle")

            Spacer(minLength: 0)

            if bots.count > 1 {
                Menu {
                    ForEach(bots) { item in
                        Button {
                            onSelectBot(item.id)
                        } label: {
                            HStack {
                                Text(item.name)
                                if item.id == bot.id {
                                    Image("myna-check")
                                }
                            }
                        }
                    }
                    Divider()
                    Button(action: onOpenSettings) {
                        Label("Bot settings", image: "myna-cog")
                    }
                } label: {
                    glassBotPill(showChevron: true)
                }
                .accessibilityLabel("Switch bot or open settings")
            } else {
                Button(action: onOpenSettings) {
                    glassBotPill(showChevron: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(bot.name) settings")
            }

            Spacer(minLength: 0)

            Button(action: onOpenSettings) {
                Image("myna-cog")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(Theme.foreground)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.06), in: Circle())
                    .overlay(Circle().stroke(Theme.border, lineWidth: 1))
            }
            .accessibilityLabel("Bot settings")
        }
        .padding(.horizontal, 14)
        .padding(.top, 2)
        .padding(.bottom, 10)
        .background {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(
                    LinearGradient(
                        colors: [Theme.background, Theme.background.opacity(0.88)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
    }

    private func glassBotPill(showChevron: Bool) -> some View {
        HStack(spacing: 8) {
            BotAvatarView(
                botId: bot.id,
                avatar: bot.avatar,
                mood: (working || chatModel.typing) ? .working : .idle,
                size: 26
            )
            Text(bot.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
            if showChevron {
                ChevronDownShape()
                    .stroke(
                        Theme.mutedForeground,
                        style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 9, height: 5)
            }
        }
        .padding(.leading, 5)
        .padding(.trailing, showChevron ? 12 : 14)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.08), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
    }

    private var composerBar: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                if let quoting {
                    quotePreview(quoting)
                }

                HStack(alignment: .bottom, spacing: 10) {
                    TextField(
                        "Message \(bot.name)…",
                        text: $draft,
                        axis: .vertical
                    )
                    .lineLimit(1...5)
                    .font(.subheadline)
                    .foregroundStyle(Theme.foreground)
                    .focused($composerFocused)
                    .padding(.leading, 14)
                    .padding(.vertical, 10)

                    let canSend = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !sending
                    Button {
                        Task { await sendDraft() }
                    } label: {
                        Image("myna-arrow-up")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 16, height: 16)
                            .foregroundStyle(canSend ? Theme.background : Theme.mutedForeground)
                            .frame(width: 32, height: 32)
                            .background(
                                canSend ? Theme.foreground : Theme.secondary,
                                in: Circle()
                            )
                    }
                    .disabled(!canSend)
                    .padding(.trailing, 6)
                    .padding(.bottom, 5)
                    .accessibilityLabel("Send message")
                }
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Theme.input, lineWidth: 1)
            )
        }
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .padding(.bottom, 10)
        .background(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: Theme.background.opacity(0.45), location: 0.28),
                    .init(color: Theme.background.opacity(0.88), location: 0.62),
                    .init(color: Theme.background, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    private func quotePreview(_ quote: BotChatQuote) -> some View {
        let author = quoteAuthorName(quote, bot: bot, bots: bots)
        let isMine = quote.role == "user"

        return HStack(spacing: 10) {
            if isMine {
                Text(String(author.prefix(1)).uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.foreground)
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.10), in: Circle())
            } else {
                BotAvatarView(botId: bot.id, avatar: bot.avatar, size: 26)
            }

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(author)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                    Text("· Replying")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.mutedForeground)
                }
                Text(quote.text.isEmpty ? "A file" : quote.text)
                    .font(.caption)
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Button {
                quoting = nil
            } label: {
                Image("myna-x")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 12, height: 12)
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.06), in: Circle())
            }
            .accessibilityLabel("Stop quoting")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .padding([.top, .horizontal], 6)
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

    private var userInk: Color {
        BotAvatarStyle.isLightTint(hex: hex) ? Color(red: 0.08, green: 0.08, blue: 0.10) : .white
    }

    var body: some View {
        VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
            if let quote = message.quote {
                HStack(spacing: 5) {
                    Image("myna-undo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 11, height: 11)
                        .opacity(0.6)
                    Text(quoteAuthorName(quote, bot: bot, bots: bots))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.mutedForeground)
                    Text("·")
                        .opacity(0.4)
                    Text(quote.text.isEmpty ? "A file" : quote.text)
                        .lineLimit(1)
                        .foregroundStyle(Theme.mutedForeground.opacity(0.8))
                }
                .font(.caption)
                .padding(.horizontal, 10)
            }

            if !message.text.isEmpty {
                bubbleContent
                    .opacity(isPending ? 0.72 : 1.0)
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
                            Image("myna-file-text")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 15, height: 15)
                                .foregroundStyle(Theme.mutedForeground)
                            Text(artifact.title ?? artifact.name)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Theme.foreground)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(Theme.border, lineWidth: 1)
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
                            .background(Theme.muted, in: Capsule())
                            .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: isMine ? .trailing : .leading)
    }

    @ViewBuilder
    private var bubbleContent: some View {
        if isMine {
            Text(message.text)
                .font(.body.weight(.medium))
                .foregroundStyle(userInk)
                .textSelection(.enabled)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    tint,
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
                .frame(maxWidth: UIScreen.main.bounds.width * 0.78, alignment: .trailing)
        } else {
            let shape = UnevenRoundedRectangle(
                topLeadingRadius: joinedAbove ? 8 : 22,
                bottomLeadingRadius: joinedBelow ? 8 : 22,
                bottomTrailingRadius: 22,
                topTrailingRadius: 22,
                style: .continuous
            )

            markdownText(message.text)
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.foreground)
                .textSelection(.enabled)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Theme.card, in: shape)
                .overlay(shape.stroke(Theme.border, lineWidth: 1))
                .frame(maxWidth: UIScreen.main.bounds.width * 0.80, alignment: .leading)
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
                Image("myna-sparkles")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 12, height: 12)
                    .foregroundStyle(Theme.mutedForeground)
                Text(peer.direction == "to" ? "Messaged @\(peer.handle)" : "From @\(peer.handle)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.mutedForeground)
                if !message.text.isEmpty {
                    Text("· \(message.text)")
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground.opacity(0.75))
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
                        .fill(Theme.mutedForeground)
                        .frame(width: 5, height: 5)
                        .opacity(phase == dot ? 1.0 : 0.35)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Theme.card, in: Capsule())
            .overlay(Capsule().stroke(Theme.border, lineWidth: 1))

            if let activity, !activity.isEmpty {
                Text(activity)
                    .font(.caption)
                    .foregroundStyle(Theme.mutedForeground)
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

private struct ChevronDownShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
