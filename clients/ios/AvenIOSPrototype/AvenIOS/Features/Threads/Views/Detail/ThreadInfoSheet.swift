import SwiftUI

/// The web Overview panel as a native sheet (PRD v0.2 F-15): model and effort, runner, project
/// and branch (tap to copy), context window, plan limits, token usage and background tasks.
/// Sections with nothing to show are left out. All read-only.
struct ThreadInfoSheet: View {
    let session: SessionSummary
    let thread: SessionThread
    let makeFilesModel: (ThreadFolder) -> ThreadFilesViewModel
    let makeFileViewerModel: (ThreadFileRoute) -> ThreadFileViewerModel

    @Environment(\.dismiss) private var dismiss
    @Environment(ServerProfilesViewModel.self) private var profiles: ServerProfilesViewModel?
    @State private var copiedBranch = false
    @State private var showsServerPicker = false

    var body: some View {
        NavigationStack {
            List {
                environment
                if profiles != nil {
                    Section("Server") {
                        Button {
                            showsServerPicker = true
                        } label: {
                            Label("Switch server", systemImage: "server.rack")
                                .frame(minHeight: AvenSpacing.minTapTarget)
                        }
                        .accessibilityIdentifier("threadInfo.serverPicker")
                    }
                    .listRowBackground(Color.aven.card)
                }
                if ThreadOverview.showsContext(thread.context) { context }
                if !thread.limits.isEmpty { limits }
                if ThreadOverview.showsUsage(thread.usage) { usage }
                if !thread.backgroundTasks.isEmpty { tasks }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.aven.background)
            .navigationTitle("Thread info")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ThreadFolder.self) { folder in
                ThreadFilesView(model: makeFilesModel(folder))
            }
            .navigationDestination(for: ThreadFileRoute.self) { file in
                ThreadFileViewer(
                    model: makeFileViewerModel(file),
                    onDone: { dismiss() }
                )
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showsServerPicker) {
            if let profiles {
                ServerPicker(model: profiles)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color.aven.background)
        .accessibilityIdentifier("threadInfoSheet")
    }

    // MARK: Sections

    private var environment: some View {
        Section("Environment") {
            if let model = ThreadOverview.modelText(model: session.modelName ?? thread.modelLabel, effort: session.reasoningEffort) {
                InfoRow(systemImage: "cpu") {
                    Text(model)
                }
                .accessibilityIdentifier("infoModel")
            }
            InfoRow(systemImage: "desktopcomputer") {
                Text(session.runnerName ?? thread.environment.hostName)
                Text(thread.environment.isHostOnline ? "· online" : "· offline")
                    .foregroundStyle(thread.environment.isHostOnline ? Color.aven.done : Color.aven.mutedForeground)
            }
            InfoRow(systemImage: "folder") {
                Text(thread.environment.projectName)
                if let repository = thread.environment.repository {
                    Text("· \(repository)").foregroundStyle(Color.aven.mutedForeground).lineLimit(1)
                }
            }
            if let branch = thread.environment.branch ?? session.branch {
                Button {
                    UIPasteboard.general.string = branch
                    copiedBranch = true
                } label: {
                    InfoRow(systemImage: "arrow.triangle.branch") {
                        CodeChip(text: branch)
                        Spacer(minLength: AvenSpacing.xs)
                        Label(copiedBranch ? "Copied" : "Copy", systemImage: copiedBranch ? "checkmark" : "doc.on.doc")
                            .labelStyle(CompactLabelStyle())
                            .font(Font.aven.caption)
                            .foregroundStyle(Color.aven.mutedForeground)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Branch \(branch)")
                .accessibilityValue(copiedBranch ? "Copied" : "")
                .accessibilityHint("Copies the branch name")
                .accessibilityIdentifier("infoBranch")
            }
            NavigationLink(value: ThreadFolder.root) {
                InfoRow(systemImage: "folder") { Text("Files") }
            }
            .accessibilityHint("Browses workspace folders")
            .accessibilityIdentifier("threadFilesLink")
        }
        .listRowBackground(Color.aven.card)
    }

    private var context: some View {
        Section("Context") {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("\(Self.percent(thread.context.fraction)) used")
                        .foregroundStyle(Color.aven.foreground)
                    Spacer()
                    Text("\(RunFormat.compact(thread.context.usedTokens)) / \(RunFormat.compact(thread.context.windowTokens))")
                        .font(Font.aven.meta)
                        .foregroundStyle(Color.aven.mutedForeground)
                }
                MeterBar(value: thread.context.fraction)
            }
            .font(Font.aven.body)
            .padding(.vertical, 4)
            .accessibilityElement(children: .combine)
        }
        .listRowBackground(Color.aven.card)
    }

    private var limits: some View {
        Section("Limits") {
            ForEach(thread.limits) { limit in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(limit.name).foregroundStyle(Color.aven.foreground)
                        Spacer()
                        Text("\(Self.percent(limit.used)) used").foregroundStyle(Color.aven.foregroundSoft)
                    }
                    MeterBar(value: limit.used, tint: limit.used >= 0.85 ? Color.aven.failed : Color.aven.foreground)
                    Text(limit.resetsIn)
                        .font(Font.aven.meta)
                        .foregroundStyle(Color.aven.mutedForeground)
                }
                .font(Font.aven.body)
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
        }
        .listRowBackground(Color.aven.card)
    }

