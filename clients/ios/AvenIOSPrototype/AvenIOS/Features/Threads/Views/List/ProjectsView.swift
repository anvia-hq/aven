import SwiftUI

struct ProjectsView: View {
    @Environment(AppRouter.self) private var router
    @State private var model: ProjectsViewModel

    init(home: ThreadListViewModel, service: any AvenService) {
        _model = State(initialValue: ProjectsViewModel(home: home, service: service))
    }

    var body: some View {
        let key = model.loadKey
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.aven.background)
            .navigationTitle("Projects")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: key) { await model.load(key) }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView("Loading projects…")
        case .ready(let sections, let offline):
            projectList(sections, offline: offline)
        case .error(let error):
            errorState(error)
        }
    }

    private func projectList(_ sections: [ProjectsViewModel.Section], offline: Bool) -> some View {
        List {
            if offline {
                ThreadReadOnlyBanner(reason: .offline, updatedAt: model.home.lastThreadsUpdate, onRetry: { model.retry() })
                    .listRowBackground(Color.clear)
            }
            if sections.isEmpty {
                StateView(
                    title: offline ? "No cached projects" : "No projects yet",
                    systemImage: "folder",
                    message: offline
                        ? Text("Connect to the server to load your workspace’s projects.")
                        : Text("Projects in this workspace will appear here.")
                )
                .listRowBackground(Color.clear)
            }
            ForEach(sections) { section in
                Section {
                    if section.threads.isEmpty {
                        Text(offline ? "No cached threads" : "No threads yet")
                            .font(Font.aven.body)
                            .foregroundStyle(Color.aven.mutedForeground)
                            .accessibilityIdentifier("projectEmpty.\(section.id)")
                    } else {
                        ForEach(section.threads) { session in
                            threadRow(session, offline: offline)
                                .listRowSeparator(.hidden)
                        }
                    }
                } header: {
                    Text(section.project.name)
                        .textCase(nil)
                        .font(Font.aven.sectionTitle)
                        .foregroundStyle(Color.aven.foreground)
                        .accessibilityIdentifier("projectSection.\(section.id)")
                }
                .listRowBackground(Color.aven.card)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("projectsList")
    }

    private func threadRow(_ session: SessionSummary, offline: Bool) -> some View {
        let showsNew = model.home.showsNew(session)
        return TimelineView(.periodic(from: .now, by: 60)) { context in
            Button {
                router.openThread(session)
            } label: {
                ThreadRow(session: session, isNested: false, now: context.date, showsNew: showsNew, showsProject: false, isStale: offline)
            }
            .buttonStyle(PressableStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ThreadSpokenSummary.description(for: session, now: context.date, showsNew: showsNew, isStale: offline))
            .accessibilityHint("Opens the thread")
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("projectThread.\(session.id)")
        }
    }

    private func errorState(_ error: AvenError) -> some View {
        let needsSignIn = error == .signedOut || error == .sessionExpired
        let action: StateView.Action? =
            if needsSignIn {
                .init(title: "Sign in") { router.present(.signIn) }
            } else if error.recoverable {
                .init(title: "Retry", identifier: "projectsRetryButton") { model.retry() }
            } else {
                nil
            }
        return StateView(
            title: needsSignIn ? "Sign in to see projects" : "Couldn’t load projects",
            systemImage: needsSignIn ? "key.slash" : "exclamationmark.triangle",
            message: Text(error.message),
            action: action
        )
    }
}

#if DEBUG
#Preview("Projects with an empty project") {
    PreviewHomeLoader(.happy) { home in
        NavigationStack { ProjectsView(home: home, service: PreviewData.service(.happy)) }
    }
}

#Preview("Projects from a saved list") {
    PreviewHomeLoader(.offlineLaunch) { home in
        NavigationStack { ProjectsView(home: home, service: PreviewData.service(.offlineLaunch)) }
    }
}
#endif
