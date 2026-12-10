import Foundation
import Observation

/// Screen state for the Threads list (shared with Activity and Settings). Orchestrates loading, live updates, search and filter;
/// grouping/filtering/event rules live in pure helpers.
@MainActor
@Observable
final class ThreadListViewModel {
    enum ViewState: Equatable {
        case loading
        case loaded
        case empty
        case error(AvenError)
        case signedOut
        /// The server ended the session before anything was loaded (PRD F-02).
        case sessionExpired
    }

    private(set) var state: ViewState = .loading
    private(set) var host: Host?
    private(set) var sessions: [SessionSummary] = []
    private var unreadThreads = UnreadThreads()
    /// True when the list comes from the local cache because the host is unreachable.
    private(set) var isShowingCachedData = false
    private(set) var lastThreadsUpdate: Date?
    /// The server ended the session (`401`). What was loaded stays on screen, read-only, under a
    /// banner that asks to sign in again (PRD F-02).
    private(set) var isSessionExpired = false

    var searchText = ""
    var selectedGroup: ThreadGroup?
    /// Why the last pin, rename, snooze or archive did not take, until dismissed.
    var actionError: String?
    /// Bumped by `retry()`; the view keys its load-and-observe task on it so a retry
    /// restarts both the snapshot fetch and the event stream.
    private(set) var connectionAttempt = 0

    private let service: any AvenService
    private let unreadStore: UnreadThreadStore?
    private var unreadScope: ThreadListScope?
    private var openThreadID: String?

    init(service: any AvenService, unreadStore: UnreadThreadStore? = nil) {
        self.service = service
        self.unreadStore = unreadStore
    }

    // MARK: - Derived state

    /// Sessions after search, before the group filter, archived ones included (drives chip counts).
    private var searchedSessions: [SessionSummary] {
        ThreadFilter.matching(sessions, query: searchText)
    }

    var sections: [ThreadSection] {
        ThreadGrouping.sections(
            from: ThreadFilter.apply(searchedSessions, query: "", group: selectedGroup)
        )
    }

    /// The run board after search and status filter.
    var board: ThreadBoard {
        ThreadBoard.make(from: ThreadFilter.apply(searchedSessions, query: "", group: selectedGroup))
    }

    /// Running sessions across the whole host, independent of search and filter.
    var runningCount: Int {
        sessions.filter { $0.status == .running }.count
    }

    func showsNew(_ session: SessionSummary) -> Bool {
        session.status == .idle && !session.isShelved && unreadThreads.ids.contains(session.id)
    }

    var groupCounts: [ThreadGroup: Int] {
        ThreadFilter.counts(searchedSessions)
    }

