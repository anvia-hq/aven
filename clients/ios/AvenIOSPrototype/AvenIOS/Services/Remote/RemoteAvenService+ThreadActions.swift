import Foundation

/// What the person does to threads: pin, rename, snooze, archive and restore (PRD F-16),
/// message and stop a run (F-23, F-24), and start a new thread (F-40). Each answers once the
/// server took it.
extension RemoteAvenService {
    func setPinned(_ pinned: Bool, sessionId: String) async throws -> Date? {
        guard let (client, _) = currentClient() else { throw AvenError.signedOut }
        do {
            return try await client.setPinned(pinned, threadId: sessionId).flatMap(RemoteMapping.date)
        } catch {
            throw changeError(error)
        }
    }

    func update(_ change: ThreadChange, sessionId: String) async throws {
        guard let (client, _) = currentClient() else { throw AvenError.signedOut }
        do {
            try await client.updateThread(threadId: sessionId, body: WireThreadUpdate(change))
        } catch {
            throw changeError(error)
        }
    }

    func send(_ text: String, steerId: String, sessionId: String) async throws -> Bool {
        guard let (client, _) = currentClient() else { throw AvenError.signedOut }
        do {
            return try await client.sendMessage(threadId: sessionId, prompt: text, steerId: steerId)
        } catch let error as AvenAPIError where error.status == 409 {
            // A file attached, an agent waiting on an answer, or a run that is finishing.
            throw AvenError(
                code: "conflict", message: error.errorDescription ?? "The agent can't take a message right now.", recoverable: true)
        } catch {
            throw mapped(error)
        }
    }

    func stopRun(sessionId: String) async throws {
        guard let (client, _) = currentClient() else { throw AvenError.signedOut }
        do {
            try await client.cancelRun(threadId: sessionId)
        } catch {
            throw changeError(error)
        }
    }

    func projects() async throws -> [ProjectRef] {
        guard let (client, _) = currentClient() else { throw AvenError.signedOut }
        do {
            return try await client.projects()
                .map { ProjectRef(id: $0.id, name: $0.name, runnerId: $0.runtimeId) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        } catch {
            throw mapped(error)
        }
    }

    func createThread(projectId: String, runnerId: String?, title: String) async throws -> SessionSummary {
        guard let (client, _) = currentClient() else { throw AvenError.signedOut }
        do {
            async let projectsRequest = client.projects()
            let thread = try await client.createThread(projectId: projectId, runtimeId: runnerId, title: title)
            let name = (try? await projectsRequest)?.first { $0.id == projectId }?.name ?? "Project"
            remember(thread, projectName: name)
            return RemoteMapping.summary(thread: thread, projectName: name)
        } catch let error as AvenAPIError where error.status == 422 {
            throw AvenError(code: "invalid_project", message: "This project isn't in your organization anymore.", recoverable: false)
        } catch {
            throw mapped(error)
        }
    }

    func diff(sessionId: String, scope: DiffScope) async throws -> ThreadDiff? {
        guard let (client, _) = currentClient() else { throw AvenError.signedOut }
        do {
            guard let wire = try await client.diff(threadId: sessionId, scope: scope.rawValue) else { return nil }
            return ThreadDiff(files: PatchParser.files(in: wire.patch ?? ""), truncated: wire.truncated ?? false, branch: wire.branch)
        } catch {
            throw mapped(error)
        }
    }

    func pullRequestChecks(sessionId: String) async throws -> [PullRequestChecks] {
        guard let (client, _) = currentClient() else { throw AvenError.signedOut }
        do {
            return try await client.pullRequestChecks(threadId: sessionId).compactMap(RemoteMapping.pullRequestChecks)
        } catch {
            throw mapped(error)
        }
    }

    func artifact(_ name: String, sessionId: String) async throws -> Data {
        guard let (client, _) = currentClient() else { throw AvenError.signedOut }
        do {
            return try await client.artifact(threadId: sessionId, name: name)
        } catch {
            throw mapped(error)
        }
    }

    func earlierMessages(sessionId: String, before hidden: Int) async throws -> EarlierPage {
        guard let (client, _) = currentClient() else { throw AvenError.signedOut }
        do {
            let page = try await client.earlierMessages(threadId: sessionId, before: hidden)
            // Earlier messages hold finished runs only: no live run, no error to repeat.
            let items = RemoteMapping.items(from: Transcript(messages: page.messages), at: .distantPast)
            return EarlierPage(items: items, hidden: page.hidden)
        } catch {
            throw mapped(error)
        }
    }

    /// The "own" thread routes answer `404` to anyone but the creator.
    private func changeError(_ error: Error) -> Error {
        if let error = error as? AvenAPIError, error.status == 404 { return AvenError.notThreadCreator }
        return mapped(error)
    }
}
