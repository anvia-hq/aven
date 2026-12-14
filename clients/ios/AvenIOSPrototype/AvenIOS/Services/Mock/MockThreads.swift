import Foundation

// Fixture prose and step labels read best on one line each.
// swiftlint:disable line_length

/// Thread fixtures. The two sessions the demo opens most get hand-written threads; every other
/// session gets a short thread built from its summary. All values are synthetic demo data.
enum MockThreads {
    static func thread(for session: SessionSummary, hostOnline: Bool, now: Date) -> SessionThread {
        let items: [ThreadItem]
        let usage: TokenUsage
        let context: ContextUsage
        var tasks: [BackgroundTask] = []

        switch session.id {
        case MockFixtures.SessionID.authRefresh:
            items = authRefreshItems(now: now)
            usage = TokenUsage(input: 165_400, output: 5_200, cacheRead: 118_300, cacheWrite: 47_100, uncached: 10)
            context = ContextUsage(usedTokens: 47_400, windowTokens: 1_000_000)

        case MockFixtures.SessionID.rateLimiter:
            items = rateLimiterItems(session: session, now: now)
            usage = TokenUsage(input: 4_500_000, output: 43_500, cacheRead: 4_200_000, cacheWrite: 332_600, uncached: 150)
            context = ContextUsage(usedTokens: 91_700, windowTokens: 1_000_000)
            tasks = [
                BackgroundTask(id: "task-e2e", command: "bun run test:e2e", state: .running, detail: "Running for 8 minutes"),
                BackgroundTask(id: "task-playwright", command: "bunx playwright test", state: .exited(code: 1), detail: "56 minutes ago"),
            ]

        case MockFixtures.SessionID.stagingDeploy:
            items = genericItems(for: session)
            usage = TokenUsage(input: 64_000, output: 2_100, cacheRead: 40_000, cacheWrite: 8_000, uncached: 16_000)
            context = ContextUsage(usedTokens: 8_200, windowTokens: 1_000_000)
        default:
            items = genericItems(for: session)
            let tokens = session.tokenCount ?? 12_000
            usage = TokenUsage(input: tokens * 8, output: tokens / 4, cacheRead: tokens * 6, cacheWrite: tokens, uncached: 40)
            context = ContextUsage(usedTokens: tokens, windowTokens: 1_000_000)
        }

        return SessionThread(
            sessionId: session.id,
            items: items,
            environment: ThreadEnvironment(
                hostName: "MacBook Pro",
                isHostOnline: hostOnline,
                projectName: session.projectName,
                repository: "anvia-hq/\(session.projectName)",
                branch: session.branch
            ),
            context: context,
            usage: usage,
            limits: [
                UsageLimit(id: "five-hour", name: "5-hour", used: 0.78, resetsIn: "resets in 2h 39m"),
                UsageLimit(id: "weekly", name: "Weekly", used: 0.62, resetsIn: "resets in 1d 18h"),
            ],
            backgroundTasks: tasks,
            modelLabel: "Sonnet 5.5 Medium",
            pendingInput: session.status == .needsInput ? (handWrittenPending(for: session.id) ?? genericPending(for: session)) : nil,
            // A thread waiting for its first run shows the cloud sandbox being prepared.
            sandboxPhase: session.status == .notStarted ? .preparing : nil,
            // A long thread: 248 earlier messages, loaded 100 at a time (decision 0168).
            hiddenCount: session.id == MockFixtures.SessionID.settingsMigration ? earlierCount : 0
        )
    }

    // MARK: - Earlier messages

    static let earlierCount = 248

    /// The up to 100 messages before the first `hidden` ones, oldest first: the person and the
    /// agent taking turns, as a long thread would.
    static func earlierPage(before hidden: Int, now: Date) -> EarlierPage {
        let start = max(0, hidden - 100)
        let items = (start..<hidden).map { index in
            ThreadItem(
                id: "e-\(index)",
                kind: index.isMultiple(of: 2)
                    ? .userMessage("Step \(index / 2 + 1): carry on with the next settings table.")
                    : .agentMessage("Moved table \(index / 2 + 1) to SQLite and checked its rows."),
                timestamp: now.addingTimeInterval(-Double(hidden - index) * 60 - 3_600))
        }
        return EarlierPage(items: items, hidden: start)
    }

    // MARK: - What the agent waits on

    private static func handWrittenPending(for sessionId: String) -> PendingInput? {
        switch sessionId {
        case MockFixtures.SessionID.authRefresh:
            PendingInput(
                kind: .question,
                questions: [
                    InputQuestion(
                        id: "rotation",
                        text: "Rotate the refresh token on every request?",
                        choices: [
                            .init(label: "Every request", value: "Every request"),
                            .init(label: "Near expiry", value: "Near expiry"),
                        ],
                        allowsCustom: true
                    )
                ])
        case MockFixtures.SessionID.cacheLayer:
            PendingInput(
                kind: .question,
                questions: [
                    InputQuestion(
                        id: "store",
                        text: "Where should the cache live?",
                        choices: [.init(label: "In memory", value: "In memory"), .init(label: "Redis", value: "Redis")],
                        allowsCustom: false
                    ),
                    InputQuestion(id: "ttl", text: "How long should a cached page stay fresh?"),
                    InputQuestion(
                        id: "scope",
                        text: "Cache per user or for everyone?",
                        choices: [.init(label: "Per user", value: "Per user"), .init(label: "Everyone", value: "Everyone")]
                    ),
                ])
        case MockFixtures.SessionID.stagingDeploy:
            PendingInput(
                kind: .secret,
                questions: [
                    InputQuestion(id: "STAGING_DEPLOY_TOKEN", text: "Token for the staging deploy API")
                ])
        case MockFixtures.SessionID.webhookKey:
            PendingInput(
                kind: .secret,
                questions: [InputQuestion(id: "WEBHOOK_SIGNING_KEY", text: "Signing key for the billing webhook")])
        default:
            nil
        }
    }

