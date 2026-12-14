import Foundation

// Fixture prose and step labels read best on one line each.
// swiftlint:disable line_length

/// Fixture data modelled on an organization on an Aven server with a few projects.
/// Model names, token counts and steps are synthetic demo values.
enum MockFixtures {
    enum SessionID {
        static let authRefresh = "s-auth-refresh"
        static let rateLimiter = "s-rate-limiter"
        static let settingsMigration = "s-settings-sqlite"
        static let changelog = "s-changelog"
        static let landingCopy = "s-landing-copy"
        static let terminalHighlight = "s-terminal-highlight"
        static let fileTree = "s-file-tree"
        static let webFetch = "s-web-fetch"
        static let webFetchRetry = "s-web-fetch-retry"
        static let stagingDeploy = "s-staging-deploy"
        static let cacheLayer = "s-cache-layer"
        static let webhookKey = "s-webhook-key"
        static let readmeBadges = "s-readme-badges"
        static let bunUpgrade = "s-bun-upgrade"
        static let onboardingCopy = "s-onboarding-copy"
    }

    static let projects: [ProjectRef] = [
        ProjectRef(id: "p-desktop", name: "aven-desktop", runnerId: "r-macbook"),
        ProjectRef(id: "p-agents", name: "aven-agents", runnerId: "r-macbook"),
        ProjectRef(id: "p-landing", name: "aven-landing-page", runnerId: "r-cloud"),
        ProjectRef(id: "p-sandbox", name: "aven-sandbox", runnerId: "r-macbook"),
    ]

    static func host(state: HostConnectionState, now: Date) -> Host {
        Host(
            id: "https://aven.example.com/api",
            name: "aven.example.com",
            connectionState: state,
            lastSeenAt: state == .online ? now : now.addingTimeInterval(-25 * 60),
            metrics: state == .online ? HostMetrics(cpu: 0.12, memory: 0.21, disk: 0.55) : nil,
            version: "0.42.0",
            onlineRunnerCount: state == .online ? 2 : 0,
            runnerCount: 3,
            webURL: URL(string: "https://aven.example.com")
        )
    }

    /// Synthetic demo account.
    static let account = Account(name: "Demo User", email: "demo@example.com")

    static func runners(now: Date) -> [Runner] {
        [
            Runner(id: "r-macbook", name: "MacBook Pro", isOnline: true, metrics: HostMetrics(cpu: 0.12, memory: 0.21, disk: 0.55)),
            // Online, but its last load report is five minutes old: shown as stale.
            Runner(
                id: "r-build", name: "build-box", isOnline: true, metrics: HostMetrics(cpu: 0.64, memory: 0.48, disk: 0.31),
                metricsReportedAt: now.addingTimeInterval(-5 * 60)),
            Runner(id: "r-cloud", name: "Aven Cloud", isOnline: false, isCloud: true, lastSeenAt: now.addingTimeInterval(-3 * 3600)),
        ]
    }

