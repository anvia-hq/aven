import Foundation
import Observation

/// Screen state for the Settings tab: the organization's runners and signing out.
@MainActor
@Observable
final class SettingsViewModel {
    private(set) var runners: [Runner] = []
    /// The signed-in person; `nil` when the server does not say.
    private(set) var account: Account?
    private(set) var error: String?
    private(set) var isLoading = false
    private(set) var workspace: WorkspaceSnapshot?
    private(set) var workspaceError: String?
    private(set) var isLoadingWorkspaces = false
    private(set) var switchingTo: Organization?
    private var workspaceRequest = 0
    private var runnersRequest = 0
    let notifications: NotificationSettingsModel

    private let service: any AvenService
    /// Set when the app talks to a real server; it owns the session.
    private let remote: RemoteAvenService?

    init(
        service: any AvenService, remote: RemoteAvenService?,
        notifications: NotificationSettingsModel = NotificationSettingsModel()
    ) {
        self.service = service
        self.remote = remote
        self.notifications = notifications
    }

    /// Only a real server has a session to end; the mock host has none.
    var canSignOut: Bool { remote != nil }

    var workspaceNameInHeader: String? {
        guard let workspace, workspace.organizations.count > 1 else { return nil }
        return workspace.active?.name
    }

    func load() async {
        runnersRequest += 1
        let request = runnersRequest
        isLoading = true
        defer { if request == runnersRequest { isLoading = false } }
        async let accountRequest: Account? = { try? await service.account() }()
        do {
            let loadedRunners = try await service.runners()
            let loadedAccount = await accountRequest
            guard request == runnersRequest, !Task.isCancelled else { return }
            runners = loadedRunners
            error = nil
            account = loadedAccount
        } catch {
            guard request == runnersRequest, !Task.isCancelled, !(error is CancellationError) else { return }
            self.error = (error as? AvenError)?.message ?? AvenError.unknown.message
        }
    }

    func loadWorkspaces() async {
        guard switchingTo == nil else { return }
        workspaceRequest += 1
        let request = workspaceRequest
        isLoadingWorkspaces = true
        defer { if request == workspaceRequest { isLoadingWorkspaces = false } }
        do {
            let snapshot = try await service.workspaces()
            guard request == workspaceRequest, !Task.isCancelled else { return }
            workspace = snapshot
            workspaceError = nil
        } catch let error as AvenError where error == .unsupported {
            // Services without workspace support have no picker.
        } catch {
            guard request == workspaceRequest, !Task.isCancelled, !(error is CancellationError) else { return }
            workspaceError = "Couldn’t load workspaces. Try again."
        }
    }

    func switchWorkspace(to organization: Organization) async -> Bool {
        guard let workspace, workspace.activeID != organization.id, switchingTo == nil,
            workspace.organizations.contains(organization)
        else { return false }
        workspaceRequest += 1
        let request = workspaceRequest
        isLoadingWorkspaces = false
        workspaceError = nil
        switchingTo = organization
        defer { if request == workspaceRequest { switchingTo = nil } }
        do {
            try await service.setActiveOrganization(organization.id)
            guard request == workspaceRequest else { return false }
            self.workspace?.activeID = organization.id
            runnersRequest += 1
            runners = []
            error = nil
            isLoading = false
            return true
        } catch {
            guard request == workspaceRequest, !(error is CancellationError) else { return false }
            workspaceError = "Couldn’t switch to \(organization.name). \((error as? AvenError)?.message ?? AvenError.unknown.message)"
            return false
        }
    }

    func resetWorkspaces() {
        workspaceRequest += 1
        workspace = nil
        switchingTo = nil
        isLoadingWorkspaces = false
        workspaceError = nil
    }

    /// Ends the session on the server and here; the caller then shows the signed-out state.
    func signOut() async {
        await remote?.signOut()
        resetWorkspaces()
        runnersRequest += 1
        runners = []
        account = nil
        isLoading = false
    }
}
