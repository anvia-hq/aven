import AvenKit
import SwiftUI

enum ProjectViewFilter: String, CaseIterable, Identifiable {
    case all
    case mine
    case working

    var id: String { rawValue }
}

private enum ProjectShelf: String, CaseIterable {
    case open
    case archived
}

enum ProjectRoute: Hashable {
    case project(Project)
    case thread(String)
}

struct ProjectsView: View {
    @Environment(AppModel.self) private var model
    @Binding var viewFilter: ProjectViewFilter
    @Binding var path: [ProjectRoute]
    var onOpenSidebar: () -> Void

    @State private var query = ""
    @State private var selectedRunnerId: String?
    @State private var shelf: ProjectShelf = .open
    @State private var newThreadProject: Project?

    private var openThreadCount: Int {
        model.threads.filter { !$0.isArchived }.count
    }

    private var archivedThreadCount: Int {
        model.threads.filter(\.isArchived).count
    }

    private var runningProjectIds: Set<String> {
        Set(model.threads.filter { !$0.isArchived && $0.running }.map(\.projectId))
    }

    private var filteredProjects: [Project] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let myId = model.session?.user.id
        return model.projects.filter { project in
            switch viewFilter {
            case .all:
                break
            case .mine:
                if project.createdBy != myId { return false }
            case .working:
                if !runningProjectIds.contains(project.id) { return false }
            }
            if let selectedRunnerId, project.runtimeId != selectedRunnerId {
                return false
            }
            guard !trimmed.isEmpty else { return true }
            return project.name.localizedCaseInsensitiveContains(trimmed)
                || (project.repoFullName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    private var entries: [(project: Project, threads: [ThreadSummary], working: Bool)] {
        let mapped = filteredProjects.map { project -> (project: Project, threads: [ThreadSummary], working: Bool) in
            let projectThreads = model.threads
                .filter { thread in
                    thread.projectId == project.id
                        && (shelf == .archived ? thread.isArchived : !thread.isArchived)
                }
                .sorted { lhs, rhs in
                    if lhs.running != rhs.running { return lhs.running }
                    return lhs.updatedAt > rhs.updatedAt
                }
            let working = projectThreads.contains(where: \.running)
            return (project, projectThreads, working)
        }
        .filter { shelf == .open || !$0.threads.isEmpty }

        return mapped.sorted { lhs, rhs in
            if lhs.working != rhs.working { return lhs.working }
            let lhsDate = lhs.threads.first?.updatedAt ?? ""
            let rhsDate = rhs.threads.first?.updatedAt ?? ""
            if lhsDate != rhsDate { return lhsDate > rhsDate }
            return lhs.project.name.localizedCaseInsensitiveCompare(rhs.project.name) == .orderedAscending
        }
    }

    private var hasActiveFilters: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedRunnerId != nil
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !model.projects.isEmpty {
                    Section {
                        Picker("Threads", selection: $shelf) {
                            Text("Open (\(openThreadCount))").tag(ProjectShelf.open)
                            Text("Archived (\(archivedThreadCount))").tag(ProjectShelf.archived)
                        }
                        .pickerStyle(.segmented)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }

                ForEach(entries, id: \.project.id) { entry in
                    projectSection(for: entry)
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if model.projects.isEmpty {
                    ContentUnavailableView(
                        "No projects yet",
                        systemImage: "folder",
                        description: Text("Add a folder or repository from the web app.")
                    )
                } else if filteredProjects.isEmpty {
                    if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && selectedRunnerId == nil {
                        ContentUnavailableView.search(text: query)
                    } else {
                        ContentUnavailableView {
                            Label("No projects match these filters", systemImage: "magnifyingglass")
                        } description: {
                            Text("Try another search term or runner filter.")
                        } actions: {
                            if hasActiveFilters {
                                Button("Clear filters") {
                                    query = ""
                                    selectedRunnerId = nil
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                } else if entries.isEmpty {
                    ContentUnavailableView(
                        "No archived threads",
                        systemImage: "archivebox",
                        description: Text("Archived threads across your projects will appear here.")
                    )
                }
            }
            .searchable(text: $query, prompt: "Search projects")
            .refreshable { await model.refresh() }
            .navigationTitle("Projects")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onOpenSidebar) {
                        Image(systemName: "sidebar.left")
                    }
                    .accessibilityLabel("Open sidebar")
                    .accessibilityIdentifier("sidebarToggle")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if model.runtimes.count > 1 {
                        Menu {
                            Picker("Runner", selection: $selectedRunnerId) {
                                Text("All runners").tag(String?.none)
                                ForEach(model.runtimes) { runtime in
                                    Text(runtime.name).tag(Optional(runtime.id))
                                }
                            }
                        } label: {
                            Image(
                                systemName: selectedRunnerId == nil
                                    ? "line.3.horizontal.decrease.circle"
                                    : "line.3.horizontal.decrease.circle.fill"
                            )
                        }
                        .accessibilityLabel("Filter by runner")
                    }

                    if let defaultProject = entries.first?.project ?? model.projects.first {
                        Button {
                            newThreadProject = defaultProject
                        } label: {
                            Image(systemName: "square.and.pencil")
                        }
                        .accessibilityLabel("New thread")
                    }
                }
            }
            .navigationDestination(for: ProjectRoute.self) { route in
                switch route {
                case .project(let project):
                    ProjectDetailView(
                        project: project,
                        onNewThread: { newThreadProject = project }
                    )
                case .thread(let threadId):
                    if let client = model.client {
                        ThreadView(threadId: threadId, client: client)
                    }
                }
            }
            .sheet(item: $newThreadProject) { project in
                NewThreadSheet(initialProjectId: project.id) { created in
                    path.append(.thread(created.id))
                }
            }
        }
    }

    @ViewBuilder
    private func projectSection(for entry: (project: Project, threads: [ThreadSummary], working: Bool)) -> some View {
        let runtime = model.runtime(for: entry.project.runtimeId)
        let limit = shelf == .archived ? 50 : 4

        Section {
            NavigationLink(value: ProjectRoute.project(entry.project)) {
                HStack(spacing: 12) {
                    ProjectOrbView(projectId: entry.project.id, working: entry.working)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.project.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        ProjectMetadataLine(project: entry.project, runtime: runtime)
                    }
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button {
                    newThreadProject = entry.project
                } label: {
                    Label("New thread", systemImage: "square.and.pencil")
                }
                .tint(.accentColor)
            }
            .contextMenu {
                Button {
                    newThreadProject = entry.project
                } label: {
                    Label("New thread", systemImage: "square.and.pencil")
                }

                Button {
                    path.append(.project(entry.project))
                } label: {
                    Label("Open project", systemImage: "folder")
                }
            }

            if entry.threads.isEmpty {
                Text("No threads yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(entry.threads.prefix(limit)) { thread in
                    NavigationLink(value: ProjectRoute.thread(thread.id)) {
                        ProjectThreadRow(thread: thread)
                    }
                }

                if entry.threads.count > limit {
                    NavigationLink(value: ProjectRoute.project(entry.project)) {
                        Text("\(entry.threads.count - limit) more")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

private struct ProjectMetadataLine: View {
    let project: Project
    let runtime: Runtime?

    private var placeShort: String? {
        if let repo = project.repoFullName, !repo.isEmpty {
            return repo
        }
        if let dir = project.directory, !dir.isEmpty {
            return dir.split(separator: "/").last.map(String.init)
        }
        return nil
    }

    var body: some View {
        HStack(spacing: 5) {
            if let runtime {
                Circle()
                    .fill(runtime.online ? Color.green : Color(.tertiaryLabel))
                    .frame(width: 6, height: 6)
                Text(runtime.name)
                    .lineLimit(1)
            } else {
                Text("Any computer")
                    .lineLimit(1)
            }

            if let placeShort {
                Text("·")
                Text(placeShort)
                    .lineLimit(1)
            }

            if let branch = project.defaultBranch, !branch.isEmpty {
                Text(branch)
                    .font(.caption2.monospaced())
                    .lineLimit(1)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

private struct ProjectThreadRow: View {
    let thread: ThreadSummary

    var body: some View {
        HStack(spacing: 10) {
            if thread.running {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "bubble.left")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Text(thread.title)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(thread.running ? "Working" : shortTimeAgo(thread.updatedAt))
                .font(.caption.monospacedDigit())
                .foregroundStyle(thread.running ? Color.green : Color.secondary)
        }
    }
}

private enum ProjectDateFormatting {
    static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    static let standard = ISO8601DateFormatter()
}

private func shortTimeAgo(_ iso: String) -> String {
    let date = ProjectDateFormatting.fractional.date(from: iso)
        ?? ProjectDateFormatting.standard.date(from: iso)
    guard let date else { return "" }
    let seconds = max(0, Int(Date().timeIntervalSince(date)))
    if seconds < 60 { return "now" }
    let minutes = seconds / 60
    if minutes < 60 { return "\(minutes)m" }
    let hours = minutes / 60
    if hours < 24 { return "\(hours)h" }
    let days = hours / 24
    return "\(days)d"
}

struct ProjectOrbView: View {
    let projectId: String
    let working: Bool
    var size: CGFloat = 36
    var cornerRadius: CGFloat = 10

    var body: some View {
        MarkTileView(
            projectId: projectId,
            isBox: false,
            working: working,
            size: size
        )
    }
}

private struct ProjectDetailView: View {
    @Environment(AppModel.self) private var model
    let project: Project
    var onNewThread: () -> Void

    private var projectThreads: [ThreadSummary] {
        model.threads.filter { $0.projectId == project.id && !$0.isArchived }
    }

    var body: some View {
        List {
            if let runtime = model.runtime(for: project.runtimeId) {
                Section("Computer") {
                    HStack {
                        Circle()
                            .fill(runtime.online ? Color.green : Color(.tertiaryLabel))
                            .frame(width: 8, height: 8)
                        Text(runtime.name)
                        Spacer()
                        Text(runtime.online ? "Online" : "Offline")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if (project.repoFullName?.isEmpty == false) || (project.defaultBranch?.isEmpty == false) {
                Section("Repository") {
                    if let repo = project.repoFullName, !repo.isEmpty {
                        LabeledContent("Repo", value: repo)
                    }
                    if let branch = project.defaultBranch, !branch.isEmpty {
                        LabeledContent("Branch", value: branch)
                    }
                }
            }

            Section("Threads") {
                if projectThreads.isEmpty {
                    Text("No open threads in this project.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(projectThreads) { thread in
                        NavigationLink(value: ProjectRoute.thread(thread.id)) {
                            ProjectThreadRow(thread: thread)
                        }
                    }
                }
            }
        }
        .refreshable { await model.refresh() }
        .navigationTitle(project.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onNewThread) {
                    Image(systemName: "square.and.pencil")
                }
                .accessibilityLabel("New thread in \(project.name)")
            }
        }
    }
}

struct CockpitView: View {
    var onOpenSidebar: () -> Void
    @State private var tab = "Inbox"
    private let tabs = ["Inbox", "Tasks", "Notes", "Tags"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Cockpit", selection: $tab) {
                    ForEach(tabs, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                ContentUnavailableView(
                    tab,
                    image: iconFor(tab),
                    description: Text("Native Cockpit \(tab.lowercased()) sync is coming in Phase 3.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Cockpit")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onOpenSidebar) {
                        Image("myna-panel-left")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                    }
                    .accessibilityLabel("Open sidebar")
                    .accessibilityIdentifier("sidebarToggle")
                }
            }
        }
    }

    private func iconFor(_ tab: String) -> String {
        switch tab {
        case "Inbox": return "myna-inbox"
        case "Tasks": return "myna-list-check"
        case "Notes": return "myna-file-text"
        default: return "myna-tag"
        }
    }
}

struct GitCenterView: View {
    var onOpenSidebar: () -> Void

    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Git Center",
                image: "myna-git-branch",
                description: Text("Branches, commit graph, and pull requests are coming in Phase 4.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Git Center")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onOpenSidebar) {
                        Image("myna-panel-left")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 20, height: 20)
                    }
                    .accessibilityLabel("Open sidebar")
                    .accessibilityIdentifier("sidebarToggle")
                }
            }
        }
    }
}
