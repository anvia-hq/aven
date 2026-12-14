import SwiftUI

/// One thread: its live transcript, and answering, declining or skipping what the agent waits on.
struct ThreadDetailView: View {
    @State private var model: ThreadDetailViewModel
    @State private var showsInfo = false
    @State private var showsModelPicker = false
    @State private var restoresComposerFocus = false
    @State private var showsInputForm = false
    @State private var confirmsDecline = false
    @State private var confirmsStop = false
    @State private var showsChanges = false
    @State private var checksPullRequest: PullRequestRef?
    @State private var isAtBottom = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppRouter.self) private var router
    @FocusState private var composerFocused: Bool
    @State private var suggestionEditorFocused = false

    init(model: ThreadDetailViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .top, spacing: 0) {
                if let reason = model.readOnlyReason {
                    ThreadReadOnlyBanner(reason: reason, onSignIn: { router.present(.signIn) })
                        .padding(.horizontal, AvenSpacing.screenInset)
                        .padding(.vertical, AvenSpacing.xs)
                        .background(Color.aven.background)
                }
            }
            .background(Color.aven.background)
            .navigationTitle(model.session.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .toolbar(.hidden, for: .tabBar)
            .sheet(isPresented: $showsInfo) {
                if let thread = model.thread {
                    ThreadInfoSheet(
                        session: model.session,
                        thread: thread,
                        makeFilesModel: model.makeFilesModel,
                        makeFileViewerModel: model.makeFileViewerModel
                    )
                }
            }
            .sheet(isPresented: $showsModelPicker, onDismiss: restoreComposerFocus) {
                ModelPicker(catalog: model.followUpModelCatalog, selection: $model.followUpModel) {
                    await model.loadFollowUpModels()
                }
            }
            .sheet(isPresented: $showsInputForm) {
                if model.canAnswer, let pending = model.pendingInput, pending.kind == .question {
                    QuestionFormSheet(
                        pending: pending,
                        isSending: model.isSending,
                        error: model.sendError,
                        onSubmit: { answers in await model.submit(answers) },
                        onDecline: { await model.decline() }
                    )
                } else if model.canAnswer, let pending = model.pendingInput {
                    SecretFormSheet(
                        pending: pending,
                        isCreatedByViewer: model.session.isCreatedByViewer,
                        creatorName: model.session.creatorName,
                        isSending: model.isSending,
                        error: model.sendError,
                        onSave: { answers, scope in await model.submit(answers, secretScope: scope) },
                        onSkip: { await model.skipSecrets() }
                    )
                }
            }
            .confirmationDialog("Decline the question?", isPresented: $confirmsDecline, titleVisibility: .visible) {
                Button("Decline and stop the run", role: .destructive) {
                    Task { await model.decline() }
                }
                .disabled(!model.canMutate)
                .accessibilityIdentifier("confirmDecline")
            } message: {
                Text("The agent stops. You can continue the thread later.")
            }
            .sheet(item: $checksPullRequest) { pullRequest in
                PullRequestChecksView(model: model.makePullRequestChecksModel(for: pullRequest))
            }
            .sheet(isPresented: $showsChanges) {
                DiffSummaryView(model: model.makeDiffSummaryModel())
            }
            .confirmationDialog("Stop the run?", isPresented: $confirmsStop, titleVisibility: .visible) {
                Button("Stop the run", role: .destructive) {
                    Task { await model.stop() }
                }
                .disabled(!model.canMutate)
                .accessibilityIdentifier("confirmStop")
            } message: {
                Text("The agent stops and its background commands end. Messages it hasn't read yet are not delivered.")
            }
            .onChange(of: model.pendingInput == nil) { _, isGone in
                if isGone { showsInputForm = false }
            }
            .onChange(of: model.readOnlyReason) { _, reason in
                guard reason != nil else { return }
                showsInputForm = false
                confirmsDecline = false
                confirmsStop = false
                if reason == .sessionExpired {
                    showsInfo = false
                    model.discardPhotoDraft()
                }
            }
            .onChange(of: model.canChooseFollowUpModel) { _, available in
                if !available { showsModelPicker = false }
            }
            .onChange(of: model.workspaceScope) { _, _ in
                showsInfo = false
                restoresComposerFocus = false
                showsModelPicker = false
                model.resetComposerContext()
            }
            .onChange(of: model.homeReadOnlyReason) { before, now in
                if before != nil, now == nil { model.retry() }
            }
            .environment(\.artifactLoader, ArtifactLoader { [model] name in try await model.artifact(name) })
            .task(id: model.loadAttempt) {
                await model.load()
                await model.observeEvents()
            }
    }

    /// The thread's title, status and metadata, then its pull request when it has one.
    @ViewBuilder
    private var header: some View {
        ThreadHeader(session: model.session, isStale: model.readOnlyReason == .offline)
            .padding(.bottom, model.session.pullRequest == nil ? 4 : 0)
        if let pullRequest = model.session.pullRequest {
            PullRequestRow(pullRequest: pullRequest) { checksPullRequest = pullRequest }
                .padding(.bottom, 4)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if model.session.status == .running {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    confirmsStop = true
                } label: {
                    Label("Stop", systemImage: "stop.circle")
                }
                .disabled(model.isStopping || !model.canMutate)
                .accessibilityHint(model.readOnlyReason?.message ?? "Stops the agent")
                .accessibilityIdentifier("stopButton")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showsChanges = true
            } label: {
                Label("Changes", systemImage: "plus.forwardslash.minus")
            }
            .disabled(model.thread == nil)
            .accessibilityIdentifier("changesButton")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                showsInfo = true
            } label: {
                Label("Thread info", systemImage: "info.circle")
            }
            .disabled(model.thread == nil)
            .accessibilityIdentifier("threadInfoButton")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView()
                .tint(Color.aven.mutedForeground)
                .accessibilityLabel("Loading thread")
        case .error where model.readOnlyReason == .offline:
            StateView(
                title: "Thread unavailable offline",
                systemImage: "wifi.slash",
                message: Text("The thread details aren’t saved on this device. Return to Threads to retry the connection.")
            )
            .accessibilityIdentifier("offlineThreadUnavailable")
        case .error(let error):
            StateView(
                title: "Couldn't load this thread",
                systemImage: "exclamationmark.triangle",
                message: Text(model.readOnlyReason == nil ? error.message : "Open it again when the server is available."),
                action: error.recoverable && model.readOnlyReason != .sessionExpired
                    ? .init(title: "Retry", identifier: "threadRetryButton") { model.retry() } : nil
            )
        case .loaded:
            if let thread = model.thread {
                timeline(thread)
            }
        }
    }

    /// Earlier pages on request, the transcript, then messages waiting for the agent.
    @ViewBuilder
    private func transcript(answered: Set<String>, proxy: ScrollViewProxy) -> some View {
        if model.hiddenEarlier > 0 {
            EarlierMessagesRow(hidden: model.hiddenEarlier, isLoading: model.isLoadingEarlier, error: model.earlierError) {
                // Keep reading where you were: the first message shown now stays at the top.
                let anchor = model.allItems.first?.id
                Task {
                    await model.loadEarlier()
                    guard let anchor else { return }
                    // Once the new rows are laid out, bring the old first message back to the top;
                    // scrolling at once lands on estimated heights.
                    proxy.scrollTo(anchor, anchor: .top)
                    try? await Task.sleep(for: .milliseconds(60))
                    proxy.scrollTo(anchor, anchor: .top)
                }
            }
        }
        ForEach(model.allItems) { item in
            ThreadItemView(
                item: item, isAnswered: answered.contains(item.id),
                refreshShip: model.retry, openShipChecks: { checksPullRequest = $0 }
            )
            .id(item.id).transition(.opacity)
        }
        ForEach(model.steerBubbles) { bubble in
            SteerBubbleRow(
                bubble: bubble,
                readOnlyReason: model.readOnlyReason,
                onResend: { Task { await model.resendSteer(bubble.id) } },
                onDiscard: { model.discardSteer(bubble.id) }
            )
            .transition(.opacity)
        }
    }

    private func timeline(_ thread: SessionThread) -> some View {
        let answered = model.answeredQuestionIds

        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    header
                    transcript(answered: answered, proxy: proxy)
                    if let phase = thread.sandboxPhase, model.readOnlyReason == nil {
                        SandboxPreparationRow(phase: phase)
                    }
                    if model.session.status == .running, model.readOnlyReason == nil {
                        WorkingIndicator(startedAt: model.session.runStartedAt)
                    }
                    Color.clear.frame(height: 1).id(Self.bottomAnchor)
                        .onAppear { isAtBottom = true }
                        .onDisappear { isAtBottom = false }
                }
                .padding(.horizontal, AvenSpacing.screenInset)
                .padding(.vertical, AvenSpacing.sm)
                .animation(reduceMotion ? .easeOut(duration: 0.2) : .snappy(duration: 0.3), value: thread.items.map(\.id))
            }
            .scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier("sessionDetail")
            .startsAtBottom()
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: AvenSpacing.xs) {
                    if !isAtBottom {
                        JumpToLatestButton {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                                proxy.scrollTo(Self.bottomAnchor, anchor: .bottom)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, AvenSpacing.screenInset)
                        .transition(.opacity)
                    }
                    ThreadComposer(
                        session: model.session,
                        modelLabel: model.isSteering
                            ? ThreadOverview.modelText(
                                model: model.session.modelName ?? thread.modelLabel, effort: model.session.reasoningEffort)
                            : thread.modelLabel,
                        pendingInput: model.pendingInput,
                        draft: model.showsFollowUp ? $model.followUpDraft : $model.draft,
                        canSend: model.canSend,
                        isSending: model.isSending,
                        error: showsInputForm ? nil : model.composerError,
                        notice: model.answerNotice,
                        sendingChoice: model.sendingChoice,
                        onSend: { Task { await model.send() } },
                        onChoose: { choice in Task { await model.choose(choice) } },
                        onOpenForm: { showsInputForm = true },
                        onDecline: { confirmsDecline = true },
                        onRetry: composerRetry,
                        isSteering: model.isSteering,
                        showsFollowUp: model.showsFollowUp,
                        nextRunSelection: model.followUpModel,
                        onPickNextRunModel: openModelPicker,
                        messageFocus: $composerFocused,
                        suggestionEditorFocus: $suggestionEditorFocused,
                        messageModel: model.showsPhotoComposer || model.showsComposerSuggestions ? model : nil,
                        readOnlyReason: model.readOnlyReason
                    )
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: isAtBottom)
            }
            .onChange(of: thread.items.count + model.steerBubbles.count) {
                guard isAtBottom else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                    proxy.scrollTo(Self.bottomAnchor, anchor: .bottom)
                }
            }
        }
    }

    private func openModelPicker() {
        guard model.canChooseFollowUpModel else { return }
        restoresComposerFocus = model.showsComposerSuggestions ? suggestionEditorFocused : composerFocused
        suggestionEditorFocused = false
        composerFocused = false
        showsModelPicker = true
    }

    private func restoreComposerFocus() {
        defer { restoresComposerFocus = false }
        guard restoresComposerFocus, model.canChooseFollowUpModel else { return }
        if model.showsComposerSuggestions { suggestionEditorFocused = true } else { composerFocused = true }
    }

    private var composerRetry: (() -> Void)? {
        if model.showsFollowUp || model.isSteering {
            return model.photoImportError == nil && model.messageError?.recoverable == true ? { Task { await model.send() } } : nil
        }
        return model.failedResolution == nil ? nil : { Task { await model.retryFailedAnswer() } }
    }

    private static let bottomAnchor = "thread-bottom"
}