    // MARK: - Hand-written threads

    private static func authRefreshItems(now: Date) -> [ThreadItem] {
        func at(_ minutesAgo: Double) -> Date { now.addingTimeInterval(-minutesAgo * 60) }
        return [
            ThreadItem(
                id: "auth-prompt",
                kind: .userMessage("Users get logged out after an hour. Find out why the refresh flow fails and fix it, with a test."),
                timestamp: at(18)
            ),
            ThreadItem(
                id: "auth-activity-1",
                kind: .activity(
                    summary: "Ran 2 commands",
                    steps: [
                        AgentStep(
                            id: "auth-1", kind: .tool, label: "read_file", detail: "84ms", isLive: false, target: "src/auth/refresh.ts",
                            toolName: "read_file"),
                        AgentStep(
                            id: "auth-1b", kind: .tool, label: "exec_command", detail: "0.2s", isLive: false, target: "rg refreshToken",
                            toolName: "exec_command"),
                    ]),
                timestamp: at(17)
            ),
            ThreadItem(
                id: "auth-finding",
                kind: .agentMessage(
                    "Found it. `refreshToken()` keeps the old token after the server rotates it, so the second refresh is rejected and the session ends."
                ),
                timestamp: at(16)
            ),
            ThreadItem(
                id: "auth-options",
                kind: .agentMessage(
                    "The provider docs allow both. **Rotating on every request** is the safest default but doubles writes to the token table. **Rotating near expiry** keeps writes flat."
                ),
                timestamp: at(3)
            ),
            ThreadItem(
                id: "auth-activity-2",
                kind: .activity(
                    summary: "1 generation",
                    steps: [
                        AgentStep(
                            id: "auth-2", kind: .generation, label: "sonnet-5.5 · compare token strategies", detail: "2.31s", isLive: false)
                    ]),
                timestamp: at(2.5)
            ),
            ThreadItem(id: "auth-meta", kind: .meta("47.4K / 1M (5%)"), timestamp: at(2)),
            ThreadItem(id: "auth-question", kind: .question("Rotate the refresh token on every request?"), timestamp: at(2)),
        ]
    }

    private static func rateLimiterItems(session: SessionSummary, now: Date) -> [ThreadItem] {
        func at(_ minutesAgo: Double) -> Date { now.addingTimeInterval(-minutesAgo * 60) }
        let finished = session.recentSteps.filter { !$0.isLive }
        let live = session.recentSteps.filter(\.isLive)
        var items = [
            ThreadItem(
                id: "rate-prompt",
                kind: .userMessage("Add a rate limiter to the web fetch tool. Per host, 10 requests a minute by default."),
                timestamp: at(9.5)
            ),
            ThreadItem(
                id: "rate-activity-1",
                kind: .activity(summary: ThreadEventReducer.summary(for: finished), steps: finished),
                timestamp: at(8)
            ),
            ThreadItem(id: "rate-artifacts", kind: .artifacts(MockArtifacts.forRateLimiter), timestamp: at(3)),
            ThreadItem(
                id: "rate-plan",
                kind: .agentMessage("Added a token bucket per host in `src/tools/fetch.ts`. Running the test suite now."),
                timestamp: at(2)
            ),
        ]
        if !live.isEmpty {
            items.append(
                ThreadItem(
                    id: "rate-activity-2", kind: .activity(summary: ThreadEventReducer.summary(for: live), steps: live), timestamp: at(1)))
        }
        return items
    }

    // MARK: - Generic thread from a summary

    private static func genericPending(for session: SessionSummary) -> PendingInput {
        let text = session.pendingQuestion ?? SessionEventReducer.question(from: session.lastEventSummary)
        return PendingInput(kind: session.pendingKind, questions: [InputQuestion(id: "q-\(session.id)", text: text)])
    }

    private static func genericItems(for session: SessionSummary) -> [ThreadItem] {
        var items = [
            ThreadItem(id: "\(session.id)-prompt", kind: .userMessage(session.title), timestamp: session.runStartedAt ?? session.updatedAt)
        ]
        if !session.recentSteps.isEmpty {
            items.append(
                ThreadItem(
                    id: "\(session.id)-activity",
                    kind: .activity(summary: ThreadEventReducer.summary(for: session.recentSteps), steps: session.recentSteps),
                    timestamp: session.updatedAt
                ))
        }
        switch session.status {
        case .notStarted:
            break
        case .running:
            items.append(ThreadItem(id: "\(session.id)-progress", kind: .agentMessage("Working on it."), timestamp: session.updatedAt))
        case .needsInput:
            items.append(
                ThreadItem(
                    id: "\(session.id)-question",
                    kind: .question(session.pendingQuestion ?? SessionEventReducer.question(from: session.lastEventSummary)),
                    timestamp: session.updatedAt
                ))
        case .idle:
            items.append(
                ThreadItem(id: "\(session.id)-result", kind: .agentMessage(session.lastEventSummary), timestamp: session.updatedAt))
        case .failed:
            items.append(ThreadItem(id: "\(session.id)-failure", kind: .failure(session.lastEventSummary), timestamp: session.updatedAt))
        }
        return items
    }
}

// swiftlint:enable line_length
