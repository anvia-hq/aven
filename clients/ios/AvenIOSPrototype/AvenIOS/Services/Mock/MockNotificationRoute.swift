#if DEBUG
import Foundation

enum MockNotificationRoute: String {
    case thread
    case duplicate
    case otherProfile
    case otherWorkspace
    case signedOut
    case missingProfile
    case unavailable
    case denied

    var route: NotificationRoute {
        let profileID: URL
        switch self {
        case .otherProfile: profileID = URL(string: "https://studio.example.com/api")!
        case .signedOut: profileID = URL(string: "https://lab.example.com/api")!
        case .missingProfile: profileID = URL(string: "https://removed.example.com/api")!
        default: profileID = URL(string: "https://aven.example.com/api")!
        }
        let threadID: String
        switch self {
        case .duplicate: threadID = MockFixtures.SessionID.stagingDeploy
        case .otherProfile: threadID = MockFixtures.SessionID.landingCopy
        case .otherWorkspace: threadID = "s-studio-release"
        case .unavailable: threadID = "missing-thread"
        default: threadID = MockFixtures.SessionID.authRefresh
        }
        return NotificationRoute(
            eventID: rawValue, profileID: profileID,
            workspaceID: (self == .otherWorkspace ? MockFixtures.studioWorkspace : MockFixtures.personalWorkspace).id,
            threadID: threadID)
    }

    @MainActor
    func resolve(
        _ route: NotificationRoute, profiles: ServerProfilesViewModel
    ) async -> Result<NotificationDestination, NotificationRouteFailure> {
        do {
            try await Task.sleep(for: .seconds(7))
            guard let entry = profiles.entry(for: route.profileID) else { return .failure(.missingProfile) }
            guard entry.profile.status != .authExpired else { return .failure(.signInRequired) }
            let service = entry.container.avenService
            let workspace = try await service.workspaces()
            if self == .denied {
                if workspace.activeID == route.workspaceID {
                    await (service as? MockAvenService)?.revokeMockThreadAccess(route.threadID)
                }
                return .failure(.denied)
            }
            guard workspace.organizations.contains(where: { $0.id == route.workspaceID }) else { return .failure(.denied) }
            if workspace.activeID != route.workspaceID {
                try await service.setActiveOrganization(route.workspaceID)
            }
            let snapshot = try await service.sessions()
            guard !snapshot.isFromCache, snapshot.scope?.organizationID == route.workspaceID else { return .failure(.denied) }
            guard let thread = snapshot.sessions.first(where: { $0.id == route.threadID }) else { return .failure(.unavailable) }
            _ = try await service.thread(for: thread.id)
            try Task.checkCancellation()
            if profiles.activeID != route.profileID { await profiles.select(entry.profile) }
            guard profiles.activeID == route.profileID else { return .failure(.unavailable) }
            return .success(.init(profileID: route.profileID, contextRevision: profiles.contextRevision, thread: thread))
        } catch let error as AvenError where error == .signedOut || error == .sessionExpired {
            return .failure(.signInRequired)
        } catch {
            return .failure(.unavailable)
        }
    }
}
#endif
