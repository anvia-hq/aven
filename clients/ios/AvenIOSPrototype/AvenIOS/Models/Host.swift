import Foundation

/// Connection state of the Aven server, as surfaced on the Threads header (PRD v0.2 F-02).
enum HostConnectionState: String, Sendable, Hashable, CaseIterable {
    case online
    case connecting
    case offline
    case authExpired
    case incompatible
}

/// The Aven server (control plane) this iPhone is signed in to.
struct Host: Identifiable, Sendable, Hashable {
    let id: String
    /// The server's address or name, e.g. "aven.example.com".
    var name: String
    var connectionState: HostConnectionState
    var lastSeenAt: Date?
    /// Load of the busiest online runner, when one reports it.
    var metrics: HostMetrics? = nil
    /// Server version (`/platform/config.version`), when the server reports it.
    var version: String? = nil
    var onlineRunnerCount: Int = 0
    var runnerCount: Int = 0
    /// Where the web app lives: the server's own address.
    var webURL: URL? = nil
}

/// A machine that runs agents for the organization (Aven "runtime"/"runner"): a laptop, a VM,
/// or an Aven Cloud sandbox template (PRD v0.2 F-04).
struct Runner: Identifiable, Sendable, Hashable {
    let id: String
    var name: String
    var isOnline: Bool
    var isCloud: Bool = false
    /// Latest load the runner reported, while it is online.
    var metrics: HostMetrics? = nil
    var lastSeenAt: Date? = nil
    /// When `metrics` was reported; `nil` when unknown (treated as current).
    var metricsReportedAt: Date? = nil

    /// A load report older than a minute is stale, as on the web: shown dimmed, never as current.
    static let staleAfter: TimeInterval = 60

    func hasStaleMetrics(now: Date) -> Bool {
        guard metrics != nil, let metricsReportedAt else { return false }
        return now.timeIntervalSince(metricsReportedAt) > Self.staleAfter
    }

    /// Load that is current enough to show as current.
    func currentMetrics(now: Date) -> HostMetrics? { hasStaleMetrics(now: now) ? nil : metrics }
}

/// The signed-in person (`/auth/get-session` `user`).
struct Account: Sendable, Hashable {
    var name: String?
    var email: String
}

/// Host load, each value 0...1.
struct HostMetrics: Sendable, Hashable {
    var cpu: Double
    var memory: Double
    var disk: Double
}
