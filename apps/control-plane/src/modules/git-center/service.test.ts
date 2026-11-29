import { afterAll, describe, expect, test } from "bun:test";

import { db } from "@aven/db/client";
import { members } from "@aven/db/schema/members";
import { projects } from "@aven/db/schema/projects";
import { threadPullRequests } from "@aven/db/schema/thread-pull-requests";
import { threads } from "@aven/db/schema/threads";
import { users } from "@aven/db/schema/users";
import { ConflictError, ForbiddenError, NotFoundError } from "@aven/server-kit/errors";
import { eq } from "drizzle-orm";

import { runtimesService } from "../runtimes/service";
import { threadsService } from "../threads/service";
import { createGitCenterService } from "./service";

const run = process.env.DATABASE_URL ? describe : describe.skip;

run("gitCenterService handoff isolation and coalescing (postgres)", async () => {
  const { seedOrgPair } = await import("../../testing/seed-org-pair");
  const { seedProject } = await import("../../testing/seed-project");
  const { userId, orgA, cleanup } = await seedOrgPair();
  const suffix = crypto.randomUUID().slice(0, 8);
  const teammateId = `gc-mate-${suffix}`;
  await db.insert(users).values({
    id: teammateId,
    name: "Teammate",
    email: `${teammateId}@aven.test`,
  });
  await db.insert(members).values({
    id: `gc-mem-${suffix}`,
    organizationId: orgA,
    userId: teammateId,
    role: "member",
    createdAt: new Date(),
  });

  const runner = (await runtimesService.create(orgA, userId, { name: "gc-runner" })).runtime;
  const { project: projectA } = await seedProject(orgA, userId, runner.id, "gc-a");
  const { project: projectB } = await seedProject(orgA, userId, runner.id, "gc-b");

  const threadA = await threadsService.create(orgA, userId, {
    projectId: projectA.id,
    title: "Project A thread",
  });
  const threadB = await threadsService.create(orgA, userId, {
    projectId: projectB.id,
    title: "Project B thread",
  });
  await db.update(threads).set({ visibility: "workspace" }).where(eq(threads.id, threadA.id));
  await db.insert(threadPullRequests).values({
    threadId: threadA.id,
    number: 99,
    url: "https://github.com/acme/gc-a/pull/99",
    branch: "aven/pr-99",
    title: "PR 99",
    state: "open",
  });

  afterAll(async () => {
    await cleanup();
    await db.delete(users).where(eq(users.id, teammateId));
  });

  test("rejects conflict handoff when target thread belongs to another project", async () => {
    const sent: string[] = [];
    const service = createGitCenterService(
      { get: () => undefined },
      { isRunning: () => false },
      {
        send: async (_orgId, _userId, threadId) => {
          sent.push(threadId);
          return { steered: false };
        },
      },
    );

    await expect(
      service.handoff({ organizationId: orgA, userId }, projectA.id, {
        kind: "resolve_conflicts",
        operation: "merge",
        files: ["README.md"],
        threadId: threadB.id,
      }),
    ).rejects.toBeInstanceOf(NotFoundError);
    expect(sent).toEqual([]);
  });

  test("rejects conflict handoff when the thread has an active run or viewer cannot drive", async () => {
    const sent: string[] = [];
    const runningService = createGitCenterService(
      { get: () => undefined },
      { isRunning: (id) => id === threadA.id },
      {
        send: async (_orgId, _userId, threadId) => {
          sent.push(threadId);
          return { steered: false };
        },
      },
    );

    await expect(
      runningService.handoff({ organizationId: orgA, userId }, projectA.id, {
        kind: "resolve_conflicts",
        operation: "rebase",
        files: ["src/index.ts"],
        threadId: threadA.id,
      }),
    ).rejects.toBeInstanceOf(ConflictError);

    const idleService = createGitCenterService(
      { get: () => undefined },
      { isRunning: () => false },
      {
        send: async (_orgId, _userId, threadId) => {
          sent.push(threadId);
          return { steered: false };
        },
      },
    );

    await expect(
      idleService.handoff({ organizationId: orgA, userId: teammateId }, projectA.id, {
        kind: "resolve_conflicts",
        operation: "rebase",
        files: ["src/index.ts"],
        threadId: threadA.id,
      }),
    ).rejects.toBeInstanceOf(ForbiddenError);

    const ok = await idleService.handoff({ organizationId: orgA, userId }, projectA.id, {
      kind: "resolve_conflicts",
      operation: "merge",
      files: ["src/index.ts"],
      threadId: threadA.id,
    });
    expect(ok).toEqual({ threadId: threadA.id, created: false });
    expect(sent).toEqual([threadA.id]);
  });

  test("resumes the existing PR thread for fix_ci and resolve_pr_conflicts handoffs", async () => {
    const sent: string[] = [];
    const service = createGitCenterService(
      { get: () => undefined },
      { isRunning: () => false },
      {
        send: async (_orgId, _userId, threadId) => {
          sent.push(threadId);
          return { steered: false };
        },
      },
    );

    const fixed = await service.handoff({ organizationId: orgA, userId }, projectA.id, {
      kind: "fix_ci",
      pullNumber: 99,
      branch: "aven/pr-99",
      checkName: "unit tests",
    });
    expect(fixed).toEqual({ threadId: threadA.id, created: false });

    const resolved = await service.handoff({ organizationId: orgA, userId }, projectA.id, {
      kind: "resolve_pr_conflicts",
      pullNumber: 99,
      branch: "aven/pr-99",
      base: "main",
    });
    expect(resolved).toEqual({ threadId: threadA.id, created: false });
    expect(sent).toEqual([threadA.id, threadA.id]);

    const shipped = await service.handoff({ organizationId: orgA, userId }, projectA.id, {
      kind: "ship_thread",
      threadId: threadA.id,
    });
    expect(shipped).toEqual({ threadId: threadA.id, created: false });

    const busyService = createGitCenterService(
      { get: () => undefined },
      { isRunning: (id) => id === threadA.id },
      { send: async () => ({ steered: false }) },
    );
    await expect(
      busyService.handoff({ organizationId: orgA, userId }, projectA.id, {
        kind: "fix_ci",
        pullNumber: 99,
        branch: "aven/pr-99",
        checkName: "unit tests",
      }),
    ).rejects.toBeInstanceOf(ConflictError);

    const fallback = await service.handoff(
      { organizationId: orgA, userId: teammateId },
      projectA.id,
      {
        kind: "fix_ci",
        pullNumber: 99,
        branch: "aven/pr-99",
        checkName: "unit tests",
      },
    );
    expect(fallback.created).toBe(true);
    expect(fallback.threadId).not.toBe(threadA.id);
  });

  test("coalesces identical concurrent overview and commits requests", async () => {
    const service = createGitCenterService(
      { get: () => undefined },
      { isRunning: () => false },
      { send: async () => ({ steered: false }) },
    );
    const viewer = { organizationId: orgA, userId };
    const overviewA = service.overview(viewer, projectA.id);
    const overviewB = service.overview(viewer, projectA.id);
    expect(overviewB).toBe(overviewA);

    const first = service.commits(viewer, projectA.id, { page: 1, limit: 25 });
    const same = service.commits(viewer, projectA.id, { page: 1, limit: 25 });
    const differentLimit = service.commits(viewer, projectA.id, { page: 1, limit: 100 });

    expect(same).toBe(first);
    expect(differentLimit).not.toBe(first);

    await Promise.all([overviewA, first, differentLimit]);
  });

  test("starts a thread from a ref on a project without a fixed runtimeId", async () => {
    const [repoProject] = await db
      .insert(projects)
      .values({
        organizationId: orgA,
        name: `gc-repo-${suffix}`,
        createdBy: userId,
        runtimeId: null,
        directory: null,
      })
      .returning();

    const sent: string[] = [];
    const service = createGitCenterService(
      { get: () => undefined },
      { isRunning: () => false },
      {
        send: async (_orgId, _userId, threadId) => {
          sent.push(threadId);
          return { steered: false };
        },
      },
    );

    const auto = await service.handoff({ organizationId: orgA, userId }, repoProject!.id, {
      kind: "start_from_ref",
      ref: "main",
    });
    expect(auto.created).toBe(true);
    expect(sent).toEqual([auto.threadId]);

    const explicit = await service.handoff({ organizationId: orgA, userId }, repoProject!.id, {
      kind: "start_from_ref",
      ref: "main",
      runtimeId: runner.id,
    });
    expect(explicit.created).toBe(true);
    expect(sent).toEqual([auto.threadId, explicit.threadId]);
  });

  test("links the PR on a newly created PR handoff thread and reuses it on follow-up handoffs", async () => {
    const [ghProject] = await db
      .insert(projects)
      .values({
        organizationId: orgA,
        name: `gc-pr-${suffix}`,
        createdBy: userId,
        runtimeId: runner.id,
        directory: null,
        repoFullName: "acme/anvia-website",
      })
      .returning();

    const sent: string[] = [];
    const service = createGitCenterService(
      { get: () => undefined },
      { isRunning: () => false },
      {
        send: async (_orgId, _userId, threadId) => {
          sent.push(threadId);
          return { steered: false };
        },
      },
    );
    const viewer = { organizationId: orgA, userId };

    const first = await service.handoff(viewer, ghProject!.id, {
      kind: "fix_ci",
      pullNumber: 9,
      branch: "chore/remove-unused-exports",
      checkName: "lint",
    });
    expect(first.created).toBe(true);

    const created = await threadsService.get(orgA, first.threadId);
    expect(created?.pullRequests).toEqual([
      {
        number: 9,
        url: "https://github.com/acme/anvia-website/pull/9",
        branch: "chore/remove-unused-exports",
        title: "Fix CI: lint (#9)",
        state: "open",
      },
    ]);

    const second = await service.handoff(viewer, ghProject!.id, {
      kind: "resolve_pr_conflicts",
      pullNumber: 9,
      branch: "chore/remove-unused-exports",
      base: "main",
    });
    expect(second).toEqual({ threadId: first.threadId, created: false });
    expect(sent).toEqual([first.threadId, first.threadId]);
  });

  test("bounds secondary runtime scans and cools down timed-out runtimes", async () => {
    const flakyRunner = (await runtimesService.create(orgA, userId, { name: "gc-flaky" })).runtime;
    const [cloudProject] = await db
      .insert(projects)
      .values({
        organizationId: orgA,
        name: `gc-cloud-${suffix}`,
        createdBy: userId,
        runtimeId: null,
        directory: null,
      })
      .returning();

    await threadsService.create(orgA, userId, {
      projectId: cloudProject!.id,
      title: "Cloud thread",
      runtimeId: flakyRunner.id,
    });

    const recordedTimeouts: number[] = [];
    const fakeConnection = {
      call: async (_method: string, _params: unknown, timeoutMs?: number) => {
        recordedTimeouts.push(timeoutMs ?? -1);
        throw new Error("The runtime did not answer git.threadWorkspaces");
      },
    };
    const service = createGitCenterService(
      {
        get: (id) => (id === flakyRunner.id ? fakeConnection : undefined),
      },
      { isRunning: () => false },
      { send: async () => ({ steered: false }) },
    );
    const viewer = { organizationId: orgA, userId };

    const first = await service.overview(viewer, cloudProject!.id);
    expect(first.mode).toBe("readonly");
    expect(recordedTimeouts).toHaveLength(1);
    expect(recordedTimeouts[0]).toBeGreaterThan(0);
    expect(recordedTimeouts[0]).toBeLessThanOrEqual(3000);

    const second = await service.overview(viewer, cloudProject!.id);
    expect(second.mode).toBe("readonly");
    expect(recordedTimeouts).toHaveLength(1);
  });
});
