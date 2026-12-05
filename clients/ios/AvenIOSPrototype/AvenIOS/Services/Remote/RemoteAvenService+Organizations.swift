import Foundation

struct WireAuthSession: Decodable, Sendable {
    struct Session: Decodable, Sendable {
        let activeOrganizationId: String?
    }

    let session: Session?
    let user: WireUser?
}

extension RemoteAvenService {
    func requireCurrent(_ generation: Int) throws {
        guard isCurrent(generation) else { throw CancellationError() }
    }

    func workspaces() async throws -> WorkspaceSnapshot {
        guard let (client, generation) = currentClient() else { throw AvenError.signedOut }
        do {
            async let session = client.authSession()
            async let organizations = client.organizations()
            let snapshot = try await WorkspaceSnapshot(organizations: organizations, activeID: session?.session?.activeOrganizationId)
            try requireCurrent(generation)
            return snapshot
        } catch {
            try requireCurrent(generation)
            throw mapped(error)
        }
    }

    func setActiveOrganization(_ organizationID: String) async throws {
        guard let (client, generation) = currentClient() else { throw AvenError.signedOut }
        do {
            try await client.setActiveOrganization(organizationID)
        } catch let error as URLError {
            // If the response was lost, check whether the server applied the switch.
            let activeID = try? await client.authSession()?.session?.activeOrganizationId
            try requireCurrent(generation)
            guard activeID == organizationID else { throw mapped(error) }
        } catch {
            try requireCurrent(generation)
            throw mapped(error)
        }
        try requireCurrent(generation)
        invalidateWorkspace()
    }
}
