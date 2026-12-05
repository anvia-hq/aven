import Foundation

/// Persists unread thread IDs separately for each server, viewer and workspace.
struct UnreadThreadStore {
    let defaults: UserDefaults

    func load(for scope: ThreadListScope) -> Set<String> {
        Set(defaults.stringArray(forKey: key(for: scope)) ?? [])
    }

    func save(_ ids: Set<String>, for scope: ThreadListScope) {
        defaults.set(ids.sorted(), forKey: key(for: scope))
    }

    private func key(for scope: ThreadListScope) -> String {
        "aven.threads.unread." + [scope.server, scope.viewerID, scope.organizationID ?? ""].joined(separator: "\n")
    }
}
