import SwiftUI

/// The Activity tab (PRD v0.2 F-50): waiting threads, failed runs and mentions.
struct ActivityView: View {
    let model: ActivityViewModel

    @Environment(AppRouter.self) private var router
    @State private var presentedAnnouncement: ActivityAnnouncement?
    @AccessibilityFocusState(for: .voiceOver) private var isAnnouncementFocused: Bool

    private enum ActivityRoute: Hashable { case botChat }

    var body: some View {
        List {
            if let reason = model.readOnlyReason {
                ThreadReadOnlyBanner(reason: reason, onSignIn: { router.present(.signIn) })
                    .listRowBackground(Color.clear)
            }
            if let announcement = model.announcement {
                AnnouncementBanner(announcement: announcement, openFocus: $isAnnouncementFocused) {
                    presentedAnnouncement = announcement
                } onDismiss: {
                    model.dismissAnnouncement(announcement.id)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if model.canOpenBot {
                Section {
                    NavigationLink(value: ActivityRoute.botChat) {
                        BotAttentionRow(reason: model.botAttention)
                    }
                    .listRowBackground(Color.aven.card)
                    .accessibilityIdentifier("activity.botChat")
                    if let url = model.botWebURL {
                        Link(destination: url) {
                            VStack(alignment: .leading, spacing: AvenSpacing.xxs) {
                                Label("Open Bot on the web", systemImage: "safari")
                                Text(url.absoluteString)
                                    .font(Font.aven.caption)
                                    .foregroundStyle(Color.aven.mutedForeground)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(minHeight: AvenSpacing.minTapTarget, alignment: .leading)
                        }
                        .accessibilityIdentifier("activity.botWeb")
                        .listRowBackground(Color.aven.card)
                    }
                }
            }
            if model.waiting.isEmpty && model.failed.isEmpty && model.mentions.isEmpty
                && !model.isLoading && model.loadError == nil && !model.hasUnreadMentions && model.botAttention == nil
            {
                StateView(
                    title: "Nothing needs you",
                    systemImage: "checkmark.circle",
                    message: Text("Questions, secret requests, failed runs and mentions show up here.")
                )
                .listRowBackground(Color.clear)
                .accessibilityIdentifier("activityEmpty")
            }
            if !model.waiting.isEmpty {
                Section("Waiting on you") {
                    ForEach(model.waiting) { session in
                        row(
                            session, symbol: session.pendingKind.symbolName, tint: Color.aven.needsYou,
                            detail: session.pendingQuestion ?? session.lastEventSummary)
                    }
                }
            }
            if !model.failed.isEmpty {
                Section("Failed") {
                    ForEach(model.failed) { session in
                        row(session, symbol: SessionStatus.failed.symbolName, tint: Color.aven.failed, detail: session.lastEventSummary)
                    }
                }
            }
            mentions
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.aven.background)
        .navigationTitle("Activity")
        .navigationDestination(for: ActivityRoute.self) { _ in
            if let chat = model.makeBotChat() { BotChatView(model: chat) }
        }
        .accessibilityIdentifier("activityList")
        .task(id: model.announcementContext) {
            async let announcement: Void = model.refreshAnnouncement()
            async let bot: Void = model.refreshBotAttention()
            _ = await (announcement, bot)
        }
        .refreshable {
            async let mentions: Void = model.refresh()
            async let announcement: Void = model.refreshAnnouncement()
            async let bot: Void = model.refreshBotAttention()
            _ = await (mentions, announcement, bot)
        }
        .sheet(item: $presentedAnnouncement, onDismiss: restoreAnnouncementFocus) { announcement in
            AnnouncementDetailSheet(announcement: announcement)
        }
        .onChange(of: model.announcementContext) { _, _ in presentedAnnouncement = nil }
        .alert(
            "Activity", isPresented: Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.actionError ?? "")
        }
    }

    private func restoreAnnouncementFocus() {
        if model.announcement != nil { isAnnouncementFocused = true }
    }

    @ViewBuilder
    private var mentions: some View {
        if !model.mentions.isEmpty || model.isLoading || model.loadError != nil || model.hasUnreadMentions {
            Section("Mentions") {
                if model.hasUnreadMentions {
                    Button {
                        Task { await model.markRead() }
                    } label: {
                        Label("Mark all read", systemImage: "checkmark.circle")
                    }
                    .disabled(!model.canMarkRead)
                    .listRowBackground(Color.aven.card)
                    .accessibilityIdentifier("activity.markAllRead")
                }
                if model.isLoading {
                    ProgressView("Loading mentions")
                        .listRowBackground(Color.aven.card)
                }
                if let error = model.loadError {
                    VStack(alignment: .leading, spacing: AvenSpacing.xs) {
                        Text(error).foregroundStyle(Color.aven.foregroundSoft)
                        Button("Retry") { Task { await model.refresh() } }
                            .disabled(!model.canMarkRead)
                    }
                    .listRowBackground(Color.aven.card)
                }
                ForEach(model.mentions) { mention in
                    mentionRow(mention)
                }
            }
        }
    }

    private func mentionRow(_ mention: ThreadMention) -> some View {
        Button {
            Task {
                if let session = await model.thread(for: mention) { router.openThread(session) }
            }
        } label: {
            HStack(alignment: .top, spacing: AvenSpacing.xs) {
                rowIcon("at", tint: mention.isRead ? Color.aven.mutedForeground : Color.aven.needsYou)
                VStack(alignment: .leading, spacing: 3) {
                    Text(mention.title).font(Font.aven.panelTitle).foregroundStyle(Color.aven.foreground)
                    Text(mention.excerpt).font(Font.aven.body).foregroundStyle(Color.aven.foregroundSoft)
                    mentionMetadata(mention)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.aven.card)
        .accessibilityElement(children: .combine)
        .accessibilityValue(mention.isRead ? "Read" : "Unread")
        .accessibilityHint("Opens the thread")
        .accessibilityIdentifier("activity.mention.\(mention.threadId)")
        .swipeActions(allowsFullSwipe: false) {
            markReadAction(mention)
                .tint(Color.aven.info)
                .accessibilityIdentifier("activity.markRead.\(mention.threadId)")
        }
        .accessibilityActions { markReadAction(mention) }
    }

    @ViewBuilder
    private func markReadAction(_ mention: ThreadMention) -> some View {
        if !mention.isRead && model.canMarkRead {
            Button {
                Task { await model.markRead(threadId: mention.threadId) }
            } label: {
                Label("Mark as read", systemImage: "envelope.open")
            }
        }
    }

    private func mentionMetadata(_ mention: ThreadMention) -> some View {
        let details = [mention.authorName, mention.createdAt?.formatted(.relative(presentation: .named))]
            .compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 3) {
            if !details.isEmpty { Text(details) }
            if !mention.isRead {
                Text("Unread")
                    .foregroundStyle(Color.aven.needsYou)
                    .accessibilityHidden(true)
            }
        }
        .font(Font.aven.meta)
        .foregroundStyle(Color.aven.mutedForeground)
    }

    private func row(_ session: SessionSummary, symbol: String, tint: Color, detail: String) -> some View {
        Button {
            router.openThread(session)
        } label: {
            HStack(alignment: .top, spacing: AvenSpacing.xs) {
                rowIcon(symbol, tint: tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.title)
                        .font(Font.aven.panelTitle)
                        .foregroundStyle(Color.aven.foreground)
                        .lineLimit(2)
                    Text(detail)
                        .font(Font.aven.body)
                        .foregroundStyle(Color.aven.foregroundSoft)
                        .lineLimit(3)
                    Text("\(session.projectName) · \(session.updatedAt.formatted(.relative(presentation: .named)))")
                        .font(Font.aven.meta)
                        .foregroundStyle(Color.aven.mutedForeground)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.aven.card)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the thread")
        .accessibilityIdentifier("activity.\(session.id)")
    }

    private func rowIcon(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(tint)
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Activity") {
    activityPreview(.happy)
}

#Preview("Activity, empty") {
    activityPreview(.empty)
}

#Preview("Activity, loading mentions") {
    PreviewHomeLoader(.happy) { home in
        NavigationStack {
            ActivityView(model: ActivityViewModel(home: home, service: PreviewData.service(.happy)))
        }
    }
}

#Preview("Activity, mentions unavailable") {
    activityPreview(.sessionExpired)
}

#Preview("Activity, AX3") {
    activityPreview(.happy).dynamicTypeSize(.accessibility3)
}

#Preview("Activity, announcement at AX3") {
    activityPreview(.happy, announcement: .long).dynamicTypeSize(.accessibility3)
}

@MainActor
private func activityPreview(_ scenario: MockScenario, announcement: MockAnnouncementScenario = .none) -> some View {
    let router = AppRouter()
    router.selectedTab = .activity
    let service = MockAvenService(scenario: scenario, latency: .zero, announcementScenario: announcement)
    return RootTabView(
        container: DependencyContainer(
            avenService: service, botChatService: scenario == .happy ? MockBotChat(latency: .zero) : nil)
    )
    .previewChrome(router: router)
}
#endif
