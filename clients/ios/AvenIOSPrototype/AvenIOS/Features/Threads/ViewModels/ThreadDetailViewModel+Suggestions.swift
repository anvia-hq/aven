import Foundation

extension ThreadDetailViewModel {
    var showsComposerSuggestions: Bool {
        service.supportsComposerSuggestions && session.isCreatedByViewer && (showsFollowUp || isSteering)
    }

    func searchComposerSuggestions(_ query: ComposerSuggestionState.Query) async throws -> ComposerSuggestionResults {
        guard canMutate, showsComposerSuggestions else { return .unavailable }
        switch query.kind {
        case .file:
            switch try await service.searchThreadFiles(sessionId: session.id, query: query.text) {
            case .available(let files): return .available(files.map(ComposerSuggestion.file))
            case .runnerUnavailable: return .unavailable
            }
        case .skill:
            let catalog = try await service.composerSkills(sessionId: session.id)
            return .available(ComposerSuggestion.matchingSkills(catalog, query: query.text).map(ComposerSuggestion.skill))
        }
    }
}
