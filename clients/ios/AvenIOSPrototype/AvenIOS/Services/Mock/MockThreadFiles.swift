struct MockThreadFiles {
    static let unicodeName = "Résumé – 日本語 release checklist and migration notes.md"
    private static let longLine =
        "Résumé · 日本語 · "
        + String(repeating: "Check formatting, migration notes, and compatibility before publishing. ", count: 4)
        + "End of the long line."
    private static let entries = (1...400).map { "Release checklist item \($0): reviewed." }

    private var recoveredThreads: Set<String> = []

    mutating func contents(sessionId: String, path: String) throws -> ThreadFolderContents {
        if sessionId == MockFixtures.SessionID.stagingDeploy { return .runnerUnavailable }
        switch path {
        case "" where sessionId == MockFixtures.SessionID.webhookKey:
            return .available([.init(name: "docs", kind: .directory), .init(name: "README.md", kind: .file)])
        case "":
            let folders = [
                "docs", "examples", "fixtures", "generated", "integration", "locales", "packages", "patches", "plugins",
                "resources", "scripts", "src", "templates", "tests", "tools", "vendor", "web", "workspace-notes",
            ]
            return .available(folders.map { .init(name: $0, kind: .directory) } + [.init(name: "README.md", kind: .file)])
        case "docs":
            return .available([
                .init(name: "Design notes #1+?", kind: .directory),
                .init(name: "empty", kind: .directory),
                .init(name: "diagram.png", kind: .file),
                .init(name: "empty.txt", kind: .file),
                .init(name: "missing.txt", kind: .file),
                .init(name: "runner-notes.txt", kind: .file),
                .init(name: Self.unicodeName, kind: .file),
            ])
        case "docs/Design notes #1+?":
            if recoveredThreads.insert(sessionId).inserted { throw AvenError.unknown }
            return .available([.init(name: "index.md", kind: .file)])
        case "workspace-notes":
            return .available([.init(name: "handoff.md", kind: .file)])
        default:
            return .available([])
        }
    }

    static func file(path: String) -> ThreadFileContents {
        switch path {
        case "README.md":
            return .text("# Workspace\n\nProject notes and setup instructions.", truncated: false)
        case "workspace-notes/handoff.md":
            return .text((["# Workspace handoff", "", longLine] + entries).joined(separator: "\n"), truncated: false)
        case "docs/\(unicodeName)":
            return .text((["# Release checklist", "", longLine] + entries).joined(separator: "\n"), truncated: true)
        case "docs/diagram.png": return .binary
        case "docs/empty.txt": return .text("", truncated: false)
        case "docs/runner-notes.txt": return .runnerUnavailable
        case "docs/Design notes #1+?/index.md":
            return .text("# Design notes\n\nReview the release checklist.", truncated: false)
        default: return .missing
        }
    }
}

extension MockAvenService {
    func threadFiles(sessionId: String, path: String) async throws -> ThreadFolderContents {
        _ = try await reachableSession(sessionId)
        return try fileFixtures.contents(sessionId: sessionId, path: path)
    }

    func threadFile(sessionId: String, path: String) async throws -> ThreadFileContents {
        _ = try await reachableSession(sessionId)
        if sessionId == MockFixtures.SessionID.stagingDeploy { return .runnerUnavailable }
        return MockThreadFiles.file(path: path)
    }
}

extension MockAvenService {
    func searchThreadFiles(sessionId: String, query: String) async throws -> ThreadFolderContents {
        _ = try await reachableSession(sessionId)
        if sessionId == MockFixtures.SessionID.settingsMigration { return .runnerUnavailable }
        let paths: [ThreadFileEntry] = [
            .init(name: "docs", kind: .directory),
            .init(name: "src", kind: .directory),
            .init(name: "README.md", kind: .file),
            .init(name: "docs/\(MockThreadFiles.unicodeName)", kind: .file),
            .init(name: "docs/diagram.png", kind: .file),
            .init(name: "src/cache.ts", kind: .file),
        ]
        if query.isEmpty { return .available(paths.filter { !$0.name.contains("/") }) }
        if query.hasSuffix("/") { return .available(paths.filter { $0.name.hasPrefix(query) }) }
        return .available(paths.filter { $0.name.localizedCaseInsensitiveContains(query) })
    }
}
