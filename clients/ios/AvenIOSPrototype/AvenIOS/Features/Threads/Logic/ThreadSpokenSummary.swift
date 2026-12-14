import Foundation

/// What VoiceOver reads for a thread in the list (PRD §12): one element per thread, in a fixed
/// order: title, status, project, age, then what it is doing or asking. Raw tool targets
/// (commands, paths) never appear (PRD §11).
enum ThreadSpokenSummary {
    static func description(for session: SessionSummary, now: Date, showsNew: Bool = false, isStale: Bool = false) -> String {
        var parts = [session.title]
        if session.parentSessionId != nil { parts.append("fork") }
        parts.append(isStale ? "Last known: \(session.status.label)" : session.status.label)
        if showsNew { parts.append("New") }
        if session.isShelved { parts.append(session.state.label) }
        parts.append("project \(session.projectName)")
        parts.append(spokenAge(of: session.updatedAt, now: now))
        parts.append(contentsOf: metaParts(for: session))
        if !(isStale && session.status == .running), let activity = activity(for: session, now: now) { parts.append(activity) }
        return parts.joined(separator: ", ")
    }

    /// Pull request and runner, as spoken.
    static func metaParts(for session: SessionSummary) -> [String] {
        var parts: [String] = []
        if let pullRequest = session.pullRequest {
            parts.append(["pull request \(pullRequest.number)", pullRequest.state?.label].compactMap(\.self).joined(separator: " "))
        }
        if let runner = session.runnerName { parts.append("on \(runner)") }
        return parts
    }

    /// The live step, the pending question or the failure, whichever applies.
    static func activity(for session: SessionSummary, now: Date) -> String? {
        switch session.status {
        case .running:
            var text: [String] = []
            if let start = session.runStartedAt { text.append("for \(RunFormat.spokenElapsed(from: start, to: now))") }
            if let live = session.recentSteps.last(where: \.isLive) {
                text.append("now \(live.label)" + (live.detail.isEmpty ? "" : ", \(live.detail)"))
            }
            return text.isEmpty ? nil : text.joined(separator: ", ")
        case .needsInput:
            let question = session.pendingQuestion ?? session.lastEventSummary
            return "\(session.pendingKind.verb): \(question)"
        case .failed:
            return session.lastEventSummary.isEmpty ? nil : "error: \(session.lastEventSummary)"
        case .idle, .notStarted:
            return nil
        }
    }

    /// "5 minutes ago", "yesterday". The app's text is English for now, so the formatter is too.
    static func spokenAge(of date: Date, now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.unitsStyle = .full
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: min(date, now), relativeTo: now)
    }
}

extension PullRequestRef.State {
    var label: String {
        switch self {
        case .open: "open"
        case .draft: "draft"
        case .merged: "merged"
        case .closed: "closed"
        }
    }

    var symbolName: String {
        switch self {
        case .open, .draft: "arrow.triangle.pull"
        case .merged: "arrow.triangle.merge"
        case .closed: "xmark.circle"
        }
    }
}
