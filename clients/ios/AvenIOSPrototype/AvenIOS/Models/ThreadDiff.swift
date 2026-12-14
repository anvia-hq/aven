import Foundation

/// Which changes a thread's diff shows (Aven `DIFF_SCOPES`).
enum DiffScope: String, CaseIterable, Sendable, Hashable, Identifiable {
    /// The latest run's changes.
    case turn
    /// Everything the thread changed.
    case all
    /// What is not pushed or in a pull request yet.
    case unshipped

    var id: String { rawValue }

    var label: String {
        switch self {
        case .turn: "Turn"
        case .all: "All"
        case .unshipped: "Unshipped"
        }
    }
}

/// A thread's changes (`GET /threads/:id/diff`), parsed from the unified patch.
struct ThreadDiff: Sendable, Hashable {
    var files: [DiffFile]
    /// The server cut a very large patch short.
    var truncated: Bool
    var branch: String?

    var additions: Int { files.reduce(0) { $0 + $1.additions } }
    var deletions: Int { files.reduce(0) { $0 + $1.deletions } }
}

struct DiffFile: Identifiable, Sendable, Hashable {
    enum Status: String, Sendable, Hashable {
        case added, modified, deleted, renamed
    }

    var path: String
    var oldPath: String?
    var status: Status
    var binary: Bool
    var additions: Int
    var deletions: Int
    var hunks: [DiffHunk]

    var id: String { path }
}

struct DiffHunk: Sendable, Hashable {
    /// The `@@ -a,b +c,d @@` line.
    var header: String
    var rows: [DiffRow]
}

struct DiffRow: Sendable, Hashable {
    enum Kind: String, Sendable, Hashable {
        case add, del, ctx
    }

    var kind: Kind
    var oldNo: Int?
    var newNo: Int?
    var text: String
}
