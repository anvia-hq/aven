import SwiftUI

/// The Settings tab (PRD v0.2 §6): the server, the account, runners with their load, and the app.
struct SettingsView: View {
    let home: ThreadListViewModel
    @State private var model: SettingsViewModel
    private let onWorkspaceChanged: () -> Void

    init(home: ThreadListViewModel, model: SettingsViewModel, onWorkspaceChanged: @escaping () -> Void = {}) {
        self.home = home
        _model = State(initialValue: model)
        self.onWorkspaceChanged = onWorkspaceChanged
    }

    @Environment(AppRouter.self) private var router
    @Environment(ServerProfilesViewModel.self) private var profiles: ServerProfilesViewModel?
    @State private var confirmsSignOut = false
    @State private var showsWorkspaces = false
    @State private var showsServerPicker = false

    var body: some View {
        List {
            server
            if home.host != nil {
                workspace
                account
                runners
                if home.canCreateSession {
                    NotificationsSettingsSection(model: model.notifications)
                }
            }
            about
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.aven.background)
        .navigationTitle("Settings")
        .task(id: home.host?.id) {
            if home.host != nil { await model.load() }
        }
        .refreshable {
            await home.refresh()
            if home.canCreateSession { await model.loadWorkspaces() }
            await model.load()
        }
        .sheet(isPresented: $showsWorkspaces) {
            OrganizationPicker(model: model, canSwitch: home.canCreateSession, onChanged: onWorkspaceChanged)
        }
        .sheet(isPresented: $showsServerPicker) {
            if let profiles {
                ServerPicker(model: profiles)
            }
        }
        .confirmationDialog("Sign out of this server?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) {
                Task {
                    router.threadsPath = []
                    await model.signOut()
                    home.retry()
                }
            }
        } message: {
            Text("The session ends on the server and its token is removed from this iPhone. Agents keep running.")
        }
        .accessibilityIdentifier("settingsList")
    }

    // MARK: Sections

    @ViewBuilder
    private var workspace: some View {
        if let workspace = model.workspace {
            Section("Workspace") {
                if workspace.organizations.isEmpty {
                    Text("No workspaces available")
                        .foregroundStyle(Color.aven.foregroundSoft)
                } else if workspace.organizations.count > 1 || workspace.active == nil {
                    Button {
                        showsWorkspaces = true
                    } label: {
                        HStack(spacing: AvenSpacing.sm) {
                            Text(workspace.active?.name ?? "Choose a workspace")
                                .foregroundStyle(Color.aven.foreground)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.aven.mutedForeground)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!home.canCreateSession)
                    .accessibilityHint(home.readOnlyReason?.message ?? "Shows available workspaces")
                    .accessibilityIdentifier("workspaceSelector")
                } else if let active = workspace.active {
                    Text(active.name)
                        .accessibilityIdentifier("activeWorkspace")
                }
            }
            .listRowBackground(Color.aven.card)
        } else if model.isLoadingWorkspaces || model.workspaceError != nil {
            Section("Workspace") {
                if model.isLoadingWorkspaces {
                    ProgressView("Loading workspaces")
                } else if let error = model.workspaceError {
                    Text(error).foregroundStyle(Color.aven.foregroundSoft)
                    Button("Retry") { Task { await model.loadWorkspaces() } }
                        .disabled(!home.canCreateSession)
                }
            }
            .listRowBackground(Color.aven.card)
        }
    }

    @ViewBuilder
    private var server: some View {
        Section {
            if let profiles {
                Button {
                    showsServerPicker = true
                } label: {
                    VStack(alignment: .leading, spacing: AvenSpacing.xxs) {
                        Label("Switch server", systemImage: "server.rack")
                            .foregroundStyle(Color.aven.foreground)
                        Text(profiles.active?.profile.name ?? "Choose a server")
                            .font(Font.aven.caption)
                            .foregroundStyle(Color.aven.foregroundSoft)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: AvenSpacing.minTapTarget, alignment: .leading)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.serverPicker")
            }
            if let host = home.host {
                LabeledContent("Address", value: host.name)
                LabeledContent("Status") { connectionStatus(host.connectionState) }
                    .accessibilityElement(children: .combine)
                if let version = host.version {
                    LabeledContent("Version", value: version)
                }
            } else {
                Text("Not signed in to an Aven server.")
                    .foregroundStyle(Color.aven.foregroundSoft)
                Button("Sign in") { router.present(.signIn) }
                    .accessibilityIdentifier("settingsSignIn")
            }
        } header: {
            Text("Server")
        } footer: {
            if let hint = home.host?.connectionState.actionHint {
                Text(hint)
            }
        }
        .listRowBackground(Color.aven.card)
    }

    /// A small dot and the state's name. A plain `Label` inside `LabeledContent` laid itself out
    /// as a tall block, leaving a large gap under the row.
    private func connectionStatus(_ state: HostConnectionState) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(state.tint)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(state.label.capitalized)
                .foregroundStyle(state.tint)
        }
    }

    @ViewBuilder
    private var account: some View {
        if model.account != nil || model.canSignOut {
            Section("Account") {
                if let account = model.account {
                    if let name = account.name, !name.isEmpty {
                        LabeledContent("Name", value: name)
                    }
                    LabeledContent("Email", value: account.email)
                        .accessibilityIdentifier("accountEmail")
                }
                if model.canSignOut {
                    Button("Sign out", role: .destructive) { confirmsSignOut = true }
                        .accessibilityIdentifier("signOutButton")
                }
            }
            .listRowBackground(Color.aven.card)
        }
    }

    private var runners: some View {
        Section {
            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.aven.foregroundSoft)
            } else if model.runners.isEmpty {
                Text(model.isLoading ? "Loading runners…" : "No runners yet. Add one from Settings > Runtimes on the web.")
                    .foregroundStyle(Color.aven.foregroundSoft)
            }
            ForEach(model.runners) { runner in
                RunnerRow(runner: runner)
            }
        } header: {
            Text("Runners")
        } footer: {
            Text("Machines that run your agents. Add or update them from the web.")
        }
        .listRowBackground(Color.aven.card)
    }

    private var about: some View {
        Section {
            LabeledContent("App version", value: Self.appVersion)
            if let web = home.host?.webURL {
                Link(destination: web) {
                    Label("Open Aven on the web", systemImage: "safari")
                }
                .accessibilityHint("Opens your server in Safari")
                .accessibilityIdentifier("openOnWeb")
            }
        } header: {
            Text("About")
        } footer: {
            Text("Terminal, editor, automations and admin settings stay on the web.")
        }
        .listRowBackground(Color.aven.card)
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "–"
        guard let build = info?["CFBundleVersion"] as? String, build != version else { return version }
        return "\(version) (\(build))"
    }
}

