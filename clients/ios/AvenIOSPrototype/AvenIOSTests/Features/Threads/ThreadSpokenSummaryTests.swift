import Foundation
import Testing

@testable import AvenIOS

@Suite("ThreadSpokenSummary")
struct ThreadSpokenSummaryTests {
    private let now = referenceDate

    @Test func idleRowReadsTitleStatusProjectAgeThenPullRequestAndRunner() {
        var idle = session("i", title: "Update landing copy", project: "aven-landing-page", status: .idle, secondsAgo: 300)
        idle.pullRequest = PullRequestRef(number: 24, url: URL(string: "https://example.com/pull/24")!, state: .merged)
        idle.runnerName = "build-box"
        #expect(
            ThreadSpokenSummary.description(for: idle, now: now)
                == "Update landing copy, Idle, project aven-landing-page, 5 minutes ago, pull request 24 merged, on build-box")
    }

    @Test func runningRowEndsWithTheLiveStepButNeverItsTarget() {
        var running = session("r", title: "Add rate limiter", status: .running, secondsAgo: 0)
        running.runStartedAt = now.addingTimeInterval(-75)
        running.recentSteps = [
            AgentStep(id: "s", kind: .tool, label: "Running the test suite", detail: "12/40", isLive: true, target: "pnpm test")
        ]
        let text = ThreadSpokenSummary.description(for: running, now: now)
        #expect(text.hasPrefix("Add rate limiter, Running, project aven-desktop"))
        #expect(text.hasSuffix("now Running the test suite, 12/40"))
        #expect(!text.contains("pnpm test"))
    }

    @Test func waitingRowEndsWithTheQuestion() {
        var waiting = session("w", title: "Fix auth refresh", status: .needsInput, secondsAgo: 60)
        waiting.pendingQuestion = "Rotate the refresh token on every request?"
        #expect(ThreadSpokenSummary.description(for: waiting, now: now).hasSuffix("Asks: Rotate the refresh token on every request?"))

        waiting.pendingKind = .secret
        waiting.pendingQuestion = "STAGING_DEPLOY_TOKEN"
        #expect(ThreadSpokenSummary.description(for: waiting, now: now).hasSuffix("Needs a secret: STAGING_DEPLOY_TOKEN"))
    }

    @Test func failedForkSaysSoAndReadsTheError() {
        var failed = session("f", title: "Retry fetch", status: .failed, secondsAgo: 3600, parent: "p")
        failed.lastEventSummary = "No provider is configured"
        let text = ThreadSpokenSummary.description(for: failed, now: now)
        #expect(text.hasPrefix("Retry fetch, fork, Failed, project aven-desktop, 1 hour ago"))
        #expect(text.hasSuffix("error: No provider is configured"))
    }
}
