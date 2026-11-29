import { describe, expect, test } from "bun:test";

import {
  commitsQuery,
  createPullBody,
  gitActionBody,
  handoffBody,
  mergePullBody,
  reviewPullBody,
  workspaceQuery,
} from "./schema";

describe("git-center schemas", () => {
  test("accepts hybrid git actions and rejects removed or malformed operations", () => {
    expect(
      gitActionBody.safeParse({
        target: { kind: "project" },
        action: { op: "commit", message: "feat: add ship queue", signoff: true },
      }).success,
    ).toBe(true);

    expect(
      gitActionBody.safeParse({
        target: { kind: "thread", threadId: "not-a-uuid" },
        action: { op: "fetch" },
      }).success,
    ).toBe(false);

    expect(
      gitActionBody.safeParse({
        target: { kind: "project" },
        action: { op: "stash.push" },
      }).success,
    ).toBe(false);

    expect(
      gitActionBody.safeParse({
        target: { kind: "project" },
        action: { op: "reset", ref: "HEAD~1", mode: "hard" },
      }).success,
    ).toBe(false);
  });

  test("validates PR controls, commits query, workspace query transforms, and agent handoffs", () => {
    expect(workspaceQuery.parse({ staged: "1" }).staged).toBe(true);
    expect(workspaceQuery.parse({ staged: "0" }).staged).toBe(false);
    expect(commitsQuery.parse({ page: "2", limit: "50", search: "ship" })).toEqual({
      page: 2,
      limit: 50,
      search: "ship",
    });

    expect(
      createPullBody.safeParse({ title: "Ship it", head: "feat/x", base: "main", draft: true })
        .success,
    ).toBe(true);
    expect(reviewPullBody.safeParse({ event: "APPROVE", body: "Looks good" }).success).toBe(true);
    expect(mergePullBody.safeParse({ method: "enqueue" }).success).toBe(true);

    expect(
      handoffBody.safeParse({
        kind: "fix_ci",
        pullNumber: 464,
        branch: "feat/git-center",
      }).success,
    ).toBe(true);

    expect(
      handoffBody.safeParse({
        kind: "address_reviews",
        pullNumber: 464,
        branch: "feat/git-center",
      }).success,
    ).toBe(true);

    expect(
      handoffBody.safeParse({
        kind: "resolve_pr_conflicts",
        pullNumber: 464,
        branch: "feat/git-center",
        base: "main",
      }).success,
    ).toBe(true);
  });
});
