enum MockComposerSkills {
    private static let catalog: [ComposerSkill] = [
        .init(name: "review-changes", summary: "Review this repository’s changes.", source: .repository),
        .init(name: "release-notes", summary: "Draft notes for the next release.", source: .personal),
        .init(name: "review-changes", summary: "Apply my personal review checklist.", source: .personal),
        .init(name: "summarize", summary: "Summarize the current thread.", source: .builtIn),
        .init(name: "review-changes", summary: "Review a proposed change.", source: .builtIn),
    ]

    static func available(workspaceReady: Bool) -> [ComposerSkill] {
        catalog.filter { workspaceReady || $0.source != .repository }
    }
}

extension MockAvenService {
    nonisolated var supportsComposerSuggestions: Bool { true }

    func composerSkills(sessionId: String?) async throws -> [ComposerSkill] {
        guard let sessionId else {
            _ = try await runners()
            return MockComposerSkills.available(workspaceReady: false)
        }
        _ = try await reachableSession(sessionId)
        return MockComposerSkills.available(workspaceReady: sessionId != MockFixtures.SessionID.settingsMigration)
    }
}