private extension View {
    /// Opens long threads at the latest item without pinning short ones to the bottom.
    @ViewBuilder
    func startsAtBottom() -> some View {
        if #available(iOS 18.0, *) {
            defaultScrollAnchor(.bottom, for: .initialOffset)
        } else {
            defaultScrollAnchor(.bottom)
        }
    }
}

/// The thread's full title (the navigation bar truncates it), status, and the shared metadata:
/// project, branch, pull request with its state, runner.
private struct ThreadHeader: View {
    let session: SessionSummary
    let isStale: Bool

    private var statusLabel: String { isStale ? "Last known: \(session.status.label)" : session.status.label }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(session.title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.aven.foreground)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                if isStale {
                    Text(statusLabel)
                        .font(Font.aven.caption)
                        .foregroundStyle(Color.aven.mutedForeground)
                } else {
                    StatusBadge(status: session.status)
                }
                if session.parentSessionId != nil {
                    Label("Fork", systemImage: "arrow.triangle.branch")
                        .labelStyle(CompactLabelStyle())
                        .font(Font.aven.caption)
                        .foregroundStyle(Color.aven.mutedForeground)
                }
            }
            ThreadRowMeta(session: session, showsBranch: true, showsAge: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("threadHeader")
    }

    private var spokenLabel: String {
        var parts = [session.title, statusLabel]
        if session.parentSessionId != nil { parts.append("fork") }
        parts.append("project \(session.projectName)")
        if let branch = session.branch { parts.append("branch \(branch)") }
        parts.append(contentsOf: ThreadSpokenSummary.metaParts(for: session))
        return parts.joined(separator: ", ")
    }
}

