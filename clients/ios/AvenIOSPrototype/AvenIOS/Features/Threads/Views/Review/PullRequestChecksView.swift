import SwiftUI

/// The thread's pull requests (PRD v0.2 F-31): state, CI as GitHub reports it to the server
/// (an icon and words, not colour alone), the failing checks by name, and Open on GitHub.
struct PullRequestChecksView: View {
    @State private var model: PullRequestChecksViewModel

    @Environment(\.dismiss) private var dismiss

    init(model: PullRequestChecksViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scrollContentBackground(.hidden)
                .background(Color.aven.background)
                .navigationTitle("Pull request")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
                .task { await model.load() }
                .refreshable { await model.load() }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.aven.background)
        .accessibilityIdentifier("pullRequestChecks")
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView().accessibilityLabel("Loading checks")
        case .failed(let message):
            StateView(
                title: "Couldn't load checks", systemImage: "exclamationmark.triangle", message: Text(message),
                action: .init(title: "Retry", identifier: "checksRetry") { Task { await model.load() } })
        case .loaded(let pulls) where pulls.isEmpty:
            // GitHub isn't connected for this project, or didn't answer in time.
            List {
                Section {
                    Text("Checks aren't available for this pull request. GitHub may not be connected to this project.")
                        .foregroundStyle(Color.aven.foregroundSoft)
                    openOnGitHub(model.pullRequest.url)
                } header: {
                    Text("#\(model.pullRequest.number)")
                }
                .listRowBackground(Color.aven.card)
            }
        case .loaded(let pulls):
            List {
                ForEach(pulls) { pull in
                    section(pull)
                }
            }
        }
    }

    private func section(_ pull: PullRequestChecks) -> some View {
        let summary = PullRequestChecksViewModel.summary(pull)
        return Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(pull.title)
                    .font(Font.aven.body.weight(.semibold))
                    .foregroundStyle(Color.aven.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                Label(pull.state.label, systemImage: pull.state.symbolName)
                    .labelStyle(CompactLabelStyle())
                    .font(Font.aven.caption)
                    .foregroundStyle(Color.aven.mutedForeground)
            }
            .accessibilityElement(children: .combine)

            Label(summary, systemImage: pull.checksState.symbolName)
                .foregroundStyle(pull.checksState.tint)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary)
                .accessibilityIdentifier("checksState.\(pull.number)")

            ForEach(pull.failing, id: \.self) { name in
                Label(name, systemImage: "xmark")
                    .font(Font.aven.code)
                    .foregroundStyle(Color.aven.foregroundSoft)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(name), failing")
            }

            openOnGitHub(pull.url)
        } header: {
            Text("#\(pull.number)").font(Font.aven.metaMedium)
        }
        .listRowBackground(Color.aven.card)
    }

    private func openOnGitHub(_ url: URL) -> some View {
        Link(destination: url) {
            Label("Open on GitHub", systemImage: "arrow.up.right.square")
        }
        .accessibilityIdentifier("openOnGitHub")
    }
}

extension PullRequestChecks.ChecksState {
    var symbolName: String {
        switch self {
        case .passing: "checkmark.circle.fill"
        case .failing: "xmark.circle.fill"
        case .pending: "clock"
        case .none: "minus.circle"
        }
    }

    var tint: Color {
        switch self {
        case .passing: Color.aven.success
        case .failing: Color.aven.destructive
        case .pending: Color.aven.warning
        case .none: Color.aven.mutedForeground
        }
    }
}

#if DEBUG
private enum PreviewPullRequest {
    static let draft = PullRequestRef(
        number: 31, url: URL(string: "https://github.com/anvia-hq/aven-agents/pull/31") ?? URL(filePath: "/"), state: .draft)
    static let merged = PullRequestRef(
        number: 24, url: URL(string: "https://github.com/anvia-hq/aven-landing-page/pull/24") ?? URL(filePath: "/"), state: .merged)
}

#Preview("Failing checks") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            PullRequestChecksView(
                model: PullRequestChecksViewModel(
                    pullRequest: PreviewPullRequest.draft, sessionId: MockFixtures.SessionID.rateLimiter,
                    service: PreviewData.service()))
        }
        .previewChrome()
}

#Preview("Passed") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            PullRequestChecksView(
                model: PullRequestChecksViewModel(
                    pullRequest: PreviewPullRequest.merged,
                    sessionId: MockFixtures.SessionID.landingCopy, service: PreviewData.service()))
        }
        .previewChrome()
}
#endif
