import SwiftUI

/// The thread's changes (PRD v0.2 F-30): Turn, All or Unshipped, the totals, and each file with
/// what happened to it and its +/− counts. Unshipped also shows Ship readiness.
struct DiffSummaryView: View {
    @State private var model: DiffSummaryViewModel
    @State private var confirmation: ShipDestination?
    @State private var confirmsShip = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(model: DiffSummaryViewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Changes", selection: $model.scope) {
                    ForEach(DiffScope.allCases) { scope in
                        Text(scope.label).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(model.isSubmittingShip || model.isRefreshingShip)
                .padding(.horizontal, AvenSpacing.screenInset)
                .padding(.vertical, AvenSpacing.xs)
                .accessibilityIdentifier("diffScope")

                Group {
                    if model.showsShip { unshippedContent } else { content }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color.aven.background)
            .navigationTitle("Changes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .disabled(model.isSubmittingShip)
                }
            }
            .navigationDestination(for: DiffFile.self) { file in
                FileDiffView(file: file)
            }
            .task(id: model.loadKey) { await model.load() }
            .alert("Ship changes?", isPresented: $confirmsShip, presenting: confirmation) { target in
                ForEach(target.modes, id: \.self) { mode in
                    Button(mode.title) { Task { await model.submitShip(mode, to: target) } }
                }
                Button("Cancel", role: .cancel) {}
            } message: { target in
                let location = "Repository: \(target.repository)\nBranch: \(target.branch)"
                Text(location + "\n\nAven will commit and push these changes for the pull request action you choose.")
            }
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationBackground(Color.aven.background)
        .interactiveDismissDisabled(model.isSubmittingShip)
        .accessibilityIdentifier("diffSummary")
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ProgressView().accessibilityLabel("Loading changes")
        case .unavailable:
            StateView(
                title: "Changes aren't available",
                systemImage: "externaldrive.badge.xmark",
                message: Text("The runner that holds this thread's workspace is offline.")
            )
        case .failed(let message):
            StateView(
                title: "Couldn't load changes",
                systemImage: "exclamationmark.triangle",
                message: Text(message),
                action: .init(title: "Retry", identifier: "diffRetry") { Task { await model.load() } }
            )
        case .loaded(let diff) where diff.files.isEmpty:
            StateView(
                title: "No changes", systemImage: "checkmark.circle",
                message: Text(DiffSummaryViewModel.emptyMessage(for: model.scope))
            )
            .accessibilityIdentifier("diffEmpty")
        case .loaded(let diff):
            files(diff)
        }
    }

    private var unshippedContent: some View {
        List {
            Section {
                ShipReadinessView(
                    state: model.shipStatus, destination: model.shipDestination,
                    submission: model.submission, refreshing: model.isRefreshingShip,
                    onReview: { destination in
                        confirmation = destination
                        confirmsShip = true
                    },
                    onRefresh: { Task { await model.refreshShip() } }
                )
            }
            .listRowBackground(Color.aven.card)

            if case .loaded(let diff) = model.state, !diff.files.isEmpty {
                fileSection(diff)
            } else if model.shipStatus != .noChanges {
                content
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    private func files(_ diff: ThreadDiff) -> some View {
        List { fileSection(diff) }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
    }

    private func fileSection(_ diff: ThreadDiff) -> some View {
        Section {
            ForEach(diff.files) { file in
                NavigationLink(value: file) {
                    DiffFileRow(file: file)
                }
                .accessibilityHint("Shows the file's changes")
            }
        } header: {
            Text(DiffSummaryViewModel.totals(diff))
                .font(Font.aven.metaMedium)
                .foregroundStyle(Color.aven.foregroundSoft)
                .textCase(nil)
                .accessibilityIdentifier("diffTotals")
        } footer: {
            if diff.truncated {
                Text("This diff is very large; only part of it is shown. See all of it on the web.")
            }
        }
        .listRowBackground(Color.aven.card)
    }
}

/// One changed file: what happened to it, its name and folder, and +/−.
struct DiffFileRow: View {
    let file: DiffFile

    private var name: String { (file.path as NSString).lastPathComponent }
    private var folder: String { (file.path as NSString).deletingLastPathComponent }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AvenSpacing.xs) {
            Image(systemName: file.symbolName)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(file.tint)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(Font.aven.code)
                    .foregroundStyle(Color.aven.foreground)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if file.status == .renamed, let old = file.oldPath {
                    Text("from \(old)")
                        .font(Font.aven.meta)
                        .foregroundStyle(Color.aven.mutedForeground)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else if !folder.isEmpty {
                    Text(folder)
                        .font(Font.aven.meta)
                        .foregroundStyle(Color.aven.mutedForeground)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }
            Spacer(minLength: AvenSpacing.xs)
            if file.binary {
                Text("binary").font(Font.aven.meta).foregroundStyle(Color.aven.mutedForeground)
            } else {
                HStack(spacing: 6) {
                    Text("+\(file.additions)").foregroundStyle(Color.aven.success)
                    Text("−\(file.deletions)").foregroundStyle(Color.aven.destructive)
                }
                .font(Font.aven.metaMedium)
                .monospacedDigit()
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenText)
        .accessibilityIdentifier("diffFile.\(file.path)")
    }

    private var spokenText: String {
        var parts = [name]
        if !folder.isEmpty { parts.append("in \(folder)") }
        parts.append(file.status.spoken)
        if file.binary {
            parts.append("binary file")
        } else {
            parts.append("\(file.additions) added, \(file.deletions) removed")
        }
        return parts.joined(separator: ", ")
    }
}

extension DiffFile {
    var symbolName: String {
        switch status {
        case .added: "plus.square"
        case .deleted: "minus.square"
        case .renamed: "arrow.right.square"
        case .modified: "pencil"
        }
    }

    var tint: Color {
        switch status {
        case .added: Color.aven.success
        case .deleted: Color.aven.destructive
        case .renamed: Color.aven.info
        case .modified: Color.aven.mutedForeground
        }
    }
}

extension DiffFile.Status {
    var spoken: String {
        switch self {
        case .added: "added"
        case .deleted: "deleted"
        case .renamed: "renamed"
        case .modified: "changed"
        }
    }
}

#if DEBUG
#Preview("Changes") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            DiffSummaryView(
                model: DiffSummaryViewModel(sessionId: MockFixtures.SessionID.rateLimiter, service: PreviewData.service()))
        }
        .previewChrome()
}

#Preview("No changes") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            DiffSummaryView(model: DiffSummaryViewModel(sessionId: MockFixtures.SessionID.changelog, service: PreviewData.service()))
        }
        .previewChrome()
}

#Preview("Runner away") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            DiffSummaryView(
                model: DiffSummaryViewModel(sessionId: MockFixtures.SessionID.stagingDeploy, service: PreviewData.service()))
        }
        .previewChrome()
}

#Preview("Rows, AX3") {
    List {
        ForEach(PatchParser.files(in: MockDiffs.patch(for: MockFixtures.SessionID.rateLimiter, scope: .all))) { file in
            DiffFileRow(file: file)
        }
    }
    .previewChrome()
    .dynamicTypeSize(.accessibility3)
}
#endif