    /// At least one session per status, including PRD v0.2 §4 scenarios: "Fix auth refresh" waits on
    /// a question, "Deploy preview to staging" on a secret. One long literal list (hence the length).
    static func sessions(now: Date) -> [SessionSummary] { // swiftlint:disable:this function_body_length
        func ago(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(-seconds) }

        return moreWaitingSessions(now: now) + [
            SessionSummary(
                id: SessionID.authRefresh,
                title: "Fix auth refresh",
                projectId: "p-desktop",
                projectName: "aven-desktop",
                status: .needsInput,
                lastEventSummary: "Asks: Rotate the refresh token on every request?",
                updatedAt: ago(120),
                pendingInputCount: 1,
                lastSequence: 42,
                runStartedAt: ago(18 * 60),
                modelName: "sonnet-5.5",
                reasoningEffort: "medium",
                tokenCount: 23_900,
                recentSteps: [
                    AgentStep(
                        id: "auth-1", kind: .tool, label: "read_file", detail: "84ms", isLive: false, target: "src/auth/refresh.ts",
                        toolName: "read_file"),
                    AgentStep(
                        id: "auth-2", kind: .generation, label: "sonnet-5.5 · compare token strategies", detail: "2.31s", isLive: false),
                    AgentStep(
                        id: "auth-3", kind: .question, label: "Rotate the refresh token on every request?", detail: "waiting", isLive: true),
                ],
                pendingQuestion: "Rotate the refresh token on every request?",
                pendingKind: .question,
                branch: "aven/1aef3101",
                runnerName: "MacBook Pro"
            ),
            SessionSummary(
                id: SessionID.stagingDeploy,
                title: "Deploy preview to staging",
                projectId: "p-landing",
                projectName: "aven-landing-page",
                status: .needsInput,
                lastEventSummary: "Needs a secret: STAGING_DEPLOY_TOKEN",
                updatedAt: ago(7 * 60),
                pendingInputCount: 1,
                lastSequence: 9,
                runStartedAt: ago(12 * 60),
                modelName: "sonnet-5.5",
                reasoningEffort: "medium",
                tokenCount: 8_200,
                pendingQuestion: "STAGING_DEPLOY_TOKEN",
                pendingKind: .secret,
                branch: "aven/7c19e0a2",
                runnerName: "Aven Cloud"
            ),
            SessionSummary(
                id: SessionID.rateLimiter,
                title: "Add rate limiter to web fetch tool",
                projectId: "p-agents",
                projectName: "aven-agents",
                status: .running,
                lastEventSummary: "exec_command pnpm test",
                updatedAt: ago(30),
                pendingInputCount: 0,
                lastSequence: 17,
                runStartedAt: ago(9 * 60 + 12),
                modelName: "sonnet-5.5",
                reasoningEffort: "medium",
                tokenCount: 18_400,
                recentSteps: [
                    AgentStep(id: "rate-1", kind: .generation, label: "sonnet-5.5 · plan limiter", detail: "1.04s", isLive: false),
                    AgentStep(
                        id: "rate-2", kind: .tool, label: "Editing the fetch tool", detail: "0.3s", isLive: false,
                        target: "src/tools/fetch.ts", toolName: "apply_patch"),
                    AgentStep(
                        id: "rate-3", kind: .tool, label: "Running the test suite", detail: "12/40", isLive: true, progress: 0.3,
                        target: "pnpm test", toolName: "exec_command"),
                ],
                branch: "aven/d3df9a69",
                pullRequest: PullRequestRef(
                    number: 31, url: URL(string: "https://github.com/anvia-hq/aven-agents/pull/31")!, state: .draft),
                runnerName: "MacBook Pro"
            ),
            SessionSummary(
                id: SessionID.settingsMigration,
                title: "Migrate settings file to SQLite",
                projectId: "p-desktop",
                projectName: "aven-desktop",
                status: .running,
                lastEventSummary: "sonnet-5.5 · writing migration",
                updatedAt: ago(5 * 60),
                pendingInputCount: 0,
                lastSequence: 88,
                runStartedAt: ago(41 * 60 + 3),
                modelName: "sonnet-5.5",
                reasoningEffort: "medium",
                tokenCount: 52_100,
                recentSteps: [
                    AgentStep(
                        id: "set-1", kind: .tool, label: "read_file", detail: "96ms", isLive: false, target: "packages/db/src/schema.ts",
                        toolName: "read_file"),
                    AgentStep(id: "set-2", kind: .generation, label: "sonnet-5.5 · writing migration", detail: "streaming", isLive: true),
                ],
                branch: "aven/b74a0521",
                runnerName: "build-box"
            ),
            SessionSummary(
                id: SessionID.changelog,
                title: "Generate changelog page",
                projectId: "p-landing",
                projectName: "aven-landing-page",
                status: .notStarted,
                lastEventSummary: "Waiting to start",
                updatedAt: ago(10),
                pendingInputCount: 0,
                lastSequence: 1,
                modelName: "sonnet-5.5"
            ),
            SessionSummary(
                id: SessionID.landingCopy,
                title: "Tighten landing page copy",
                projectId: "p-landing",
                projectName: "aven-landing-page",
                status: .idle,
                lastEventSummary: "Done · 4 files changed",
                updatedAt: ago(60 * 60),
                pendingInputCount: 0,
                lastSequence: 63,
                branch: "aven/4b2531d6",
                pullRequest: PullRequestRef(
                    number: 24, url: URL(string: "https://github.com/anvia-hq/aven-landing-page/pull/24")!, state: .merged),
                runnerName: "build-box"
            ),
            SessionSummary(
                id: SessionID.terminalHighlight,
                title: "Real syntax highlighting in terminal previews",
                projectId: "p-desktop",
                projectName: "aven-desktop",
                status: .idle,
                lastEventSummary: "Done · 7 files changed",
                updatedAt: ago(26 * 60 * 60),
                pendingInputCount: 0,
                lastSequence: 140
            ),
            SessionSummary(
                id: SessionID.fileTree,
                title: "Fix file tree resizing",
                projectId: "p-desktop",
                projectName: "aven-desktop",
                status: .idle,
                lastEventSummary: "Stopped from the web",
                updatedAt: ago(2 * 24 * 60 * 60),
                pendingInputCount: 0,
                lastSequence: 31,
                creatorName: "Sam",
                isCreatedByViewer: false
            ),
            SessionSummary(
                id: SessionID.readmeBadges,
                title: "Tidy the README badges",
                projectId: "p-landing",
                projectName: "aven-landing-page",
                status: .idle,
                lastEventSummary: "Done · 1 file changed",
                updatedAt: ago(12 * 24 * 60 * 60),
                pendingInputCount: 0,
                lastSequence: 9
            ),
            SessionSummary(
                id: SessionID.bunUpgrade,
                title: "Upgrade Bun to 1.4",
                projectId: "p-agents",
                projectName: "aven-agents",
                status: .idle,
                lastEventSummary: "Waiting on a Bun release",
                updatedAt: ago(5 * 24 * 60 * 60),
                pendingInputCount: 0,
                lastSequence: 6,
                state: .snoozed
            ),
            SessionSummary(
                id: SessionID.onboardingCopy,
                title: "Rewrite the onboarding copy",
                projectId: "p-landing",
                projectName: "aven-landing-page",
                status: .idle,
                lastEventSummary: "Done · 3 files changed",
                updatedAt: ago(45 * 24 * 60 * 60),
                pendingInputCount: 0,
                lastSequence: 17,
                state: .archived
            ),
            SessionSummary(
                id: SessionID.webFetch,
                title: "Add web search and fetch tools",
                projectId: "p-agents",
                projectName: "aven-agents",
                status: .failed,
                lastEventSummary: "Tests failed: 3 of 52",
                updatedAt: ago(3 * 60 * 60),
                pendingInputCount: 0,
                lastSequence: 54,
                branch: "aven/3f8668f5",
                runnerName: "MacBook Pro"
            ),
            SessionSummary(
                id: SessionID.webFetchRetry,
                title: "Retry flaky fetch tests",
                projectId: "p-agents",
                projectName: "aven-agents",
                status: .idle,
                lastEventSummary: "Done · 2 files changed",
                updatedAt: ago(2 * 60 * 60),
                pendingInputCount: 0,
                lastSequence: 12,
                branch: "aven/retry-fetch-tests-with-updated-timeout-and-backoff-settings",
                pullRequest: PullRequestRef(
                    number: 32, url: URL(string: "https://github.com/anvia-hq/aven-agents/pull/32")!, state: .draft),
                parentSessionId: SessionID.webFetch,
                runnerName: "MacBook Pro"
            ),
        ]
    }

