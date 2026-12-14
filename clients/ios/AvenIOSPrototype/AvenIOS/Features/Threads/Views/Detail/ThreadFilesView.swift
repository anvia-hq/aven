import SwiftUI

struct ThreadFilesView: View {
    @State private var model: ThreadFilesViewModel

    init(model: ThreadFilesViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.aven.background)
            .navigationTitle(model.folder.name)
            .navigationBarTitleDisplayMode(.inline)
            .task(id: model.attempt) { await model.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView("Loading folder…")
        case .loaded(let entries) where entries.isEmpty:
            StateView(
                title: "Folder is empty", systemImage: "folder",
                message: Text("There are no files or subfolders here.")
            )
        case .loaded(let entries):
            List(entries) { entry in
                if entry.kind == .directory {
                    NavigationLink(value: model.folder.child(named: entry.name)) {
                        entryLabel(entry)
                    }
                    .accessibilityLabel("Folder, \(entry.name)")
                    .accessibilityIdentifier("folder.\(entry.name)")
                    .listRowBackground(Color.aven.card)
                } else {
                    NavigationLink(value: model.folder.file(named: entry.name)) {
                        entryLabel(entry)
                    }
                    .accessibilityLabel("File, \(entry.name)")
                    .accessibilityIdentifier("file.\(entry.name)")
                    .listRowBackground(Color.aven.card)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
        case .runnerUnavailable:
            StateView(
                title: "Runner unavailable", systemImage: "externaldrive.badge.xmark",
                message: Text("The runner that holds this workspace is offline.")
            )
        case .failure(let error):
            StateView(
                title: "Couldn’t load folder", systemImage: "exclamationmark.triangle",
                message: Text(error.message),
                action: error.recoverable ? .init(title: "Retry", identifier: "folderRetry") { model.retry() } : nil
            )
        }
    }

    private func entryLabel(_ entry: ThreadFileEntry) -> some View {
        Label {
            Text(entry.name)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Color.aven.foreground)
        } icon: {
            Image(systemName: entry.kind == .directory ? "folder" : "doc")
                .foregroundStyle(entry.kind == .directory ? Color.aven.info : Color.aven.mutedForeground)
                .accessibilityHidden(true)
        }
        .font(Font.aven.body)
        .frame(minHeight: AvenSpacing.minTapTarget)
    }
}

#if DEBUG
#Preview("Files, empty folder") {
    filesPreview(MockFixtures.SessionID.rateLimiter, folder: .root.child(named: "docs").child(named: "empty"))
}

#Preview("Files, shared thread") {
    filesPreview(MockFixtures.SessionID.webhookKey)
}

#Preview("Files, runner unavailable") {
    filesPreview(MockFixtures.SessionID.stagingDeploy)
}

#Preview("Files, long name at AX3") {
    filesPreview(MockFixtures.SessionID.rateLimiter, folder: .root.child(named: "docs"))
        .dynamicTypeSize(.accessibility3)
}

@MainActor
private func filesPreview(_ sessionID: String, folder: ThreadFolder = .root) -> some View {
    let service = PreviewData.service()
    return NavigationStack {
        ThreadFilesView(model: ThreadFilesViewModel(folder: folder, sessionID: sessionID, service: service))
            .navigationDestination(for: ThreadFolder.self) { child in
                ThreadFilesView(model: ThreadFilesViewModel(folder: child, sessionID: sessionID, service: service))
            }
            .navigationDestination(for: ThreadFileRoute.self) { file in
                ThreadFileViewer(model: ThreadFileViewerModel(file: file, sessionID: sessionID, service: service), onDone: {})
            }
    }
    .previewChrome()
}
#endif