    private var usage: some View {
        let usage = thread.usage
        let rows = [
            UsageRow(name: "Input", value: usage.input, color: Color.aven.usageInput),
            UsageRow(name: "Output", value: usage.output, color: Color.aven.usageOutput),
            UsageRow(name: "Cache read", value: usage.cacheRead, color: Color.aven.usageCacheRead),
            UsageRow(name: "Cache write", value: usage.cacheWrite, color: Color.aven.usageCacheWrite),
            UsageRow(name: "Uncached", value: usage.uncached, color: Color.aven.usageUncached),
        ]
        return Section {
            StackedUsageBar(segments: rows.map { .init(id: $0.name, value: Double($0.value), color: $0.color) })
                .padding(.vertical, 6)
            ForEach(rows, id: \.name) { row in
                HStack(spacing: AvenSpacing.xs) {
                    Circle().fill(row.color).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(row.name).foregroundStyle(Color.aven.foregroundSoft)
                    Spacer()
                    Text(RunFormat.compact(row.value))
                        .font(Font.aven.meta)
                        .foregroundStyle(Color.aven.foreground)
                }
                .font(Font.aven.body)
                .accessibilityElement(children: .combine)
            }
            HStack {
                Text("Cache hit rate").foregroundStyle(Color.aven.foregroundSoft)
                Spacer()
                Text(String(format: "%.1f%%", usage.cacheHitRate * 100))
                    .font(Font.aven.meta)
                    .foregroundStyle(Color.aven.foreground)
            }
            .font(Font.aven.body)
            .accessibilityElement(children: .combine)
        } header: {
            Text("Usage")
        } footer: {
            Text("Across all model calls in this thread.")
        }
        .listRowBackground(Color.aven.card)
    }

    private var tasks: some View {
        Section {
            ForEach(thread.backgroundTasks) { task in
                HStack(alignment: .firstTextBaseline, spacing: AvenSpacing.xs) {
                    Image(systemName: task.isRunning ? "circle.fill" : "exclamationmark.circle")
                        .font(.caption2)
                        .foregroundStyle(task.isRunning ? Color.aven.done : Color.aven.failed)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.command)
                            .font(Font.aven.code)
                            .foregroundStyle(Color.aven.foreground)
                            .lineLimit(1)
                        Text(task.statusText)
                            .font(Font.aven.caption)
                            .foregroundStyle(Color.aven.mutedForeground)
                    }
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Background tasks")
        } footer: {
            Text("Tasks run on the thread's runner. Stop them from the web.")
        }
        .listRowBackground(Color.aven.card)
    }

    private static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded()))%"
    }
}

private struct UsageRow {
    let name: String
    let value: Int
    let color: Color
}

private struct InfoRow<Content: View>: View {
    let systemImage: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: AvenSpacing.xs) {
            Image(systemName: systemImage)
                .font(.footnote)
                .foregroundStyle(Color.aven.mutedForeground)
                .frame(width: 20)
                .accessibilityHidden(true)
            content
        }
        .font(Font.aven.body)
        .foregroundStyle(Color.aven.foreground)
        .accessibilityElement(children: .combine)
    }
}

private extension BackgroundTask {
    var isRunning: Bool {
        if case .running = state { return true }
        return false
    }

    var statusText: String {
        switch state {
        case .running: detail
        case .exited(let code): "Exited with code \(code) · \(detail)"
        case .stopped: "Stopped · \(detail)"
        }
    }
}

#if DEBUG
@MainActor private func threadInfoPreview(session: SessionSummary, thread: SessionThread) -> ThreadInfoSheet {
    let model = ThreadDetailViewModel(session: session, service: PreviewData.service())
    return ThreadInfoSheet(
        session: session, thread: thread,
        makeFilesModel: model.makeFilesModel, makeFileViewerModel: model.makeFileViewerModel)
}

#Preview("Thread info") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            threadInfoPreview(session: PreviewData.running, thread: PreviewData.thread(for: PreviewData.running))
        }
        .previewChrome()
}

#Preview("Thread info, nothing counted yet") {
    var thread = PreviewData.thread(for: PreviewData.notStarted)
    thread.limits = []
    thread.backgroundTasks = []
    thread.usage = TokenUsage(input: 0, output: 0, cacheRead: 0, cacheWrite: 0, uncached: 0)
    thread.context = ContextUsage(usedTokens: 0, windowTokens: 0)
    return Color.clear
        .sheet(isPresented: .constant(true)) {
            threadInfoPreview(session: PreviewData.notStarted, thread: thread)
        }
        .previewChrome()
}

#Preview("Thread info, AX3") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            threadInfoPreview(session: PreviewData.running, thread: PreviewData.thread(for: PreviewData.running))
        }
        .previewChrome()
        .dynamicTypeSize(.accessibility3)
}
#endif
