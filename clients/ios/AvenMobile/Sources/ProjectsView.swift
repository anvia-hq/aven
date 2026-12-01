import AvenKit
import SwiftUI

private enum ProjectShelf: String, CaseIterable {
    case open
    case archived
}

private enum ProjectRoute: Hashable {
    case project(Project)
    case thread(String)
}

struct ProjectsView: View {
    @Environment(AppModel.self) private var model
    var onOpenSidebar: () -> Void

    @State private var query = ""
    @State private var selectedRunnerId: String?
    @State private var shelf: ProjectShelf = .open
    @State private var navPath: [ProjectRoute] = []
    @State private var newThreadProject: Project?

    private var openThreadCount: Int {
        model.threads.filter { !$0.isArchived }.count
    }

    private var archivedThreadCount: Int {
        model.threads.filter(\.isArchived).count
    }

    private var filteredProjects: [Project] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.projects.filter { project in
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
        NavigationStack(path: $navPath) {
            ZStack {
                Theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        searchField
                        filterRow

                        if model.projects.isEmpty {
                            emptyState(
                                icon: "myna-folder",
                                title: "No projects yet",
                                description: "Add a folder or repository from the web app."
                            )
                        } else if filteredProjects.isEmpty {
                            emptyState(
                                icon: "myna-search",
                                title: "No projects match these filters",
                                description: "Try another search term or runner filter.",
                                showClearFilters: hasActiveFilters
                            )
                        } else if entries.isEmpty {
                            emptyState(
                                icon: "myna-archive",
                                title: "No archived threads",
                                description: "Archived threads across your projects will appear here."
                            )
                        } else {
                            LazyVStack(spacing: 12) {
                                ForEach(entries, id: \.project.id) { entry in
                                    ProjectTimelineCard(
                                        project: entry.project,
                                        runtime: model.runtime(for: entry.project.runtimeId),
                                        threads: entry.threads,
                                        working: entry.working,
                                        limit: shelf == .archived ? 50 : 4,
                                        onOpenProject: { navPath.append(.project(entry.project)) },
                                        onNewThread: { newThreadProject = entry.project },
                                        onOpenThread: { navPath.append(.thread($0)) }
                                    )
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 28)
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable { await model.refresh() }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                frostedHeaderBar
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ProjectRoute.self) { route in
                switch route {
                case .project(let project):
                    ProjectDetailView(
                        project: project,
                        onOpenThread: { navPath.append(.thread($0)) },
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
                    navPath.append(.thread(created.id))
                }
            }
        }
    }

    private var frostedHeaderBar: some View {
        HStack(alignment: .center, spacing: 12) {
            Button(action: onOpenSidebar) {
                Image("myna-panel-left")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(Theme.foreground)
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.06), in: Circle())
                    .overlay(Circle().stroke(Theme.border, lineWidth: 1))
            }
            .accessibilityLabel("Open sidebar")
            .accessibilityIdentifier("sidebarToggle")

            Text("Projects")
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.foreground)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .background {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(
                    LinearGradient(
                        colors: [Theme.background, Theme.background.opacity(0.88)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image("myna-search")
                .resizable()
                .scaledToFit()
                .frame(width: 16, height: 16)
                .foregroundStyle(Theme.mutedForeground)

            TextField("Search projects", text: $query)
                .textFieldStyle(.plain)
                .font(.subheadline)
                .foregroundStyle(Theme.foreground)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image("myna-x")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 14, height: 14)
                        .foregroundStyle(Theme.mutedForeground)
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(Theme.card, in: Capsule())
        .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
    }

    private var filterRow: some View {
        HStack(spacing: 8) {
            if model.runtimes.count > 1 {
                Menu {
                    Button {
                        selectedRunnerId = nil
                    } label: {
                        HStack {
                            Text("All runners")
                            if selectedRunnerId == nil {
                                Image("myna-check")
                            }
                        }
                    }
                    Divider()
                    ForEach(model.runtimes) { runtime in
                        Button {
                            selectedRunnerId = runtime.id
                        } label: {
                            HStack {
                                Text(runtime.name)
                                if selectedRunnerId == runtime.id {
                                    Image("myna-check")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(selectedRunnerName)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(selectedRunnerId == nil ? Theme.mutedForeground : Theme.foreground)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Theme.card, in: Capsule())
                    .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 2) {
                shelfButton(title: "Open", count: openThreadCount, target: .open)
                shelfButton(title: "Archived", count: archivedThreadCount, target: .archived)
            }
            .padding(3)
            .background(Theme.card, in: Capsule())
            .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
        }
    }

    private var selectedRunnerName: String {
        guard let selectedRunnerId else { return "All runners" }
        return model.runtime(for: selectedRunnerId)?.name ?? "All runners"
    }

    private func shelfButton(title: String, count: Int, target: ProjectShelf) -> some View {
        let active = shelf == target
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                shelf = target
            }
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(active ? Theme.foreground : Theme.mutedForeground)
                Text("\(count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(active ? Theme.mutedForeground : Theme.mutedForeground.opacity(0.6))
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(active ? Color.white.opacity(0.10) : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func emptyState(
        icon: String,
        title: String,
        description: String,
        showClearFilters: Bool = false
    ) -> some View {
        VStack(spacing: 10) {
            Image(icon)
                .resizable()
                .scaledToFit()
                .frame(width: 22, height: 22)
                .foregroundStyle(Theme.mutedForeground)
                .frame(width: 48, height: 48)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Theme.border, lineWidth: 1)
                )

            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.foreground)

            Text(description)
                .font(.caption)
                .foregroundStyle(Theme.mutedForeground)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 240)

            if showClearFilters {
                Button {
                    query = ""
                    selectedRunnerId = nil
                } label: {
                    Text("Clear filters")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.foreground)
                        .padding(.horizontal, 14)
                        .frame(height: 32)
                        .background(Theme.card, in: Capsule())
                        .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 72)
    }
}

private struct ProjectTimelineCard: View {
    let project: Project
    let runtime: Runtime?
    let threads: [ThreadSummary]
    let working: Bool
    let limit: Int
    var onOpenProject: () -> Void
    var onNewThread: () -> Void
    var onOpenThread: (String) -> Void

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
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                Button(action: onOpenProject) {
                    HStack(spacing: 11) {
                        ProjectOrbView(projectId: project.id, working: working)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(project.name)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.foreground)
                                .lineLimit(1)

                            HStack(spacing: 5) {
                                if let runtime {
                                    Circle()
                                        .fill(runtime.online ? Theme.success : Theme.mutedForeground.opacity(0.4))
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
                            .foregroundStyle(Theme.mutedForeground)
                        }

                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button(action: onNewThread) {
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.mutedForeground)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("New thread in \(project.name)")
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 10)

            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)
                .padding(.horizontal, 12)

            VStack(alignment: .leading, spacing: 2) {
                if threads.isEmpty {
                    Text("No threads yet")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                        .padding(.vertical, 6)
                        .padding(.leading, 18)
                } else {
                    ForEach(threads.prefix(limit)) { thread in
                        Button {
                            onOpenThread(thread.id)
                        } label: {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(thread.running ? Theme.success : Theme.card)
                                    .overlay(
                                        Circle().stroke(
                                            thread.running ? Theme.success : Theme.mutedForeground.opacity(0.55),
                                            lineWidth: 1.5
                                        )
                                    )
                                    .frame(width: 8, height: 8)
                                    .offset(x: -4)

                                Text(thread.title)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foreground)
                                    .lineLimit(1)

                                Spacer(minLength: 8)

                                Text(thread.running ? "working" : shortTimeAgo(thread.updatedAt))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(thread.running ? Theme.success : Theme.mutedForeground)
                            }
                            .padding(.vertical, 6)
                            .padding(.trailing, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }

                    if threads.count > limit {
                        Button(action: onOpenProject) {
                            Text("\(threads.count - limit) more")
                                .font(.caption)
                                .foregroundStyle(Theme.mutedForeground)
                                .padding(.leading, 18)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.top, 6)
            .padding(.bottom, 10)
            .padding(.trailing, 12)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Theme.border)
                    .frame(width: 1)
                    .padding(.vertical, 10)
            }
            .padding(.leading, 30)
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.border, lineWidth: 1)
        )
    }

    private func shortTimeAgo(_ iso: String) -> String {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = parser.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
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
}

struct ProjectOrbView: View {
    let projectId: String
    let working: Bool
    var size: CGFloat = 36
    var cornerRadius: CGFloat = 10

    private static let palettes: [[Color]] = [
        [Color(red: 1.0, green: 0.42, blue: 0.24), Color(red: 1.0, green: 0.70, blue: 0.28), Color(red: 1.0, green: 0.24, blue: 0.50)],
        [Color(red: 0.07, green: 0.64, blue: 0.50), Color(red: 0.18, green: 0.83, blue: 0.75), Color(red: 0.36, green: 0.89, blue: 0.49)],
        [Color(red: 0.12, green: 0.42, blue: 1.0), Color(red: 0.13, green: 0.83, blue: 0.93), Color(red: 0.39, green: 0.40, blue: 0.95)],
        [Color(red: 0.96, green: 0.62, blue: 0.04), Color(red: 0.99, green: 0.88, blue: 0.28), Color(red: 0.98, green: 0.45, blue: 0.09)],
        [Color(red: 0.05, green: 0.65, blue: 0.72), Color(red: 0.20, green: 0.83, blue: 0.60), Color(red: 0.23, green: 0.51, blue: 0.96)],
        [Color(red: 0.20, green: 0.83, blue: 0.60), Color(red: 0.64, green: 0.90, blue: 0.21), Color(red: 0.13, green: 0.83, blue: 0.93)],
    ]

    private var colors: [Color] {
        var value: UInt32 = 5381
        for scalar in projectId.unicodeScalars {
            value = value &* 33 &+ scalar.value
        }
        return Self.palettes[Int(value) % Self.palettes.count]
    }

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(
                RadialGradient(
                    colors: [colors[1], colors[0], colors[2]],
                    center: .topLeading,
                    startRadius: 1,
                    endRadius: size * 1.05
                )
            )
            .frame(width: size, height: size)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.22), lineWidth: 0.5)
            )
            .overlay {
                if working {
                    RoundedRectangle(cornerRadius: cornerRadius + 2, style: .continuous)
                        .stroke(Theme.success.opacity(0.8), lineWidth: 1.5)
                        .padding(size >= 28 ? -3 : -2)
                }
            }
    }
}

private struct ProjectDetailView: View {
    @Environment(AppModel.self) private var model
    let project: Project
    var onOpenThread: (String) -> Void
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
                            .fill(runtime.online ? Theme.success : Theme.mutedForeground.opacity(0.4))
                            .frame(width: 8, height: 8)
                        Text(runtime.name)
                            .foregroundStyle(Theme.foreground)
                        Spacer()
                        Text(runtime.online ? "Online" : "Offline")
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                    .listRowBackground(Theme.card)
                }
            }

            Section("Threads") {
                if projectThreads.isEmpty {
                    Text("No open threads in this project.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mutedForeground)
                        .listRowBackground(Theme.card)
                } else {
                    ForEach(projectThreads) { thread in
                        Button {
                            onOpenThread(thread.id)
                        } label: {
                            HStack {
                                Text(thread.title)
                                    .foregroundStyle(Theme.foreground)
                                    .lineLimit(1)
                                Spacer()
                                if thread.running { ProgressView() }
                            }
                        }
                        .listRowBackground(Theme.card)
                    }
                }
            }
        }
        .themedScreen()
        .navigationTitle(project.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onNewThread) {
                    Image("myna-edit")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 20, height: 20)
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

struct AutomationsView: View {
    var onOpenSidebar: () -> Void

    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "Automations",
                image: "myna-lightning",
                description: Text("Schedules, webhooks, and run history are coming in Phase 4.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Automations")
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