    /// Scripted live run for the "Add rate limiter" session: tests progress, the agent asks a
    /// question, the answer arrives, it writes the limiter and completes. Includes a duplicate
    /// delivery that must be ignored.
    static func liveScript(now: Date) -> [AgentEvent] {
        let id = SessionID.rateLimiter
        func at(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(seconds) }

        let progress = AgentEvent(
            eventId: "e-18",
            sequence: 18,
            sessionId: id,
            timestamp: at(2),
            kind: .stepAppended(
                AgentStep(
                    id: "rate-3", kind: .tool, label: "Running the test suite", detail: "40/40", isLive: true, progress: 1,
                    target: "pnpm test", toolName: "exec_command")
            )
        )

        return [
            progress,
            progress, // duplicate delivery after a reconnect — must not be applied twice
            AgentEvent(
                eventId: "e-19",
                sequence: 19,
                sessionId: id,
                timestamp: at(4),
                kind: .inputRequested(summary: "Asks: Use an in-memory or Redis-backed limiter?")
            ),
            AgentEvent(
                eventId: "e-19-item",
                sequence: 19,
                sessionId: id,
                timestamp: at(4),
                kind: .threadItemAppended(
                    ThreadItem(id: "rate-question", kind: .question("Use an in-memory or Redis-backed limiter?"), timestamp: at(4))
                )
            ),
            AgentEvent(
                eventId: "e-20",
                sequence: 20,
                sessionId: id,
                timestamp: at(6),
                kind: .inputResolved(summary: "Answered: in-memory")
            ),
            AgentEvent(
                eventId: "e-20-item",
                sequence: 20,
                sessionId: id,
                timestamp: at(6),
                kind: .threadItemAppended(
                    ThreadItem(id: "rate-answer", kind: .userMessage("In-memory is fine for now."), timestamp: at(6))
                )
            ),
            AgentEvent(
                eventId: "e-21",
                sequence: 21,
                sessionId: id,
                timestamp: at(8),
                kind: .stepAppended(
                    AgentStep(
                        id: "rate-4", kind: .generation, label: "sonnet-5.5 · write in-memory limiter", detail: "streaming", isLive: true)
                )
            ),
            AgentEvent(
                eventId: "e-22",
                sequence: 22,
                sessionId: id,
                timestamp: at(10),
                kind: .runCompleted(summary: "Done · 3 files changed")
            ),
            AgentEvent(
                eventId: "e-22-item",
                sequence: 22,
                sessionId: id,
                timestamp: at(10),
                kind: .threadItemAppended(
                    ThreadItem(
                        id: "rate-done",
                        kind: .agentMessage(
                            "Done. The limiter is **in-memory, per host**, 10 requests a minute by default. All 40 tests pass."),
                        timestamp: at(10)
                    )
                )
            ),
        ]
    }
}

// swiftlint:enable line_length