/// Takes the person back to the newest item after they scrolled up.
private struct JumpToLatestButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.down")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.aven.foreground)
                .frame(width: AvenSpacing.minTapTarget, height: AvenSpacing.minTapTarget)
                .background(Color.aven.raised, in: Circle())
                .overlay { Circle().strokeBorder(Color.aven.borderStrong, lineWidth: 1) }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Jump to latest")
        .accessibilityIdentifier("jumpToLatest")
    }
}

#if DEBUG
#Preview("Question with choices") {
    NavigationStack {
        ThreadDetailView(model: .init(session: PreviewData.waitingOnQuestion, service: PreviewData.service()))
    }
    .previewChrome()
}

#Preview("Secret request") {
    NavigationStack {
        ThreadDetailView(model: .init(session: PreviewData.waitingOnSecret, service: PreviewData.service()))
    }
    .previewChrome()
}

#Preview("Running") {
    NavigationStack {
        ThreadDetailView(model: .init(session: PreviewData.running, service: PreviewData.service()))
    }
    .previewChrome()
}

#Preview("Not started") {
    NavigationStack {
        ThreadDetailView(model: .init(session: PreviewData.notStarted, service: PreviewData.service()))
    }
    .previewChrome()
}

#Preview("Idle with pull request") {
    NavigationStack {
        ThreadDetailView(model: .init(session: PreviewData.idle, service: PreviewData.service()))
    }
    .previewChrome()
}

