import AvenKit
import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case threads
    case projects
    case cockpit
    case bots
    case git
    case automations
    case settings

    var id: String { rawValue }

    static var primary: [AppSection] {
        [.threads, .projects, .cockpit, .bots, .git, .automations]
    }

    var title: String {
        switch self {
        case .threads: return "Threads"
        case .projects: return "Projects"
        case .cockpit: return "Cockpit"
        case .bots: return "Bots"
        case .git: return "Git Center"
        case .automations: return "Automations"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .threads: return "myna-chat-messages"
        case .projects: return "myna-folder"
        case .cockpit: return "myna-grid"
        case .bots: return "myna-sparkles"
        case .git: return "myna-git-branch"
        case .automations: return "myna-lightning"
        case .settings: return "myna-cog"
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @State private var section: AppSection = .threads
    @State private var sidebarSection: AppSection = .threads
    @State private var threadPath: [String] = []
    @State private var projectFilter: ProjectViewFilter = .all
    @State private var projectPath: [ProjectRoute] = []
    @State private var selectedBotId: String?
    @State private var automationFilter: AutomationFilter = .all
    @State private var selectedAutomationId: String?
    @State private var isSidebarOpen = false
    @State private var dragOffset: CGFloat = 0
    @State private var showNewThread = false
    @State private var newThreadProjectId: String?

    private let spring = Animation.spring(response: 0.28, dampingFraction: 0.92)

    private var activeProjectId: String? {
        guard section == .projects else { return nil }
        for route in projectPath.reversed() {
            if case .project(let project) = route {
                return project.id
            }
        }
        return nil
    }

    var body: some View {
        GeometryReader { geometry in
            let drawerWidth = min(geometry.size.width * 0.84, 320)
            let closedOffset = -drawerWidth
            let currentOffset = isSidebarOpen
                ? min(0, dragOffset)
                : min(0, closedOffset + max(0, dragOffset))
            let progress = max(0, min(1, 1 + currentOffset / drawerWidth))

            ZStack(alignment: .leading) {
                content
                    .disabled(isSidebarOpen)

                if !isSidebarOpen && threadPath.isEmpty {
                    Color.clear
                        .frame(width: 22)
                        .contentShape(Rectangle())
                        .gesture(edgeOpenGesture(drawerWidth: drawerWidth))
                }

                if progress > 0.001 {
                    Color.black
                        .opacity(0.48 * progress)
                        .ignoresSafeArea()
                        .onTapGesture { closeSidebar() }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("Close sidebar")
                }

                SidebarView(
                    section: sidebarSection,
                    activeThreadId: section == .threads ? threadPath.last : nil,
                    projectFilter: projectFilter,
                    activeProjectId: activeProjectId,
                    activeBotId: section == .bots ? (selectedBotId ?? model.mainBot?.id) : nil,
                    automationFilter: automationFilter,
                    selectedAutomationId: selectedAutomationId,
                    onSelectSection: { chosen in
                        if chosen == .bots || chosen == .threads {
                            if sidebarSection == chosen {
                                section = chosen
                                threadPath = []
                                closeSidebar()
                            } else {
                                sidebarSection = chosen
                            }
                        } else if chosen == .automations {
                            if sidebarSection == chosen {
                                section = chosen
                                threadPath = []
                                closeSidebar()
                            } else {
                                sidebarSection = chosen
                                section = chosen
                                threadPath = []
                            }
                        } else if chosen == .projects {
                            if sidebarSection == chosen {
                                section = chosen
                                threadPath = []
                                projectPath = []
                                closeSidebar()
                            } else {
                                sidebarSection = chosen
                                section = chosen
                                threadPath = []
                                projectPath = []
                            }
                        } else {
                            sidebarSection = chosen
                            section = chosen
                            threadPath = []
                            closeSidebar()
                        }
                    },
                    onSelectThread: { threadId in
                        sidebarSection = .threads
                        section = .threads
                        threadPath = [threadId]
                        closeSidebar()
                    },
                    onSelectProjectFilter: { filter in
                        sidebarSection = .projects
                        section = .projects
                        projectFilter = filter
                        projectPath = []
                        closeSidebar()
                    },
                    onSelectProject: { project in
                        sidebarSection = .projects
                        section = .projects
                        projectPath = [.project(project)]
                        closeSidebar()
                    },
                    onSelectBot: { botId in
                        sidebarSection = .bots
                        section = .bots
                        selectedBotId = botId
                        closeSidebar()
                    },
                    onSelectAutomationFilter: { filter in
                        sidebarSection = .automations
                        section = .automations
                        automationFilter = filter
                        selectedAutomationId = nil
                        closeSidebar()
                    },
                    onSelectAutomation: { automationId in
                        sidebarSection = .automations
                        section = .automations
                        selectedAutomationId = (selectedAutomationId == automationId ? nil : automationId)
                        closeSidebar()
                    },
                    onNewThread: {
                        closeSidebar()
                        newThreadProjectId = nil
                        showNewThread = true
                    },
                    onClose: { closeSidebar() }
                )
                .frame(width: drawerWidth)
                .offset(x: currentOffset)
                .shadow(color: .black.opacity(0.35 * progress), radius: 18, x: 4, y: 0)
                .gesture(drawerCloseGesture(drawerWidth: drawerWidth))
            }
        }
        .onChange(of: isSidebarOpen) { _, open in
            if open {
                sidebarSection = section
            }
        }
        .sheet(isPresented: $showNewThread) {
            NewThreadSheet(initialProjectId: newThreadProjectId) { created in
                section = .threads
                threadPath = [created.id]
            }
        }
        .task {
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch section {
        case .threads:
            ThreadListView(
                path: $threadPath,
                onOpenSidebar: openSidebar,
                onNewThread: {
                    newThreadProjectId = nil
                    showNewThread = true
                }
            )
        case .projects:
            ProjectsView(viewFilter: $projectFilter, path: $projectPath, onOpenSidebar: openSidebar)
        case .cockpit:
            CockpitView(onOpenSidebar: openSidebar)
        case .bots:
            BotsView(selectedBotId: $selectedBotId, onOpenSidebar: openSidebar)
        case .git:
            GitCenterView(onOpenSidebar: openSidebar)
        case .automations:
            AutomationsView(
                filter: $automationFilter,
                selectedId: $selectedAutomationId,
                onOpenSidebar: openSidebar,
                onOpenThread: { threadId in
                    sidebarSection = .threads
                    section = .threads
                    threadPath = [threadId]
                }
            )
        case .settings:
            SettingsView(onOpenSidebar: openSidebar)
        }
    }

    private func edgeOpenGesture(drawerWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .onChanged { value in
                guard value.translation.width > 0 else { return }
                dragOffset = min(drawerWidth, value.translation.width)
            }
            .onEnded { value in
                let threshold = drawerWidth * 0.28
                let shouldOpen = value.translation.width > threshold
                    || value.predictedEndTranslation.width > threshold
                withAnimation(spring) {
                    isSidebarOpen = shouldOpen
                    dragOffset = 0
                }
            }
    }

    private func drawerCloseGesture(drawerWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .onChanged { value in
                guard isSidebarOpen, abs(value.translation.width) > abs(value.translation.height) else {
                    return
                }
                dragOffset = min(0, value.translation.width)
            }
            .onEnded { value in
                guard isSidebarOpen else { return }
                let threshold = drawerWidth * 0.28
                let shouldClose = value.translation.width < -threshold
                    || value.predictedEndTranslation.width < -threshold
                withAnimation(spring) {
                    isSidebarOpen = !shouldClose
                    dragOffset = 0
                }
            }
    }

    private func openSidebar() {
        withAnimation(spring) {
            isSidebarOpen = true
            dragOffset = 0
        }
    }

    private func closeSidebar() {
        withAnimation(spring) {
            isSidebarOpen = false
            dragOffset = 0
        }
    }
}
