import SwiftUI

/// The Threads tab (PRD v0.2 F-10–12), a live run board: what waits on you first, then what
/// each running agent is doing right now, then the rest.
struct ThreadListView: View {
    @Bindable var model: ThreadListViewModel
    var workspaceName: String? = nil

    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The thread being renamed, and the name typed so far.
    @State private var renaming: SessionSummary?
    @State private var newTitle = ""

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.aven.background)
            .navigationTitle("Threads")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        router.showProjects()
                    } label: {
                        Label("Projects", systemImage: "folder")
                    }
                    .accessibilityIdentifier("projectsButton")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        router.present(.newThread)
                    } label: {
                        Label("New thread", systemImage: "plus")
                    }
                    .disabled(!model.canCreateSession)
                    .accessibilityHint(model.newThreadHint ?? "")
                    .accessibilityIdentifier("newSessionButton")
                }
            }
            .alert("Rename thread", isPresented: isRenaming, presenting: renaming) { session in
                TextField("Title", text: $newTitle)
                    .accessibilityIdentifier("renameField")
                Button("Cancel", role: .cancel) {}
                Button("Rename") {
                    let title = newTitle
                    Task { await model.apply(.rename(title), to: session) }
                }
                .disabled(!model.canChange(session))
                .accessibilityIdentifier("renameConfirm")
            }
            .alert("Something didn't work", isPresented: hasActionError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.actionError ?? "")
            }
    }

    private var isRenaming: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }

    private var hasActionError: Binding<Bool> {
        Binding(get: { model.actionError != nil }, set: { if !$0 { model.actionError = nil } })
    }

    private func rename(_ session: SessionSummary) {
        newTitle = session.title
        renaming = session
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            loadingList
        case .signedOut:
            signedOutView
        case .sessionExpired:
            sessionExpiredView
        case .error(let error):
            errorView(error)
        case .loaded, .empty:
            boardList
        }
    }

    // MARK: - Board

    private var boardList: some View {
        let board = model.board

        return List {
            boardNotices.boardRow(top: 2, bottom: 2)

            if model.state == .empty {
                emptyState.boardRow()
            } else if board.isEmpty {
                noMatchesState.boardRow()
            } else {
                ForEach(board.needsInput) { session in
                    InputBanner(session: session, readOnlyReason: model.readOnlyReason) { router.openThread(session) }
                        .accessibilityIdentifier("sessionCard.\(session.id)")
                        .boardRow()
                        .threadActions(session, model: model, onRename: rename)
                }

                if !board.active.isEmpty {
                    BoardHeading(title: model.isOffline ? "Previously active" : "Running", detail: activeDetail(board))
                        .boardRow(top: AvenSpacing.md, bottom: 2)
                    ForEach(board.active) { session in
                        Button {
                            router.openThread(session)
                        } label: {
                            RunCard(session: session, showsLiveTimer: model.readOnlyReason == nil, isStale: model.isOffline)
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(ThreadSpokenSummary.description(for: session, now: .now, isStale: model.isOffline))
                        .accessibilityValue(model.isOffline ? "Last known status, read only" : "")
                        .accessibilityHint("Opens the thread")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("sessionCard.\(session.id)")
                        .boardRow()
                        .threadActions(session, model: model, onRename: rename)
                    }
                }

                if !board.pinned.isEmpty {
                    BoardHeading(title: "Pinned", detail: "\(board.pinned.count)")
                        .boardRow(top: AvenSpacing.md, bottom: 0)
                        .accessibilityIdentifier("pinnedSection")
                    threadRows(board.pinnedRows)
                }

                // The rest, by when it was last touched (Today, Yesterday, …), as on the web.
                ForEach(board.earlierSections(now: .now)) { section in
                    BoardHeading(title: section.label, detail: "\(section.rows.count)")
                        .boardRow(top: AvenSpacing.md, bottom: 0)
                    threadRows(section.rows)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .searchable(text: $model.searchText, prompt: "Search threads or projects")
        .refreshable { await model.refresh() }
        .animation(boardAnimation, value: board)
        .accessibilityIdentifier("sessionsList")
    }

    private var boardNotices: some View {
        Group {
            if let host = model.host {
                HostStatusHeader(host: host, runningCount: model.runningCount, workspaceName: workspaceName) {
                    router.showSettings()
                }
            }
            if let reason = model.readOnlyReason {
                let retry: (() -> Void)? = reason == .offline ? { model.retry() } : nil
                ThreadReadOnlyBanner(
                    reason: reason, updatedAt: model.lastThreadsUpdate,
                    onSignIn: { router.present(.signIn) }, onRetry: retry)
            }
            if model.state == .loaded {
                StatusFilterBar(selection: $model.selectedGroup, counts: model.groupCounts)
            }
        }
    }

    private var boardAnimation: Animation? {
        guard model.readOnlyReason == nil else { return nil }
        return reduceMotion ? .easeOut(duration: 0.2) : .snappy(duration: 0.35)
    }

    /// One list row per thread, so each can be swiped on its own.
    private func threadRows(_ rows: [BoardRow]) -> some View {
        ForEach(rows) { row in
            let session = row.session
            let showsNew = model.showsNew(session)
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Button {
                    router.openThread(session)
                } label: {
                    ThreadRow(session: session, isNested: row.isNested, now: context.date, showsNew: showsNew)
                }
                .buttonStyle(PressableStyle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(ThreadSpokenSummary.description(for: session, now: context.date, showsNew: showsNew))
                .accessibilityHint("Opens the thread")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("sessionCard.\(session.id)")
            }
            .boardRow(top: 0, bottom: 0)
            .threadActions(session, model: model, onRename: rename)
        }
    }

    private func activeDetail(_ board: ThreadBoard) -> String {
        if model.isOffline { return "Saved snapshot" }
        var parts = ["\(board.runningCount) running"]
        if board.notStartedCount > 0 { parts.append("\(board.notStartedCount) not started") }
        return parts.joined(separator: " · ")
    }

    private var emptyState: some View {
        let offline = model.isOffline
        return StateView(
            title: offline ? "No cached threads" : "No threads yet",
            systemImage: "rectangle.stack",
            message: offline ? Text("Connect to the server to load your threads.") : Text("Start a thread to see it here."),
            action: offline ? nil : .init(title: "New thread", isDisabled: !model.canCreateSession) { router.present(.newThread) }
        )
        .accessibilityIdentifier("emptyState")
    }

    private var noMatchesState: some View {
        let query = model.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return StateView(
            title: "No matching threads",
            systemImage: "magnifyingglass",
            message: query.isEmpty
                ? Text("No threads with this status.")
                : Text("Nothing matches “\(query)” with the current filter."),
            action: .init(title: "Clear filters", isProminent: false) { model.clearFilters() }
        )
        .accessibilityIdentifier("noMatchesState")
    }

    // MARK: - Loading / signed out / error

    private var loadingList: some View {
        List {
            if let workspaceName {
                ProgressView("Loading \(workspaceName)…")
                    .controlSize(.regular)
                    .boardRow()
                    .accessibilityIdentifier("loadingWorkspace")
            }
            ForEach(0..<3, id: \.self) { _ in
                RunCardPlaceholder().boardRow()
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDisabled(true)
        .accessibilityLabel("Loading threads")
        .accessibilityIdentifier("loadingList")
    }

    private var signedOutView: some View {
        StateView(
            title: "Not signed in",
            systemImage: "server.rack",
            message: Text("Sign in to your Aven server to follow your agents' threads."),
            action: .init(title: "Sign in", identifier: "signInButton") { router.present(.signIn) }
        )
    }

    private var sessionExpiredView: some View {
        StateView(
            title: "Your session ended",
            systemImage: "key.slash",
            message: Text(ThreadReadOnlyReason.sessionExpired.message),
            action: .init(title: "Sign in", identifier: "sessionExpiredSignIn") { router.present(.signIn) }
        )
        .accessibilityIdentifier("sessionExpiredState")
    }

    @ViewBuilder
    private func errorView(_ error: AvenError) -> some View {
        if error == .incompatibleServer {
            StateView(
                title: "This server's version isn't supported",
                systemImage: "exclamationmark.triangle",
                message: Text(
                    "The server answered in a way this app doesn't understand. Update the app, or ask the server's admin to update Aven.")
            )
            .accessibilityIdentifier("incompatibleState")
        } else if error == .hostUnreachable || error == .serverUnreachable {
            StateView(
                title: "No cached threads",
                systemImage: "wifi.slash",
                message: Text("The server is unreachable and there’s no saved list to show."),
                action: .init(title: "Retry", identifier: "retryButton") { model.retry() }
            )
        } else {
            StateView(
                title: "Couldn't load threads",
                systemImage: "exclamationmark.triangle",
                message: Text(error.message),
                action: error.recoverable ? .init(title: "Retry", identifier: "retryButton") { model.retry() } : nil
            )
        }
    }
}

private struct BoardHeading: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(Font.aven.sectionTitle)
                .foregroundStyle(Color.aven.foreground)
            Spacer(minLength: AvenSpacing.xs)
            Text(detail)
                .font(Font.aven.meta)
                .foregroundStyle(Color.aven.mutedForeground)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private extension View {
    /// Board row: no separators, clear background, screen insets.
    func boardRow(top: CGFloat = 5, bottom: CGFloat = 5) -> some View {
        listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(
                EdgeInsets(
                    top: top,
                    leading: AvenSpacing.screenInset,
                    bottom: bottom,
                    trailing: AvenSpacing.screenInset
                )
            )
    }
}

#if DEBUG
#Preview("Threads") {
    PreviewHomeLoader(.happy) { model in
        NavigationStack { ThreadListView(model: model) }
    }
}

#Preview("Threads, live updates") {
    PreviewHomeLoader(.liveUpdates) { model in
        NavigationStack { ThreadListView(model: model) }
    }
}

#Preview("Offline") {
    PreviewHomeLoader(.offline) { model in
        NavigationStack { ThreadListView(model: model) }
    }
}

#Preview("Offline at launch, saved snapshot") {
    PreviewHomeLoader(.offlineLaunch) { model in
        NavigationStack { ThreadListView(model: model) }
    }
}

#Preview("Offline at launch, no snapshot") {
    PreviewHomeLoader(.offlineLaunchNoCache) { model in
        NavigationStack { ThreadListView(model: model) }
    }
}

#Preview("Empty") {
    PreviewHomeLoader(.empty) { model in
        NavigationStack { ThreadListView(model: model) }
    }
}

#Preview("Error") {
    PreviewHomeLoader(.error) { model in
        NavigationStack { ThreadListView(model: model) }
    }
}

#Preview("Session ended, threads still shown") {
    PreviewHomeLoader(.sessionExpired, refreshes: true) { model in
        NavigationStack { ThreadListView(model: model) }
    }
}

#Preview("Session ended before loading") {
    PreviewHomeLoader(.sessionExpired, refreshes: true, startsEmpty: true) { model in
        NavigationStack { ThreadListView(model: model) }
    }
}

#Preview("Server not supported") {
    PreviewHomeLoader(.incompatible) { model in
        NavigationStack { ThreadListView(model: model) }
    }
}

#Preview("Not signed in") {
    PreviewHomeLoader(.signedOut) { model in
        NavigationStack { ThreadListView(model: model) }
    }
}

#Preview("Loading") {
    NavigationStack {
        ThreadListView(model: ThreadListViewModel(service: PreviewData.service()))
    }
    .previewChrome()
}
#endif
