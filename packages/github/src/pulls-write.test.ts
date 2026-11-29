import { generateKeyPairSync } from "node:crypto";
import { describe, expect, test } from "bun:test";

import { GithubClient } from "./client";
import { shapeOpenPullQueue } from "./detail";

const { privateKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const SIGNING_KEY = privateKey.export({ type: "pkcs8", format: "pem" }).toString();

const TEST_CONFIG = {
  appId: "1",
  privateKey: "unused",
  slug: "aven",
  clientId: "cid",
  clientSecret: "csec",
  apiUrl: "https://api.github.test",
  webUrl: "https://github.test",
};

describe("GithubClient pull request controls", () => {
  test("creates, reviews, updates, merges, enqueues, and closes pull requests", async () => {
    const calls: { url: string; method: string; body: unknown }[] = [];
    const client = new GithubClient(TEST_CONFIG, async (url, init) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(String(init.body)) : null;
      calls.push({ url, method, body });

      if (url.endsWith("/pulls") && method === "POST") {
        return Response.json({
          number: 42,
          html_url: "https://github.test/org/repo/pull/42",
          title: "Add Git Center",
          state: "open",
          merged_at: null,
          head: { ref: "feat/git-center", repo: { full_name: "org/repo" } },
        });
      }

      if (url.endsWith("/pulls/42/reviews")) {
        return Response.json({ id: 1 });
      }

      if (url.endsWith("/pulls/42/update-branch")) {
        return Response.json({ message: "Updating pull request branch." });
      }

      if (url.endsWith("/pulls/42/merge")) {
        return Response.json({
          merged: true,
          message: "Pull Request successfully merged",
          sha: "abc",
        });
      }

      if (url.endsWith("/pulls/42") && method === "GET") {
        return Response.json({
          number: 42,
          node_id: "PR_node_42",
          title: "Add Git Center",
          body: "",
          html_url: "https://github.test/org/repo/pull/42",
          state: "open",
          user: { login: "alice" },
          base: { ref: "main" },
          head: { ref: "feat/git-center", sha: "deadbeef" },
          additions: 1,
          deletions: 0,
          changed_files: 1,
          commits: 1,
          comments: 0,
          created_at: "2026-01-01T00:00:00Z",
          updated_at: "2026-01-01T00:00:00Z",
          mergeable: true,
        });
      }

      if (url.endsWith("/graphql")) {
        return Response.json({
          data: { enqueuePullRequest: { mergeQueueEntry: { id: "MQE_1", state: "QUEUED" } } },
        });
      }

      if (url.endsWith("/pulls/42") && method === "PATCH") {
        return Response.json({
          number: 42,
          html_url: "https://github.test/org/repo/pull/42",
          title: "Add Git Center",
          state: "closed",
          merged_at: null,
          head: { ref: "feat/git-center", repo: { full_name: "org/repo" } },
        });
      }

      if (url.endsWith("/check-runs/77")) {
        return Response.json({
          id: 77,
          name: "unit tests",
          status: "completed",
          conclusion: "failure",
          html_url: "https://github.test/org/repo/runs/77",
          output: { title: "1 test failed", summary: "assertion failed", text: "details" },
        });
      }

      if (url.endsWith("/actions/jobs/77/logs")) {
        return new Response("FAIL src/app.test.ts\n");
      }

      return new Response("not found", { status: 404 });
    });

    const created = await client.createPull("tok", "org/repo", {
      title: "Add Git Center",
      head: "feat/git-center",
      base: "main",
    });
    expect(created.number).toBe(42);

    const reviewed = await client.reviewPull("tok", "org/repo", 42, {
      event: "APPROVE",
      body: "LGTM",
    });
    expect(reviewed.ok).toBe(true);

    const updated = await client.updatePullBranch("tok", "org/repo", 42);
    expect(updated.message).toContain("Updating");

    const merged = await client.mergePull("tok", "org/repo", 42, { method: "squash" });
    expect(merged.merged).toBe(true);
    expect(merged.queued).toBe(false);

    const queued = await client.mergePull("tok", "org/repo", 42, { method: "enqueue" });
    expect(queued.queued).toBe(true);

    const closed = await client.updatePullState("tok", "org/repo", 42, "closed");
    expect(closed.state).toBe("closed");

    const logs = await client.checkRunLogs("tok", "org/repo", 77);
    expect(logs.name).toBe("unit tests");
    expect(logs.logs).toContain("FAIL src/app.test.ts");
    expect(calls.length).toBeGreaterThanOrEqual(8);
  });

  test("shapes enriched GraphQL open PR queue with checks, mergeability, and unresolved reviews", () => {
    const shaped = shapeOpenPullQueue({
      data: {
        repository: {
          pullRequests: {
            nodes: [
              {
                number: 12,
                title: "Ship queue",
                url: "https://github.test/org/repo/pull/12",
                isDraft: false,
                updatedAt: "2026-11-29T00:00:00Z",
                additions: 40,
                deletions: 12,
                changedFiles: 4,
                headRefName: "feat/ship-queue",
                headRefOid: "abc1234",
                baseRefName: "main",
                mergeable: "CONFLICTING",
                mergeStateStatus: "DIRTY",
                reviewDecision: "CHANGES_REQUESTED",
                author: { login: "alice" },
                reviewThreads: { nodes: [{ isResolved: false }, { isResolved: true }] },
                commits: { nodes: [{ commit: { statusCheckRollup: { state: "FAILURE" } } }] },
              },
            ],
          },
        },
      },
    });

    expect(shaped).toEqual([
      {
        number: 12,
        title: "Ship queue",
        url: "https://github.test/org/repo/pull/12",
        author: "alice",
        status: "open",
        head: "feat/ship-queue",
        headSha: "abc1234",
        base: "main",
        updatedAt: "2026-11-29T00:00:00Z",
        additions: 40,
        deletions: 12,
        changedFiles: 4,
        checksState: "failure",
        mergeState: "conflicting",
        reviewDecision: "changes_requested",
        unresolvedThreads: 1,
      },
    ]);
  });

  test("listPulls requests pull_requests/checks scopes, tolerates 422 fallback and partial GraphQL errors, and falls back to REST", async () => {
    const tokenRequests: Record<string, string>[] = [];
    let graphqlMode: "partial" | "fail" = "partial";

    const client = new GithubClient(
      { ...TEST_CONFIG, privateKey: SIGNING_KEY },
      async (url, init) => {
        if (url.endsWith("/app/installations/7/access_tokens")) {
          const parsed = JSON.parse(String(init?.body ?? "{}")) as {
            permissions?: Record<string, string>;
          };
          tokenRequests.push(parsed.permissions ?? {});

          if (parsed.permissions?.checks) {
            return new Response("checks scope unavailable", { status: 422 });
          }

          return Response.json({
            token: "ghs_pull_queue",
            expires_at: new Date(Date.now() + 3_600_000).toISOString(),
          });
        }

        if (url.endsWith("/graphql")) {
          if (graphqlMode === "fail") {
            return new Response("graphql unavailable", { status: 500 });
          }

          return Response.json({
            data: {
              repository: {
                pullRequests: {
                  nodes: [
                    null,
                    {
                      number: 88,
                      title: "Partial GraphQL PR",
                      url: "https://github.test/org/repo/pull/88",
                      isDraft: false,
                      updatedAt: "2026-11-29T00:00:00Z",
                      additions: 10,
                      deletions: 2,
                      changedFiles: 1,
                      headRefName: "feat/partial",
                      headRefOid: "def5678",
                      baseRefName: "main",
                      mergeable: "MERGEABLE",
                      mergeStateStatus: "CLEAN",
                      reviewDecision: "APPROVED",
                      author: { login: "bob" },
                      reviewThreads: { nodes: [{ isResolved: false }] },
                      commits: { nodes: [{ commit: { statusCheckRollup: null } }] },
                    },
                  ],
                },
              },
            },
            errors: [{ message: "Resource not accessible by integration: statusCheckRollup" }],
          });
        }

        if (url.includes("/repos/org/repo/pulls?")) {
          return Response.json([
            {
              number: 89,
              title: "REST fallback PR",
              html_url: "https://github.test/org/repo/pull/89",
              state: "open",
              draft: false,
              merged: false,
              user: { login: "carol" },
              head: { ref: "feat/rest", sha: "999aaaa" },
              base: { ref: "main" },
              updated_at: "2026-11-29T00:00:00Z",
            },
          ]);
        }

        return new Response("not found", { status: 404 });
      },
    );

    const partial = await client.listPulls(7, "org/repo", "open");
    expect(tokenRequests).toEqual([
      { pull_requests: "read", checks: "read", statuses: "read", metadata: "read" },
      { pull_requests: "read", metadata: "read" },
    ]);
    expect(partial.length).toBe(1);
    expect(partial[0]!.number).toBe(88);
    expect(partial[0]!.checksState).toBe("none");
    expect(partial[0]!.unresolvedThreads).toBe(1);

    graphqlMode = "fail";
    const restFallback = await client.listPulls(7, "org/repo", "open");
    expect(restFallback.length).toBe(1);
    expect(restFallback[0]!.number).toBe(89);
    expect(restFallback[0]!.mergeState).toBe("unknown");
  });
});
