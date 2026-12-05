import AvenKit
import SwiftUI

struct ThreadListView: View {
    @Environment(AppModel.self) private var model
    @Binding var path: [String]
    var onOpenSidebar: () -> Void
    var onNewThread: () -> Void

    @State private var query = ""
    @State private var showArchived = false
    @State private var renamingThread: ThreadSummary?
    @State private var renameDraft = ""
    @State private var openSwipeThreadId: String?

    private var filtered: [ThreadSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return model.threads }
        return model.threads.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || model.projectName($0.projectId).localizedCaseInsensitiveContains(trimmed)
        }
    }

    private var viewerId: String? { model.session?.user.id }

    private var pinned: [ThreadSummary] {
        filtered.filter { !$0.isArchived && $0.isPinned }
    }

    private var openOwn: [ThreadSummary] {
        filtered.filter { thread in
            !thread.isArchived && !thread.isPinned && !isSharedByTeammate(thread)
        }
    }

    private var openShared: [ThreadSummary] {
        filtered.filter { thread in
            !thread.isArchived && !thread.isPinned && isSharedByTeammate(thread)
        }
    }

    private var archived: [ThreadSummary] {
        filtered.filter(\.isArchived)
    }

    private func isSharedByTeammate(_ thread: ThreadSummary) -> Bool {
        guard thread.isShared, let viewerId, let creator = thread.createdBy else { return false }
        return creator != viewerId
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20) {
                    if !pinned.isEmpty {
                        threadSection(title: "Pinned", threads: pinned)
                    }

                    if !openOwn.isEmpty {
                        threadSection(
                            title: pinned.isEmpty && openShared.isEmpty ? nil : "Recent",
                            threads: openOwn
                        )
                    }

                    if !openShared.isEmpty {
                        threadSection(title: "Shared with workspace", threads: openShared)
                    }

                    if !archived.isEmpty {
                        archivedSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 20)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .animation(.spring(response: 0.34, dampingFraction: 0.86), value: model.threads)
            .overlay {
                if model.threads.isEmpty {
                    ContentUnavailableView(
                        "No threads yet",
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text("Tap the compose button to start a new thread.")
                    )
                } else if filtered.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, prompt: "Search threads")
            .refreshable { await model.refresh() }
            .navigationTitle("Threads")
            .navigationDestination(for: String.self) { threadId in
                if let client = model.client {
                    ThreadView(threadId: threadId, client: client)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onOpenSidebar) {
                        Image(systemName: "sidebar.left")
                    }
                    .accessibilityLabel("Open sidebar")
                    .accessibilityIdentifier("sidebarToggle")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onNewThread) {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("New thread")
                    .accessibilityIdentifier("newThreadButton")
                }
            }
            .alert("Rename thread", isPresented: Binding(
                get: { renamingThread != nil },
                set: { if !$0 { renamingThread = nil } }
            )) {
                TextField("Title", text: $renameDraft)
                Button("Save") {
                    if let target = renamingThread {
                        let newTitle = renameDraft
                        renamingThread = nil
                        Task { await model.renameThread(target, title: newTitle) }
                    }
                }
                Button("Cancel", role: .cancel) { renamingThread = nil }
            }
        }
    }

    @ViewBuilder
    private func threadSection(title: String?, threads: [ThreadSummary]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
            }

            VStack(spacing: 0) {
                ForEach(Array(threads.enumerated()), id: \.element.id) { index, thread in
                    if index > 0 {
                        Divider()
                            .padding(.leading, 52)
                    }
                    threadRow(thread)
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var archivedSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.snappy(duration: 0.24)) {
                    showArchived.toggle()
                }
            } label: {
                HStack {
                    Text("Archived")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(archived.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(.tertiaryLabel))
                        .rotationEffect(.degrees(showArchived ? 90 : 0))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(Color(.secondarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(.plain)

            if showArchived {
                threadSection(title: nil, threads: archived)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func threadRow(_ thread: ThreadSummary) -> some View {
        let runtime = model.runtime(for: thread.runtimeId)
        let isBox = !(runtime?.isSandbox ?? true)

        return SwipeableThreadRow(
            threadId: thread.id,
            openSwipeThreadId: $openSwipeThreadId,
            leadingAction: thread.isArchived ? nil : SwipeActionConfig(
                title: thread.isPinned ? "Unpin" : "Pin",
                systemImage: thread.isPinned ? "pin.slash" : "pin",
                color: .orange,
                action: { Task { await model.togglePin(thread) } }
            ),
            trailingAction: SwipeActionConfig(
                title: thread.isArchived ? "Restore" : "Archive",
                systemImage: thread.isArchived ? "arrow.uturn.backward" : "archivebox",
                color: thread.isArchived ? .green : .red,
                action: { Task { await model.setArchived(thread, archived: !thread.isArchived) } }
            ),
            onTap: {
                path.append(thread.id)
            }
        ) {
            HStack(spacing: 12) {
                MarkTileView(
                    projectId: thread.projectId,
                    isBox: isBox,
                    working: thread.running,
                    size: 24
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(thread.title)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        let project = model.projectName(thread.projectId)
                        if !project.isEmpty {
                            Text(project)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if isSharedByTeammate(thread), let author = thread.createdByName {
                            Text("· \(author)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                Spacer(minLength: 4)
                if thread.running {
                    ProgressView()
                        .controlSize(.small)
                } else if thread.awaitingAnswer {
                    Label("Needs answer", systemImage: "questionmark.circle.fill")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                        .labelStyle(.titleAndIcon)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(.tertiaryLabel))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground))
            .contentShape(Rectangle())
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contextMenu {
                if !thread.isArchived {
                    Button {
                        Task { await model.togglePin(thread) }
                    } label: {
                        Label(
                            thread.isPinned ? "Unpin" : "Pin",
                            systemImage: thread.isPinned ? "pin.slash" : "pin"
                        )
                    }
                    Button {
                        renameDraft = thread.title
                        renamingThread = thread
                    } label: {
                        Label("Rename", systemImage: "pencil")
                    }
                }
                Button(role: thread.isArchived ? nil : .destructive) {
                    Task { await model.setArchived(thread, archived: !thread.isArchived) }
                } label: {
                    Label(
                        thread.isArchived ? "Restore" : "Archive",
                        systemImage: thread.isArchived ? "arrow.uturn.backward" : "archivebox"
                    )
                }
            }
        }
    }
}

private struct SwipeActionConfig {
    let title: String
    let systemImage: String
    let color: Color
    let action: () -> Void
}

private struct SwipeableThreadRow<Content: View>: View {
    let threadId: String
    @Binding var openSwipeThreadId: String?
    let leadingAction: SwipeActionConfig?
    let trailingAction: SwipeActionConfig
    let onTap: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var dragOffset: CGFloat = 0
    @State private var settledOffset: CGFloat = 0
    @State private var isDragging = false

    private let revealWidth: CGFloat = 82
    private let fullSwipeThreshold: CGFloat = 170

    private var offset: CGFloat {
        settledOffset + dragOffset
    }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                if let leadingAction, offset > 0 {
                    actionButton(leadingAction, width: max(revealWidth, offset)) {
                        closeAndRun(leadingAction.action)
                    }
                }
                Spacer(minLength: 0)
                if offset < 0 {
                    actionButton(trailingAction, width: max(revealWidth, -offset)) {
                        closeAndRun(trailingAction.action)
                    }
                }
            }

            content()
                .offset(x: offset)
                .onTapGesture {
                    guard !isDragging else { return }
                    if settledOffset != 0 {
                        withAnimation(.snappy(duration: 0.22)) {
                            settledOffset = 0
                            openSwipeThreadId = nil
                        }
                    } else {
                        onTap()
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 16, coordinateSpace: .local)
                        .onChanged { value in
                            let tx = value.translation.width
                            let ty = value.translation.height
                            guard abs(tx) > abs(ty) * 1.2 || settledOffset != 0 else { return }

                            isDragging = true
                            if openSwipeThreadId != threadId {
                                openSwipeThreadId = threadId
                            }

                            var next = settledOffset + tx
                            if leadingAction == nil, next > 0 { next = 0 }
                            dragOffset = next - settledOffset
                        }
                        .onEnded { value in
                            let tx = value.translation.width
                            let ty = value.translation.height
                            guard abs(tx) > abs(ty) * 1.2 || settledOffset != 0 else {
                                dragOffset = 0
                                isDragging = false
                                return
                            }

                            let total = settledOffset + tx
                            withAnimation(.snappy(duration: 0.24)) {
                                dragOffset = 0
                                if let leadingAction, total >= fullSwipeThreshold {
                                    settledOffset = 0
                                    openSwipeThreadId = nil
                                    leadingAction.action()
                                } else if total <= -fullSwipeThreshold {
                                    settledOffset = 0
                                    openSwipeThreadId = nil
                                    trailingAction.action()
                                } else if let _ = leadingAction, total >= revealWidth * 0.55 {
                                    settledOffset = revealWidth
                                    openSwipeThreadId = threadId
                                } else if total <= -revealWidth * 0.55 {
                                    settledOffset = -revealWidth
                                    openSwipeThreadId = threadId
                                } else {
                                    settledOffset = 0
                                    if openSwipeThreadId == threadId {
                                        openSwipeThreadId = nil
                                    }
                                }
                            }
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(50))
                                isDragging = false
                            }
                        }
                )
        }
        .clipped()
        .onChange(of: openSwipeThreadId) {
            if openSwipeThreadId != threadId, settledOffset != 0 {
                withAnimation(.snappy(duration: 0.22)) {
                    settledOffset = 0
                    dragOffset = 0
                }
            }
        }
    }

    private func actionButton(_ config: SwipeActionConfig, width: CGFloat, onTap: @escaping () -> Void) -> some View {
        Button(action: onTap) {
            VStack(spacing: 4) {
                Image(systemName: config.systemImage)
                    .font(.body.weight(.semibold))
                Text(config.title)
                    .font(.caption2.weight(.medium))
            }
            .foregroundStyle(.white)
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .background(config.color)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func closeAndRun(_ action: @escaping () -> Void) {
        withAnimation(.snappy(duration: 0.24)) {
            settledOffset = 0
            dragOffset = 0
            openSwipeThreadId = nil
            action()
        }
    }
}
