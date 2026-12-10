struct ThreadFileEntry: Identifiable, Equatable, Sendable {
    enum Kind: Sendable {
        case directory
        case file
    }

    let name: String
    let kind: Kind

    var id: String { name }
}

enum ThreadFolderContents: Sendable {
    case available([ThreadFileEntry])
    case runnerUnavailable
}

enum ThreadFileContents: Sendable {
    case text(String, truncated: Bool)
    case binary
    case missing
    case runnerUnavailable
}
