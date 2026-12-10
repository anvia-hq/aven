import SwiftUI

struct ThreadFileViewer: View {
    @State private var model: ThreadFileViewerModel
    let onDone: () -> Void

    init(model: ThreadFileViewerModel, onDone: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.onDone = onDone
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.aven.background)
            .navigationTitle(model.file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onDone)
                        .accessibilityIdentifier("fileViewerDone")
                }
            }
            .task(id: model.attempt) { await model.load() }
            .onDisappear { model.clear() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView("Loading file…")
        case .text(let lines, let truncated):
            textContents(lines, truncated: truncated)
        case .binary:
            StateView(title: "Binary file", systemImage: "doc", message: Text("This file can’t be displayed as text."))
        case .missing:
            StateView(title: "File not found", systemImage: "doc.badge.ellipsis", message: Text("It may have been moved or deleted."))
        case .runnerUnavailable:
            StateView(
                title: "Runner unavailable", systemImage: "externaldrive.badge.xmark",
                message: Text("The runner that holds this workspace is offline.")
            )
        case .failure(let error):
            StateView(
                title: "Couldn’t load file", systemImage: "exclamationmark.triangle", message: Text(error.message),
                action: error.recoverable ? .init(title: "Retry", identifier: "fileRetry") { model.clear() } : nil
            )
        }
    }

    private func textContents(_ lines: [String], truncated: Bool) -> some View {
        VStack(spacing: 0) {
            if truncated {
                NoticeBanner(
                    tone: .warning, systemImage: "doc.badge.ellipsis",
                    message: Text("Showing only part of this file. The rest wasn’t loaded.")
                )
                .padding(AvenSpacing.screenInset)
                .accessibilityIdentifier("fileTruncated")
            }
            if lines.isEmpty {
                StateView(title: "Empty file", systemImage: "doc", message: Text("This file has no text."))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(lines.indices, id: \.self) { index in
                            Text(verbatim: lines[index].isEmpty ? " " : lines[index])
                                .font(Font.aven.code)
                                .foregroundStyle(Color.aven.foreground)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityHidden(lines[index].isEmpty)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(AvenSpacing.screenInset)
                }
                .accessibilityIdentifier("fileText")
            }
        }
    }
}

#if DEBUG
#Preview("File viewer, large") {
    fileViewerPreview(ThreadFolder.root.child(named: "workspace-notes").file(named: "handoff.md"))
}

#Preview("File viewer, empty") {
    fileViewerPreview(ThreadFolder.root.child(named: "docs").file(named: "empty.txt"))
}

#Preview("File viewer, truncated") {
    fileViewerPreview(ThreadFolder.root.child(named: "docs").file(named: MockThreadFiles.unicodeName))
}

#Preview("File viewer, AX3") {
    fileViewerPreview(ThreadFolder.root.child(named: "docs").file(named: MockThreadFiles.unicodeName))
        .dynamicTypeSize(.accessibility3)
}

@MainActor
private func fileViewerPreview(_ file: ThreadFileRoute) -> some View {
    NavigationStack {
        ThreadFileViewer(
            model: ThreadFileViewerModel(file: file, sessionID: MockFixtures.SessionID.rateLimiter, service: PreviewData.service()),
            onDone: {}
        )
    }
    .previewChrome()
}
#endif
