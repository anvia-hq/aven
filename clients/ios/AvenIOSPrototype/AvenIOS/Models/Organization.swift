struct Organization: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
}

struct WorkspaceSnapshot: Equatable, Sendable {
    let organizations: [Organization]
    var activeID: String?

    var active: Organization? { organizations.first { $0.id == activeID } }
}