    var isFiltering: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedGroup != nil
    }

    var isOffline: Bool {
        isShowingCachedData || host?.connectionState == .offline
    }

    var readOnlyReason: ThreadReadOnlyReason? {
        if isSessionExpired { return .sessionExpired }
        return isOffline ? .offline : nil
    }

    var snapshotScope: ThreadListScope? { unreadScope }

    /// Mutations (starting a session) need a live, authorised host (PRD F-09: offline cache is read-only).
    var canCreateSession: Bool {
        guard host?.connectionState == .online, readOnlyReason == nil else { return false }
        return state == .loaded || state == .empty
    }

    /// Why New thread is unavailable, for VoiceOver.
    var newThreadHint: String? {
        if let readOnlyReason { return readOnlyReason.message }
        if host == nil { return "Sign in to start a thread" }
        return canCreateSession ? nil : "Unavailable right now"
    }

    var projects: [ProjectRef] {
        var seen = Set<String>()
        return
            sessions
            .compactMap { session -> ProjectRef? in
                guard seen.insert(session.projectId).inserted else { return nil }
                return ProjectRef(id: session.projectId, name: session.projectName)
            }
            .sorted { $0.name < $1.name }
    }

    // MARK: - Intents

    func load() async {
        let attempt = connectionAttempt
        if lastThreadsUpdate == nil, !isShowingCachedData { state = .loading }

        do {
            let connectedHost = try await service.currentHost()
            guard attempt == connectionAttempt, !Task.isCancelled else { return }
            guard let connectedHost else {
                signedOut()
                return
            }
            let snapshot = try await service.sessions()
            guard attempt == connectionAttempt, !Task.isCancelled else { return }
            let host = try await hostForSnapshot(snapshot, connectedHost: connectedHost)
            guard attempt == connectionAttempt, !Task.isCancelled else { return }
            show(snapshot, from: host)
        } catch is CancellationError {
            // View went away mid-load; keep whatever is on screen.
        } catch let error as AvenError {
            guard attempt == connectionAttempt, !Task.isCancelled else { return }
            switch error {
            case .signedOut: signedOut()
            case .sessionExpired: reportConnectionFailure(error)
            case .hostUnreachable, .serverUnreachable:
                if lastThreadsUpdate != nil || isShowingCachedData {
                    reportConnectionFailure(error)
                } else {
                    state = .error(error)
                }
            default: state = .error(error)
            }
        } catch {
            guard attempt == connectionAttempt, !Task.isCancelled else { return }
            state = .error(.unknown)
        }
    }

    private func hostForSnapshot(_ snapshot: SessionsSnapshot, connectedHost: Host) async throws -> Host {
        if snapshot.isFromCache {
            var cachedHost = connectedHost
            cachedHost.connectionState = .offline
            return cachedHost
        }
        // The list request can be the first one to succeed after reconnecting.
        guard connectedHost.connectionState == .offline else { return connectedHost }
        guard let refreshedHost = try await service.currentHost() else { throw AvenError.signedOut }
        return refreshedHost
    }

    private func show(_ snapshot: SessionsSnapshot, from host: Host) {
        restoreUnread(for: snapshot.scope, hostID: host.id)
        self.host = host
        isSessionExpired = false
        sessions = snapshot.sessions
        isShowingCachedData = snapshot.isFromCache
        if !isOffline {
            updateUnread { $0.observeSnapshot(snapshot.sessions, openID: openThreadID) }
        } else if let openThreadID {
            updateUnread { $0.markRead(openThreadID) }
        }
        lastThreadsUpdate = snapshot.isFromCache ? snapshot.updatedAt : (snapshot.updatedAt ?? .now)
        state = sessions.isEmpty ? .empty : .loaded
    }

    func refresh() async {
        await load()
    }

    func retry() {
        connectionAttempt += 1
    }

    /// Account and workspace changes must discard the previous list before reloading.
    func reloadContext() {
        signedOut()
        clearFilters()
        actionError = nil
        state = .loading
        retry()
    }

    /// Applies live events until the stream ends or the calling task is cancelled.
    func observeEvents() async {
        guard state == .loaded || state == .empty else { return }
        for await event in service.events() {
            guard !Task.isCancelled else { return }
            apply(event)
        }
        // The stream ends when the session does (a `401`, or sign-out elsewhere): show which.
        guard !Task.isCancelled else { return }
        do {
            if try await service.currentHost() == nil { signedOut() }
        } catch let error as AvenError where error == .sessionExpired {
            reportConnectionFailure(error)
        } catch {
            // Unreachable for now: the next load says so.
        }
    }

    func apply(_ event: AgentEvent) {
        if case .connectionChanged(let connection) = event.kind {
            switch connection {
            case .reconnecting: reportConnectionFailure(.hostUnreachable)
            case .live:
                guard !isSessionExpired else { return }
                host?.connectionState = .online
                isShowingCachedData = false
                lastThreadsUpdate = event.timestamp
            }
            return
        }
        let previousStatus = sessions.first { $0.id == event.sessionId }?.status
        sessions = SessionEventReducer.apply(event, to: sessions)
        if !isOffline, !isSessionExpired {
            if let updated = sessions.first(where: { $0.id == event.sessionId }), updated.status != previousStatus {
                updateUnread { $0.observe(updated, openID: openThreadID) }
            }
            lastThreadsUpdate = .now
        }
        if state == .empty, !sessions.isEmpty { state = .loaded }
    }

    func setOpenThread(_ id: String?) {
        openThreadID = id
        if let id { updateUnread { $0.markRead(id) } }
    }

    /// A visible detail stream can report a result before the next list poll sees it.
    func observeOpenThread(_ session: SessionSummary) {
        guard openThreadID == session.id, !isOffline, !isSessionExpired,
            let row = sessions.first(where: { $0.id == session.id }), session.lastSequence >= row.lastSequence
        else { return }
        updateUnread { $0.observe(session, openID: openThreadID) }
    }

    private func restoreUnread(for scope: ThreadListScope?, hostID: String) {
        guard host?.id != hostID || unreadScope != scope else { return }
        unreadScope = scope
        let stored = scope.flatMap { unreadStore?.load(for: $0) } ?? []
        unreadThreads = UnreadThreads(ids: stored)
    }

    private func updateUnread(_ update: (inout UnreadThreads) -> Void) {
        let previous = unreadThreads.ids
        update(&unreadThreads)
        if unreadThreads.ids != previous, let unreadScope {
            unreadStore?.save(unreadThreads.ids, for: unreadScope)
        }
    }

    /// Not signed in: drop everything shown from the old session.
    private func signedOut() {
        host = nil
        sessions = []
        unreadScope = nil
        unreadThreads = UnreadThreads()
        isShowingCachedData = false
        lastThreadsUpdate = nil
        isSessionExpired = false
        state = .signedOut
    }

    /// The server ended the session: keep what was loaded, read-only, and ask to sign in again.
    func reportConnectionFailure(_ error: AvenError) {
        switch ThreadReadOnlyReason(error: error) {
        case .sessionExpired:
            isSessionExpired = true
            isShowingCachedData = false
            host?.connectionState = .authExpired
            state = sessions.isEmpty ? .sessionExpired : .loaded
        case .offline where !isSessionExpired:
            isShowingCachedData = true
            host?.connectionState = .offline
            state = sessions.isEmpty ? .empty : .loaded
        default:
            break
        }
    }

    /// A thread this app just started; the server's next list has it too.
    func add(_ session: SessionSummary) {
        guard !sessions.contains(where: { $0.id == session.id }) else { return }
        sessions.insert(session, at: 0)
        if !isOffline, !isSessionExpired {
            updateUnread { $0.observe(session, openID: openThreadID) }
        }
        if state == .empty { state = .loaded }
    }

    // MARK: - Thread actions (PRD F-16)

    /// Pins, renames, snoozes and archives need a live server, and only the creator may.
    func canChange(_ session: SessionSummary) -> Bool {
        session.isCreatedByViewer && canCreateSession
    }

    /// Pins show at once, as on the web, and go back if the server refuses.
    func togglePin(_ session: SessionSummary) async {
        guard canChange(session) else { return }
        let before = session.pinnedAt
        let wantsPin = before == nil
        replace(session.id) { $0.pinnedAt = wantsPin ? .now : nil }
        do {
            let pinnedAt = try await service.setPinned(wantsPin, sessionId: session.id)
            replace(session.id) { $0.pinnedAt = pinnedAt }
        } catch {
            replace(session.id) { $0.pinnedAt = before }
            if let error = error as? AvenError { reportConnectionFailure(error) }
            actionError = message(for: error, doing: wantsPin ? "pin" : "unpin")
        }
    }

    /// Renames, snoozes, archives and restores show once the server took them.
    func apply(_ change: ThreadChange, to session: SessionSummary) async {
        guard canChange(session) else { return }
        var change = change
        if case .rename(let title) = change {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            change = .rename(trimmed)
        }
        do {
            try await service.update(change, sessionId: session.id)
            replace(session.id) { updated in
                switch change {
                case .rename(let title): updated.title = title
                case .state(let state): updated.state = state
                }
            }
        } catch {
            if let error = error as? AvenError { reportConnectionFailure(error) }
            actionError = message(for: error, doing: change.verb)
        }
    }

    private func replace(_ id: String, _ change: (inout SessionSummary) -> Void) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        change(&sessions[index])
    }

    private func message(for error: Error, doing verb: String) -> String {
        let reason = (error as? AvenError)?.message ?? AvenError.unknown.message
        return "Couldn't \(verb) the thread. \(reason)"
    }

    func clearFilters() {
        searchText = ""
        selectedGroup = nil
    }
}
