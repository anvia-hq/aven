import Foundation

extension MockFixtures {
    /// Two more threads that wait on the person: several questions at once (F-21), and a
    /// secret on a teammate's thread that only its creator can provide (F-22).
    static func moreWaitingSessions(now: Date) -> [SessionSummary] {
        func ago(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(-seconds) }
        return [
            SessionSummary(
                id: SessionID.cacheLayer,
                title: "Cache fetch results",
                projectId: "p-agents",
                projectName: "aven-agents",
                status: .needsInput,
                lastEventSummary: "Asks: Where should the cache live? (+2 more)",
                updatedAt: ago(25 * 60),
                pendingInputCount: 1,
                lastSequence: 17,
                runStartedAt: ago(31 * 60),
                modelName: "sonnet-5.5",
                reasoningEffort: "medium",
                tokenCount: 14_300,
                pendingQuestion: "Where should the cache live?",
                pendingKind: .question,
                branch: "aven/52d0b7e1",
                runnerName: "MacBook Pro"
            ),
            SessionSummary(
                id: SessionID.webhookKey,
                title: "Verify billing webhooks",
                projectId: "p-landing",
                projectName: "aven-landing-page",
                status: .needsInput,
                lastEventSummary: "Needs a secret: WEBHOOK_SIGNING_KEY",
                updatedAt: ago(40 * 60),
                pendingInputCount: 1,
                lastSequence: 6,
                runStartedAt: ago(44 * 60),
                modelName: "sonnet-5.5",
                reasoningEffort: "medium",
                tokenCount: 6_100,
                pendingQuestion: "WEBHOOK_SIGNING_KEY",
                pendingKind: .secret,
                branch: "aven/0b6e93cd",
                runnerName: "Aven Cloud",
                // Shared by a teammate: only they can provide the secret.
                creatorName: "Sam Rivera",
                isCreatedByViewer: false
            ),
        ]
    }
}