#if DEBUG
#Preview("Settings, workspaces") {
    let router = AppRouter()
    router.selectedTab = .settings
    return RootTabView(container: DependencyContainer(avenService: PreviewData.service()))
        .previewChrome(router: router)
}

#Preview("Settings, signed in") {
    PreviewHomeLoader(.happy) { home in
        NavigationStack {
            SettingsView(home: home, model: SettingsViewModel(service: PreviewData.service(), remote: nil))
        }
    }
}

#Preview("Settings, server mode") {
    PreviewHomeLoader(.happy) { home in
        NavigationStack {
            SettingsView(
                home: home,
                model: SettingsViewModel(service: PreviewData.service(), remote: RemoteAvenService(store: InMemoryCredentialStore())))
        }
    }
}

#Preview("Settings, not signed in") {
    PreviewHomeLoader(.signedOut) { home in
        NavigationStack {
            SettingsView(home: home, model: SettingsViewModel(service: PreviewData.service(.signedOut), remote: nil))
        }
    }
}

#Preview("Settings, offline") {
    PreviewHomeLoader(.offline) { home in
        NavigationStack {
            SettingsView(home: home, model: SettingsViewModel(service: PreviewData.service(.offline), remote: nil))
        }
    }
}
/// The happy mock, but the organization has no runners yet.
private struct NoRunnersService: AvenService {
    let base = MockAvenService(scenario: .happy, latency: .zero, eventInterval: .seconds(2), keepsStreamOpen: true)
    func currentHost() async throws -> Host? { try await base.currentHost() }
    func runners() async throws -> [Runner] { [] }
    func sessions() async throws -> SessionsSnapshot { try await base.sessions() }
    func events() -> AsyncStream<AgentEvent> { base.events() }
    func thread(for sessionId: String) async throws -> SessionThread { try await base.thread(for: sessionId) }
    func resolveInput(sessionId: String, _ resolution: InputResolution) async throws {}
    func account() async throws -> Account? { try await base.account() }
}

#Preview("Settings, no runners") {
    PreviewHomeLoader(.happy) { home in
        NavigationStack {
            SettingsView(home: home, model: SettingsViewModel(service: NoRunnersService(), remote: nil))
        }
    }
}

#Preview("Settings, AX3") {
    PreviewHomeLoader(.happy) { home in
        NavigationStack {
            SettingsView(home: home, model: SettingsViewModel(service: PreviewData.service(), remote: nil))
        }
    }
    .dynamicTypeSize(.accessibility3)
}
#endif
