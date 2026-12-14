extension ThreadDetailViewModel {
    func makeFilesModel(for folder: ThreadFolder) -> ThreadFilesViewModel {
        ThreadFilesViewModel(folder: folder, sessionID: session.id, service: service)
    }

    func makeFileViewerModel(for file: ThreadFileRoute) -> ThreadFileViewerModel {
        ThreadFileViewerModel(file: file, sessionID: session.id, service: service)
    }

    func makePullRequestChecksModel(for pullRequest: PullRequestRef) -> PullRequestChecksViewModel {
        PullRequestChecksViewModel(pullRequest: pullRequest, sessionId: session.id, service: service)
    }

    func makeDiffSummaryModel() -> DiffSummaryViewModel {
        DiffSummaryViewModel(sessionId: session.id, service: service, thread: self)
    }
}