#Preview("Idle offline") {
    let service = PreviewData.service(.offline)
    let home = ThreadListViewModel(service: service)
    return NavigationStack {
        ThreadDetailView(model: .init(session: PreviewData.idle, service: service, home: home))
    }
    .previewChrome()
    .task { await home.refresh() }
}

#Preview("Failed") {
    NavigationStack {
        ThreadDetailView(model: .init(session: PreviewData.failed, service: PreviewData.service()))
    }
    .previewChrome()
}

#Preview("Live run") {
    NavigationStack {
        ThreadDetailView(model: .init(session: PreviewData.running, service: PreviewData.service(.liveUpdates)))
    }
    .previewChrome()
}

#Preview("Reconnecting") {
    let model = ThreadDetailViewModel(session: PreviewData.running, service: PreviewData.service())
    model.apply(
        AgentEvent(
            eventId: "preview-reconnect", sequence: 1, sessionId: PreviewData.running.id, timestamp: PreviewData.now,
            kind: .connectionChanged(.reconnecting)))
    return NavigationStack { ThreadDetailView(model: model) }
        .previewChrome()
}

#Preview("Long title, AX3") {
    var session = PreviewData.idle
    session.title = "Tighten the landing page copy and make every heading fit on one line on small phones"
    return NavigationStack { ThreadDetailView(model: .init(session: session, service: PreviewData.service())) }
        .previewChrome()
        .dynamicTypeSize(.accessibility3)
}
#endif
