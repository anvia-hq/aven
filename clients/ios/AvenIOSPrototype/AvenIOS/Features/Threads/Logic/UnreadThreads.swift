/// Tracks which observed runs stopped before their thread was opened.
struct UnreadThreads {
    private(set) var ids: Set<String> = []
    private var runningIDs: Set<String> = []

    init(ids: Set<String> = []) {
        self.ids = ids
    }

    mutating func observeSnapshot(_ sessions: [SessionSummary], openID: String?) {
        let knownIDs = Set(sessions.map(\.id))
        ids.formIntersection(knownIDs)
        runningIDs.formIntersection(knownIDs)
        for session in sessions { observe(session, openID: openID) }
    }

    mutating func observe(_ session: SessionSummary, openID: String?) {
        if session.id == openID { markRead(session.id) }
        if session.status == .running {
            runningIDs.insert(session.id)
        } else if runningIDs.remove(session.id) != nil, session.id != openID {
            ids.insert(session.id)
        }
    }

    mutating func markRead(_ id: String) {
        ids.remove(id)
    }
}
