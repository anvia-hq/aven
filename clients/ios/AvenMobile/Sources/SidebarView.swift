import AvenKit
import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    var section: AppSection
    var activeThreadId: String?
    var projectFilter: ProjectViewFilter
    var activeProjectId: String?
    var activeBotId: String?
    var automationFilter: AutomationFilter
    var selectedAutomationId: String?
    var onSelectSection: (AppSection) -> Void
    var onSelectThread: (String) -> Void
    var onSelectProjectFilter: (ProjectViewFilter) -> Void
    var onSelectProject: (Project) -> Void
    var onSelectBot: (String) -> Void
    var onSelectAutomationFilter: (AutomationFilter) -> Void
    var onSelectAutomation: (String) -> Void
    var onNewThread: () -> Void
    var onClose: () -> Void

    @State private var query = ""
    @State private var showArchived = false
    @State private var showProjects = true
    @State private var projectVisibleLimit = 5

    private func matchesQuery(_ thread: ThreadSummary) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return thread.title.localizedCaseInsensitiveContains(trimmed)
            || model.projectName(thread.projectId).localizedCaseInsensitiveContains(trimmed)
    }

    private var openThreads: [ThreadSummary] {
        model.threads.filter { !$0.isArchived && matchesQuery($0) }
    }

    private var pinnedThreads: [ThreadSummary] {
        openThreads.filter(\.isPinned)
    }

    private var recencyGroups: [(id: String, label: String, threads: [ThreadSummary])] {
        let unpinned = openThreads.filter { !$0.isPinned }
        let now = Date()
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: now)
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday.addingTimeInterval(-86_400)
        let weekAgo = now.addingTimeInterval(-7 * 86_400)
        let monthAgo = now.addingTimeInterval(-30 * 86_400)

        var buckets: [String: [ThreadSummary]] = [:]
        for thread in unpinned {
            let date = Self.parseISO8601(thread.updatedAt) ?? .distantPast
            let key: String
            if date >= startOfToday {
                key = "today"
            } else if date >= startOfYesterday {
                key = "yesterday"
            } else if date >= weekAgo {
                key = "week"
            } else if date >= monthAgo {
                key = "month"
            } else {
                key = "older"
            }
            buckets[key, default: []].append(thread)
        }

        let order: [(String, String)] = [
            ("today", "Today"),
            ("yesterday", "Yesterday"),
            ("week", "Last 7 days"),
            ("month", "Last 30 days"),
            ("older", "Older"),
        ]
        return order.compactMap { id, label in
            guard let items = buckets[id], !items.isEmpty else { return nil }
            return (id: id, label: label, threads: items)
        }
    }

    private var archivedThreads: [ThreadSummary] {
        model.threads.filter { $0.isArchived && matchesQuery($0) }
    }

    private static let isoWithFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoStandard: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static func parseISO8601(_ value: String) -> Date? {
        isoWithFractional.date(from: value) ?? isoStandard.date(from: value)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            searchBar

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 3) {
                        ForEach(AppSection.primary) { item in
                            navRow(item)
                        }
                    }

                    if section == .bots {
                        Rectangle()
                            .fill(Theme.border)
                            .frame(height: 1)
                            .padding(.horizontal, -12)

                        botSidebarContent
                    } else if section == .automations {
                        Rectangle()
                            .fill(Theme.border)
                            .frame(height: 1)
                            .padding(.horizontal, -12)

                        automationSidebarContent
                    } else if section == .projects {
                        Rectangle()
                            .fill(Theme.border)
                            .frame(height: 1)
                            .padding(.horizontal, -12)

                        projectSidebarContent
                    } else if section == .threads {
                        if !pinnedThreads.isEmpty {
                            threadSection(title: "Pinned", threads: pinnedThreads)
                        }

                        ForEach(recencyGroups, id: \.id) { group in
                            threadSection(title: group.label, threads: group.threads)
                        }

                        if !archivedThreads.isEmpty {
                            archivedSection
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }

            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)

            footer
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background.ignoresSafeArea())
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Theme.border)
                .frame(width: 1)
                .ignoresSafeArea()
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Aven")
                .font(.headline.weight(.semibold))
                .foregroundStyle(Theme.foreground)
            Spacer()
            Button(action: onNewThread) {
                Image("myna-edit")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(Theme.foreground)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("New thread")
            .accessibilityIdentifier("sidebarNewThread")

            Button(action: onClose) {
                Image("myna-x")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(Theme.mutedForeground)
                    .frame(width: 32, height: 32)
            }
            .accessibilityLabel("Close sidebar")
            .accessibilityIdentifier("closeSidebar")
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    private var searchPlaceholder: String {
        switch section {
        case .projects: return "Filter projects"
        case .bots: return "Filter bots"
        case .automations: return "Filter automations"
        default: return "Filter threads"
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image("myna-search")
                .resizable()
                .scaledToFit()
                .frame(width: 14, height: 14)
                .foregroundStyle(Theme.mutedForeground)
            TextField(searchPlaceholder, text: $query)
                .font(.subheadline)
                .foregroundStyle(Theme.foreground)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image("myna-x-circle")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 14, height: 14)
                        .foregroundStyle(Theme.mutedForeground)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Theme.border, lineWidth: 1)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func navRow(_ item: AppSection) -> some View {
        let active = section == item && activeThreadId == nil
        let count: Int? = {
            switch item {
            case .threads: return model.threads.filter { !$0.isArchived }.count
            case .projects: return model.projects.count
            case .bots: return model.bots.count
            case .automations: return model.automations.count
            default: return nil
            }
        }()

        return Button {
            onSelectSection(item)
        } label: {
            HStack(spacing: 12) {
                Image(item.systemImage)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 18, height: 18)
                    .foregroundStyle(active ? Theme.primary : Theme.mutedForeground)
                    .frame(width: 20)
                Text(item.title)
                    .font(.subheadline.weight(active ? .semibold : .regular))
                    .foregroundStyle(active ? Theme.primary : Theme.foreground)
                Spacer()
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.mutedForeground)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                active ? Theme.secondary : Color.clear,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sidebar-\(item.rawValue)")
    }

    private func threadSection(title: String, threads: [ThreadSummary]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.mutedForeground.opacity(0.75))
                .padding(.horizontal, 10)
                .padding(.bottom, 2)

            VStack(spacing: 2) {
                ForEach(threads) { thread in
                    threadRow(thread)
                }
            }
        }
    }

    private var archivedSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    showArchived.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text("Archived (\(archivedThreads.count))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.mutedForeground.opacity(0.75))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.mutedForeground.opacity(0.75))
                        .rotationEffect(.degrees(showArchived ? 0 : -90))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showArchived {
                VStack(spacing: 2) {
                    ForEach(archivedThreads) { thread in
                        threadRow(thread)
                    }
                }
            }
        }
    }

    private func threadRow(_ thread: ThreadSummary) -> some View {
        let selected = activeThreadId == thread.id
        let runtime = model.runtime(for: thread.runtimeId)
        let isBox = !(runtime?.isSandbox ?? true)

        return Button {
            onSelectThread(thread.id)
        } label: {
            HStack(spacing: 10) {
                MarkTileView(
                    projectId: thread.projectId,
                    isBox: isBox,
                    working: thread.running,
                    size: 20
                )

                Text(thread.title)
                    .font(.subheadline.weight(selected ? .medium : .regular))
                    .foregroundStyle(selected ? Theme.primary : Theme.foreground)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if thread.running {
                    ProgressView()
                        .controlSize(.mini)
                } else if thread.awaitingAnswer {
                    Text("Needs answer")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.foreground)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.28), in: Capsule())
                        .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                selected ? Theme.secondary : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var workspaceSubtitle: String {
        if let orgId = model.session?.session.activeOrganizationId, !orgId.isEmpty {
            if orgId.hasPrefix("personal-") {
                return "Personal workspace"
            }
            return orgId
        }
        return model.serverHost.isEmpty ? "Personal workspace" : model.serverHost
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Rectangle()
                .fill(Theme.border)
                .frame(height: 1)

            HStack(spacing: 8) {
                Button {
                    onSelectSection(.settings)
                } label: {
                    HStack(spacing: 11) {
                        ZStack {
                            Circle()
                                .fill(Theme.secondary)
                                .frame(width: 32, height: 32)
                            Text(userInitials)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.foreground)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(model.session?.user.name ?? "Settings")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(section == .settings ? Theme.primary : Theme.foreground)
                                    .lineLimit(1)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Theme.mutedForeground.opacity(0.75))
                            }
                            Text(workspaceSubtitle)
                                .font(.caption)
                                .foregroundStyle(Theme.mutedForeground)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("sidebar-settings")

                Button {
                    onSelectSection(.settings)
                } label: {
                    Image("myna-cog")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 18, height: 18)
                        .foregroundStyle(section == .settings ? Theme.primary : Theme.mutedForeground)
                        .frame(width: 38, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var projectSidebarContent: some View {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = trimmed.isEmpty
            ? model.projects
            : model.projects.filter {
                $0.name.localizedCaseInsensitiveContains(trimmed)
                    || ($0.repoFullName?.localizedCaseInsensitiveContains(trimmed) ?? false)
            }
        let workingIds = Set(
            model.threads
                .filter { !$0.isArchived && $0.running }
                .map(\.projectId)
        )
        let myId = model.session?.user.id
        let mineCount = model.projects.filter { $0.createdBy == myId }.count
        let workingCount = model.projects.filter { workingIds.contains($0.id) }.count

        let views: [(filter: ProjectViewFilter, label: String, asset: String?, systemIcon: String?, count: Int)] = [
            (.all, "All", "myna-folder", nil, model.projects.count),
            (.mine, "Mine", nil, "person", mineCount),
            (.working, "Working", nil, "waveform.path.ecg", workingCount),
        ]

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Views")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.mutedForeground.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.bottom, 2)

                VStack(spacing: 2) {
                    ForEach(views, id: \.filter.id) { item in
                        let active = activeProjectId == nil && projectFilter == item.filter
                        Button {
                            onSelectProjectFilter(item.filter)
                        } label: {
                            HStack(spacing: 10) {
                                if let asset = item.asset {
                                    Image(asset)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 16, height: 16)
                                        .foregroundStyle(active ? Theme.primary : Theme.mutedForeground)
                                        .frame(width: 18)
                                } else if let systemIcon = item.systemIcon {
                                    Image(systemName: systemIcon)
                                        .font(.subheadline)
                                        .foregroundStyle(active ? Theme.primary : Theme.mutedForeground)
                                        .frame(width: 18)
                                }
                                Text(item.label)
                                    .font(.subheadline.weight(active ? .medium : .regular))
                                    .foregroundStyle(active ? Theme.primary : Theme.foreground)
                                Spacer(minLength: 0)
                                if item.count > 0 {
                                    Text("\(item.count)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(Theme.mutedForeground)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                active ? Theme.secondary : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) {
                        showProjects.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Projects")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.mutedForeground.opacity(0.75))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.mutedForeground.opacity(0.75))
                            .rotationEffect(.degrees(showProjects ? 0 : -90))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showProjects {
                    if matching.isEmpty {
                        Text(trimmed.isEmpty ? "No projects yet." : "No matching projects.")
                            .font(.caption)
                            .foregroundStyle(Theme.mutedForeground)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                    } else {
                        let visibleProjects = trimmed.isEmpty
                            ? Array(matching.prefix(projectVisibleLimit))
                            : matching
                        let remaining = matching.count - visibleProjects.count

                        VStack(spacing: 2) {
                            ForEach(visibleProjects) { project in
                                let selected = activeProjectId == project.id
                                let working = workingIds.contains(project.id)

                                Button {
                                    onSelectProject(project)
                                } label: {
                                    HStack(spacing: 10) {
                                        MarkTileView(
                                            projectId: project.id,
                                            isBox: false,
                                            working: working,
                                            size: 18
                                        )

                                        Text(project.name)
                                            .font(.subheadline.weight(selected ? .medium : .regular))
                                            .foregroundStyle(selected ? Theme.primary : Theme.foreground)
                                            .lineLimit(1)

                                        Spacer(minLength: 0)

                                        if working {
                                            Circle()
                                                .fill(Theme.success)
                                                .frame(width: 6, height: 6)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(
                                        selected ? Theme.secondary : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }

                            if remaining > 0 {
                                Button {
                                    withAnimation(.easeOut(duration: 0.18)) {
                                        projectVisibleLimit += 5
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Text("Load more (\(min(5, remaining)))")
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(Theme.mutedForeground)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var botSidebarContent: some View {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = trimmed.isEmpty
            ? model.bots
            : model.bots.filter {
                $0.name.localizedCaseInsensitiveContains(trimmed)
                    || $0.description.localizedCaseInsensitiveContains(trimmed)
            }
        let main = matching.first(where: \.isMain)
        let others = matching.filter { !$0.isMain }

        VStack(alignment: .leading, spacing: 14) {
            if let main {
                let selected = activeBotId == main.id || activeBotId == nil
                Button {
                    onSelectBot(main.id)
                } label: {
                    VStack(spacing: 8) {
                        ZStack(alignment: .bottomTrailing) {
                            BotAvatarView(
                                botId: main.id,
                                avatar: main.avatar,
                                mood: model.workingBotIds.contains(main.id) ? .working : .idle,
                                size: 74
                            )
                            Image("myna-sparkles")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 11, height: 11)
                                .foregroundStyle(Theme.background)
                                .padding(5)
                                .background(Theme.foreground, in: Circle())
                                .overlay(Circle().stroke(Theme.background, lineWidth: 2))
                                .offset(x: 2, y: 2)
                        }
                        .overlay(alignment: .topTrailing) {
                            if main.attention != nil {
                                Circle()
                                    .fill(Theme.destructive)
                                    .frame(width: 10, height: 10)
                                    .overlay(Circle().stroke(Theme.background, lineWidth: 2))
                            }
                        }

                        Text(main.name)
                            .font(.caption.weight(selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Theme.primary : Theme.foreground)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }

            if !others.isEmpty {
                VStack(spacing: 4) {
                    ForEach(others) { bot in
                        let selected = activeBotId == bot.id
                        let subtitle = model.botLastMessages[bot.id]
                            ?? (bot.description.isEmpty ? "No messages yet" : bot.description)

                        Button {
                            onSelectBot(bot.id)
                        } label: {
                            HStack(spacing: 12) {
                                ZStack(alignment: .bottomTrailing) {
                                    BotAvatarView(
                                        botId: bot.id,
                                        avatar: bot.avatar,
                                        mood: model.workingBotIds.contains(bot.id) ? .working : .idle,
                                        size: 38
                                    )
                                    if bot.attention != nil {
                                        Circle()
                                            .fill(Theme.destructive)
                                            .frame(width: 9, height: 9)
                                            .overlay(Circle().stroke(Theme.background, lineWidth: 2))
                                    }
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(bot.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Theme.foreground)
                                        .lineLimit(1)
                                    Text(subtitle)
                                        .font(.caption)
                                        .foregroundStyle(Theme.mutedForeground)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                selected ? Theme.secondary : Color.clear,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var automationSidebarContent: some View {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = trimmed.isEmpty
            ? model.automations
            : model.automations.filter {
                $0.name.localizedCaseInsensitiveContains(trimmed)
                    || $0.projectName.localizedCaseInsensitiveContains(trimmed)
            }
        let scheduleCount = model.automations.filter { $0.triggerKind == .schedule }.count
        let webhookCount = model.automations.filter { $0.triggerKind == .webhook }.count
        let pausedCount = model.automations.filter { !$0.enabled }.count

        let views: [(filter: AutomationFilter, label: String, icon: String, count: Int)] = [
            (.all, "All", "bolt.fill", model.automations.count),
            (.schedule, "Schedules", "clock", scheduleCount),
            (.webhook, "Webhooks", "link", webhookCount),
            (.paused, "Paused", "pause.circle", pausedCount),
        ]

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Automations")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.mutedForeground.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.bottom, 2)

                VStack(spacing: 2) {
                    ForEach(views, id: \.filter.id) { item in
                        let active = selectedAutomationId == nil && automationFilter == item.filter
                        Button {
                            onSelectAutomationFilter(item.filter)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.icon)
                                    .font(.subheadline)
                                    .foregroundStyle(active ? Theme.primary : Theme.mutedForeground)
                                    .frame(width: 18)
                                Text(item.label)
                                    .font(.subheadline.weight(active ? .medium : .regular))
                                    .foregroundStyle(active ? Theme.primary : Theme.foreground)
                                Spacer(minLength: 0)
                                if item.count > 0 {
                                    Text("\(item.count)")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(Theme.mutedForeground)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                active ? Theme.secondary : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if !matching.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Configured")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.mutedForeground.opacity(0.75))
                        .padding(.horizontal, 10)
                        .padding(.bottom, 2)

                    VStack(spacing: 2) {
                        ForEach(matching) { automation in
                            let selected = selectedAutomationId == automation.id
                            Button {
                                onSelectAutomation(automation.id)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: automation.triggerKind == .webhook ? "link" : "clock")
                                        .font(.subheadline)
                                        .foregroundStyle(selected ? Theme.primary : Theme.mutedForeground)
                                        .frame(width: 18)
                                    Text(automation.name)
                                        .font(.subheadline.weight(selected ? .medium : .regular))
                                        .foregroundStyle(selected ? Theme.primary : Theme.foreground)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                    Circle()
                                        .fill(automationStatusColor(automation))
                                        .frame(width: 6, height: 6)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    selected ? Theme.secondary : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func automationStatusColor(_ automation: Automation) -> Color {
        if !automation.enabled { return Theme.mutedForeground.opacity(0.4) }
        switch automation.lastStatus {
        case .failed: return Color.red
        case .running: return Color.blue
        case .done, .none: return Theme.success
        }
    }

    private var userInitials: String {
        let source = model.session?.user.name ?? "A"
        let parts = source.split(separator: " ").prefix(2)
        let letters = parts.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "A" : letters.uppercased()
    }
}
