import { afterAll, describe, expect, spyOn, test } from "bun:test";

import { db } from "@aven/db/client";
import { members } from "@aven/db/schema/members";
import { threads } from "@aven/db/schema/threads";
import { users } from "@aven/db/schema/users";
import { githubUserTokens } from "@aven/db/schema/github-user-tokens";
import { eq } from "drizzle-orm";

import { encryptSecret } from "@aven/server-kit/crypto";

import { decisionModelService } from "../decision-model/service";
import { modelCatalog } from "../providers/model-catalog";
import { providersService } from "../providers/service";
import { preferencesService } from "../preferences/service";
import { projectsService } from "../projects/service";
import { runtimesService } from "../runtimes/service";
import { createThreadMessages } from "./messages";
import { threadMentionsService } from "./mentions";
import { ThreadNotFoundError, threadsService } from "./service";

const run = process.env.DATABASE_URL ? describe : describe.skip;

run("a person driving an archived thread (postgres, decision 0114)", async () => {
  const { seedOrgPair } = await import("../../testing/seed-org-pair");
  const { seedProject } = await import("../../testing/seed-project");
  const { userId, orgA, cleanup } = await seedOrgPair();
  const runner = (await runtimesService.create(orgA, userId, { name: "a" })).runtime;
  const { project } = await seedProject(orgA, userId, runner.id, "proj");
  const viewer = { organizationId: orgA, userId };
  afterAll(cleanup);

  const archivedThread = async () => {
    const thread = await threadsService.create(orgA, userId, { projectId: project.id });
    await threadsService.update(viewer, thread.id, { state: "archived" });
    return thread;
  };
  const stateOf = async (id: string) => (await threadsService.owned(viewer, id)).state;
  const messages = (running: boolean) =>
    createThreadMessages({
      isRunning: () => running,
      start: async () => {},
      steer: async () => "queued",
      answer: async () => {},
    } as never);

  test("a message starts a run and the thread is open again", async () => {
    const thread = await archivedThread();
    await messages(false).send(orgA, userId, thread.id, { prompt: "carry on" });
    expect(await stateOf(thread.id)).toBe("open");
  });

  test("a message that steers a working agent opens it too", async () => {
    const thread = await archivedThread();
    const sent = await messages(true).send(orgA, userId, thread.id, { prompt: "also this" });
    expect(sent.steered).toBe(true);
    expect(await stateOf(thread.id)).toBe("open");
  });

  const PNG =
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==";

  test("a picture sent while an agent works is handed to the run on claude, codex, and native backends", async () => {
    const handed: { prompt: string; attachments?: { name: string }[] }[] = [];
    const files: number[] = [];
    const taking = createThreadMessages({
      isRunning: () => true,
      start: async () => {},
      steer: async (
        _thread: unknown,
        message: { prompt: string; attachments?: { name: string }[] },
        sent?: unknown[],
      ) => {
        handed.push(message);
        files.push(sent?.length ?? 0);
        return "queued";
      },
      answer: async () => {},
    } as never);
    const claude = await threadsService.create(orgA, userId, { projectId: project.id });
    await db.update(threads).set({ agentBackend: "claude" }).where(eq(threads.id, claude.id));
    const codex = await threadsService.create(orgA, userId, { projectId: project.id });
    await db.update(threads).set({ agentBackend: "codex" }).where(eq(threads.id, codex.id));
    const native = await threadsService.create(orgA, userId, { projectId: project.id });
    const body = { prompt: "see this", attachments: [{ name: "shot.png", data: PNG }] };
    expect((await taking.send(orgA, userId, claude.id, body)).steered).toBe(true);
    expect((await taking.send(orgA, userId, codex.id, body)).steered).toBe(true);
    expect((await taking.send(orgA, userId, native.id, body)).steered).toBe(true);
    expect(files).toEqual([1, 1, 1]);
    expect(handed[0]?.attachments?.[0]?.name).toBe("shot.png");
    expect(handed[2]?.attachments?.[0]?.name).toBe("shot.png");
    expect(JSON.stringify(handed)).not.toContain(PNG);
  });

  test("a message that is refused leaves it archived", async () => {
    const thread = await archivedThread();
    await expect(messages(true).send(orgA, userId, thread.id, { prompt: "" })).rejects.toThrow();
    expect(await stateOf(thread.id)).toBe("archived");
  });
});

run("a teammate driving a thread (postgres, decision 0179)", async () => {
  const { seedOrgPair } = await import("../../testing/seed-org-pair");
  const { seedProject } = await import("../../testing/seed-project");
  const { userId, orgA, cleanup } = await seedOrgPair();
  const runner = (await runtimesService.create(orgA, userId, { name: "a" })).runtime;
  const { project } = await seedProject(orgA, userId, runner.id, "proj");
  await decisionModelService.save(orgA, { kind: "jev", apiKey: "test-key-0000" });
  const mateId = `${userId}-mate`;
  await db.insert(users).values({ id: mateId, name: "Ana Lima", email: `${mateId}@aven.test` });
  await db.insert(members).values([
    { id: `${userId}-m`, organizationId: orgA, userId, role: "owner" },
    { id: `${mateId}-m`, organizationId: orgA, userId: mateId, role: "member" },
  ]);
  const owner = { organizationId: orgA, userId };
  afterAll(async () => {
    await db.delete(users).where(eq(users.id, mateId));
    await cleanup();
  });

  const started: { prompt: string; extras: Record<string, unknown> }[] = [];
  const steered: string[] = [];
  const steeredBy: (string | undefined)[] = [];
  const answered: Record<string, unknown>[] = [];
  const messages = (running: boolean) =>
    createThreadMessages(
      {
        isRunning: () => running,
        start: async (_thread: unknown, prompt: string, _model: unknown, extras: object) => {
          started.push({ prompt, extras: extras as Record<string, unknown> });
        },
        steer: async (_thread: unknown, message: { prompt: string; senderId?: string }) => {
          steered.push(message.prompt);
          steeredBy.push(message.senderId);
          return "queued";
        },
        answer: async (
          _thread: unknown,
          _continuation: unknown,
          _answers: unknown,
          _model: unknown,
          extras: Record<string, unknown>,
        ) => {
          answered.push(extras);
        },
        latest: async () => ({ messages: [], hidden: 0 }),
      } as never,
      async () => ({ agentAction: true, by: "model" }),
    );

  const driven = async () => {
    const thread = await threadsService.create(orgA, userId, { projectId: project.id });
    await threadsService.update(owner, thread.id, { visibility: "workspace", driving: 7 });
    return thread;
  };
  const idOf = (extras: Record<string, unknown>) =>
    (extras.identity as { userId: string; driverId?: string }) ?? undefined;

  const connectGithub = (id: string, login: string, githubUserId: number) =>
    db
      .insert(githubUserTokens)
      .values({
        userId: id,
        githubUserId,
        login,
        name: login,
        accessTokenEncrypted: encryptSecret(`ghu_${login}`),
      })
      .onConflictDoNothing();
  const githubOf = (extras: Record<string, unknown>) =>
    extras.github as { token: string; login: string } | undefined;

  test("a teammate's run on a runner in person mode signs in to GitHub as the teammate, never as the creator", async () => {
    const mode = spyOn(runtimesService, "githubModeOf").mockResolvedValue("person");
    try {
      const thread = await driven();
      await connectGithub(userId, "creator", 1);
      started.length = 0;
      await messages(false).send(orgA, mateId, thread.id, { prompt: "one" });
      expect(githubOf(started[0]!.extras)).toBeUndefined();

      await connectGithub(mateId, "mate", 2);
      await messages(false).send(orgA, mateId, thread.id, { prompt: "two" });
      expect(githubOf(started[1]!.extras)).toMatchObject({ token: "ghu_mate", login: "mate" });

      await messages(false).send(orgA, userId, thread.id, { prompt: "three" });
      expect(githubOf(started[2]!.extras)).toMatchObject({
        token: "ghu_creator",
        login: "creator",
      });
    } finally {
      mode.mockRestore();
    }
  });

  test("a run on a runner in machine mode is sent no GitHub token, whoever sent it", async () => {
    const thread = await driven();
    await connectGithub(userId, "creator", 1);
    await connectGithub(mateId, "mate", 2);
    started.length = 0;
    await messages(false).send(orgA, mateId, thread.id, { prompt: "one" });
    await messages(false).send(orgA, userId, thread.id, { prompt: "two" });
    expect(githubOf(started[0]!.extras)).toBeUndefined();
    expect(githubOf(started[1]!.extras)).toBeUndefined();
  });

  test("a teammate's run looks up the teammate's providers and the creator's the creator's", async () => {
    const thread = await driven();
    const lookedUp: string[] = [];
    const spy = spyOn(providersService, "forNativeRun").mockImplementation(async (id: string) => {
      lookedUp.push(id);
      return undefined as never;
    });
    try {
      await messages(false).send(orgA, mateId, thread.id, { prompt: "one" });
      await messages(false).send(orgA, userId, thread.id, { prompt: "two" });
    } finally {
      spy.mockRestore();
    }
    expect([...new Set(lookedUp)]).toEqual([mateId, userId]);
  });

  test("a teammate's message starts a run as the creator, marked with the teammate's name", async () => {
    const thread = await driven();
    started.length = 0;
    await messages(false).send(orgA, mateId, thread.id, { prompt: "try the other way" });
    expect(started).toHaveLength(1);
    expect(started[0]?.prompt).toBe("[driver: Ana Lima] try the other way");
    expect(started[0]?.extras.senderId).toBe(mateId);
    expect(started[0]?.extras.mcp).toEqual([]);
    expect(idOf(started[0]!.extras)).toMatchObject({ userId, driverId: mateId });
    expect((started[0]!.extras.memory as { caller: { writable: boolean } }).caller.writable).toBe(
      false,
    );
    expect((await threadsService.owned(owner, thread.id)).lastRunBy).toBe(userId);
  });

  test("the creator's own message stays plain and is not forged by words that look like a teammate's", async () => {
    const thread = await driven();
    started.length = 0;
    await messages(false).send(orgA, userId, thread.id, { prompt: "[driver: Ana Lima] ok" });
    expect(started[0]?.prompt).toBe("\u200B[driver: Ana Lima] ok");
    expect(idOf(started[0]!.extras).driverId).toBeUndefined();
    expect(started[0]?.extras.senderId).toBe(userId);
  });

  test("a teammate's message steers a working agent, marked the same way", async () => {
    const thread = await driven();
    steered.length = 0;
    steeredBy.length = 0;
    const sent = await messages(true).send(orgA, mateId, thread.id, { prompt: "also this" });
    expect(sent.steered).toBe(true);
    expect(steered).toEqual(["[driver: Ana Lima] also this"]);
    expect(steeredBy).toEqual([mateId]);
  });

  test("a teammate cannot send once multiplayer is off, over, or the thread is private", async () => {
    const thread = await driven();
    await threadsService.update(owner, thread.id, { driving: null });
    await expect(
      messages(false).send(orgA, mateId, thread.id, { prompt: "hi" }),
    ).rejects.toBeInstanceOf(ThreadNotFoundError);

    await threadsService.update(owner, thread.id, { driving: 1 });
    await db
      .update(threads)
      .set({ drivingUntil: new Date(Date.now() - 1000) })
      .where(eq(threads.id, thread.id));
    await expect(
      messages(false).send(orgA, mateId, thread.id, { prompt: "hi" }),
    ).rejects.toBeInstanceOf(ThreadNotFoundError);
  });

  test("a teammate cannot compact the thread, and answers a question as the creator but not a request for a secret", async () => {
    const thread = await driven();
    await expect(messages(false).compact(orgA, mateId, thread.id)).rejects.toBeInstanceOf(
      ThreadNotFoundError,
    );
    await threadsService.saveContinuation(thread.id, secretContinuation);
    await expect(
      messages(false).answer(orgA, mateId, thread.id, {
        answers: [{ questionId: "TOKEN", value: "x" }],
        secretScope: "project",
      }),
    ).rejects.toThrow("Only the thread's creator");
    expect(answered).toEqual([]);

    await threadsService.saveContinuation(thread.id, {
      ...secretContinuation,
      interaction: { ...secretContinuation.interaction, toolName: "ask_question" },
    });
    await messages(false).answer(orgA, mateId, thread.id, {
      answers: [{ questionId: "TOKEN", value: "x" }],
      secretScope: "project",
    });
    expect(answered).toHaveLength(1);
    expect(idOf(answered[0]!)).toMatchObject({ userId, driverId: mateId });
  });
});

const secretContinuation = {
  version: 1,
  agentId: "coding",
  sourceRunId: "run-1",
  interaction: {
    type: "tool-question",
    id: "i1",
    toolName: "request_secret",
    toolCallId: "c1",
    internalCallId: "ic1",
    questions: [{ id: "TOKEN", text: "What is TOKEN?" }],
  },
  state: {},
};

run("a mention in a multiplayer thread (postgres, decision 0191)", async () => {
  const { seedOrgPair } = await import("../../testing/seed-org-pair");
  const { seedProject } = await import("../../testing/seed-project");
  const { userId, orgA, cleanup } = await seedOrgPair();
  const runner = (await runtimesService.create(orgA, userId, { name: "a" })).runtime;
  const { project } = await seedProject(orgA, userId, runner.id, "proj");
  await decisionModelService.save(orgA, { kind: "jev", apiKey: "test-key-0000" });
  const owner = { organizationId: orgA, userId };
  afterAll(cleanup);

  const started: string[] = [];
  const kept: string[] = [];
  const keptBy: string[] = [];
  const asked: string[] = [];
  const steered: string[] = [];
  const messages = (agentAction: boolean, running = false) =>
    createThreadMessages(
      {
        isRunning: () => running,
        steer: async (_thread: unknown, message: { prompt: string }) => {
          steered.push(message.prompt);
          return "queued";
        },
        start: async (_thread: unknown, prompt: string) => {
          started.push(prompt);
        },
        note: async (_thread: unknown, prompt: string, senderId?: string) => {
          kept.push(prompt);
          keptBy.push(senderId ?? "");
        },
        latest: async () => ({ messages: [], hidden: 0 }),
      } as never,
      async ({ prompt }) => {
        asked.push(prompt);
        return { agentAction, by: "model" };
      },
    );
  const thread = async (driving: number | null) => {
    const created = await threadsService.create(orgA, userId, { projectId: project.id });
    await threadsService.update(owner, created.id, { visibility: "workspace", driving });
    return created;
  };
  const toRandy = "@[Randy](user:u-2) did you deploy the fix?";

  test("a message the gate says is for a person is kept without starting a run", async () => {
    const driven = await thread(7);
    started.length = 0;
    kept.length = 0;
    keptBy.length = 0;
    const sent = await messages(false).send(orgA, userId, driven.id, { prompt: toRandy });
    expect(sent).toEqual({ steered: false, agentAction: false });
    expect(kept).toEqual([toRandy]);
    expect(keptBy).toEqual([userId]);
    expect(started).toEqual([]);
  });

  test("a message the gate says is for the agent starts a run", async () => {
    const driven = await thread(7);
    started.length = 0;
    kept.length = 0;
    const sent = await messages(true).send(orgA, userId, driven.id, { prompt: toRandy });
    expect(sent.steered).toBe(false);
    expect(started).toHaveLength(1);
    expect(kept).toEqual([]);
  });

  test("a message sent while the agent is working steers it as before, and the gate is not asked", async () => {
    const driven = await thread(7);
    steered.length = 0;
    asked.length = 0;
    const sent = await messages(false, true).send(orgA, userId, driven.id, { prompt: toRandy });
    expect(sent).toEqual({ steered: true });
    expect(steered).toEqual([toRandy]);
    expect(asked).toEqual([]);
  });

  test("a message that fails to send leaves no mention behind", async () => {
    const randyId = `${userId}-randy`;
    await db.insert(users).values({ id: randyId, name: "Randy", email: `${randyId}@aven.test` });
    const driven = await thread(7);
    const failing = createThreadMessages(
      {
        isRunning: () => false,
        start: async () => {
          throw new Error("no model");
        },
        latest: async () => ({ messages: [], hidden: 0 }),
      } as never,
      async () => ({ agentAction: true, by: "model" }),
    );
    await expect(
      failing.send(orgA, userId, driven.id, { prompt: `@[Randy](user:${randyId}) look` }),
    ).rejects.toThrow("no model");
    expect(await threadMentionsService.waiting(orgA, randyId)).toEqual([]);

    await messages(true).send(orgA, userId, driven.id, {
      prompt: `@[Randy](user:${randyId}) look`,
    });
    expect(await threadMentionsService.waiting(orgA, randyId)).toEqual([driven.id]);
    await db.delete(users).where(eq(users.id, randyId));
  });

  test("a message with no mention is asked of the gate too while multiplayer is on", async () => {
    const driven = await thread(7);
    asked.length = 0;
    started.length = 0;
    await messages(true).send(orgA, userId, driven.id, { prompt: "fix the build" });
    expect(asked).toEqual(["fix the build"]);
    expect(started).toHaveLength(1);
  });

  test("the gate is not asked outside multiplayer or with files", async () => {
    const plain = await thread(null);
    const driven = await thread(7);
    started.length = 0;
    asked.length = 0;
    await messages(false).send(orgA, userId, plain.id, { prompt: toRandy });
    await messages(false).send(orgA, userId, driven.id, {
      prompt: toRandy,
      attachments: [{ name: "a.txt", mediaType: "text/plain", data: "aGk=" }],
    });
    expect(started).toHaveLength(2);
    expect(asked).toEqual([]);
  });
});

run("a thread keeps the model it was sent with (postgres, decision 0325)", async () => {
  const { seedOrgPair } = await import("../../testing/seed-org-pair");
  const { seedProject } = await import("../../testing/seed-project");
  const { userId, orgA, cleanup } = await seedOrgPair();
  const runner = (await runtimesService.create(orgA, userId, { name: "a" })).runtime;
  const { project } = await seedProject(orgA, userId, runner.id, "proj");
  const viewer = { organizationId: orgA, userId };
  const anthropic = await providersService.create(userId, {
    kind: "anthropic",
    name: "Anthropic",
    apiKey: `sk-ant-${"a".repeat(40)}`,
    isDefault: true,
  });
  const gateway = await providersService.create(userId, {
    kind: "openai",
    name: "OpenAI",
    apiKey: "sk-openai-abcd",
  });
  const windows = spyOn(modelCatalog, "contextWindow").mockResolvedValue(null);
  afterAll(async () => {
    windows.mockRestore();
    await cleanup();
  });

  const ranWith: (string | undefined)[] = [];
  const messages = createThreadMessages({
    isRunning: () => false,
    start: async (_thread: unknown, _prompt: unknown, model?: { provider: string }) => {
      ranWith.push(model?.provider);
    },
    steer: async () => "queued",
    answer: async () => {},
  } as never);

  test("making another provider the default does not move a running thread", async () => {
    const thread = await threadsService.create(orgA, userId, { projectId: project.id });
    await messages.send(orgA, userId, thread.id, { prompt: "one", providerId: anthropic.id });
    await providersService.update(userId, gateway.id, { isDefault: true });
    await messages.send(orgA, userId, thread.id, { prompt: "two" });
    await messages.send(orgA, userId, thread.id, { prompt: "three", providerId: gateway.id });
    await providersService.update(userId, anthropic.id, { isDefault: true });
    await messages.send(orgA, userId, thread.id, { prompt: "four" });

    expect(ranWith.slice(-4)).toEqual(["anthropic", "anthropic", "openai", "openai"]);
    expect((await threadsService.owned(viewer, thread.id)).modelProviderId).toBe(gateway.id);
  });

  test("a thread that never chose is pinned to the default it first ran on", async () => {
    const thread = await threadsService.create(orgA, userId, { projectId: project.id });
    await messages.send(orgA, userId, thread.id, { prompt: "one" });
    await providersService.update(userId, gateway.id, { isDefault: true });
    await messages.send(orgA, userId, thread.id, { prompt: "two" });

    expect(ranWith.slice(-2)).toEqual(["anthropic", "anthropic"]);
    expect((await threadsService.owned(viewer, thread.id)).modelProviderId).toBe(anthropic.id);
  });

  test("a run that could not use the thread's provider does not replace it", async () => {
    const thread = await threadsService.create(orgA, userId, { projectId: project.id });
    await messages.send(orgA, userId, thread.id, { prompt: "one", providerId: anthropic.id });
    const kept = await threadsService.owned(viewer, thread.id);

    await threadsService.rememberModel(kept, { providerId: gateway.id }, {});
    expect((await threadsService.owned(viewer, thread.id)).modelProviderId).toBe(anthropic.id);

    await threadsService.rememberModel(
      kept,
      { providerId: gateway.id },
      { providerId: gateway.id },
    );
    expect((await threadsService.owned(viewer, thread.id)).modelProviderId).toBe(gateway.id);
  });
});

run("a run carries the compaction setting its thread resolves (postgres)", async () => {
  const { seedOrgPair } = await import("../../testing/seed-org-pair");
  const { seedProject } = await import("../../testing/seed-project");
  const { userId, orgA, cleanup } = await seedOrgPair();
  const runner = (await runtimesService.create(orgA, userId, { name: "a" })).runtime;
  const { project } = await seedProject(orgA, userId, runner.id, "proj");
  afterAll(cleanup);

  const started: Record<string, unknown>[] = [];
  const messages = createThreadMessages({
    isRunning: () => false,
    start: async (_thread: unknown, _prompt: unknown, _model: unknown, extras: object) => {
      started.push(extras as Record<string, unknown>);
    },
    steer: async () => "queued",
    answer: async () => {},
  } as never);

  test("a project that follows the person's setting hands her choice to the run", async () => {
    const thread = await threadsService.create(orgA, userId, { projectId: project.id });
    await preferencesService.setCompaction(userId, { mode: "custom", afterTokens: 24_000 });

    await messages.send(orgA, userId, thread.id, { prompt: "carry on" });

    expect(started.at(-1)?.compactAfterTokens).toBe(24_000);
    await preferencesService.setCompaction(userId, { mode: "disabled", afterTokens: null });
    await messages.send(orgA, userId, thread.id, { prompt: "carry on" });
    expect(started.at(-1)?.compactAfterTokens).toBeNull();
  });

  test("the project's own setting wins over the person's", async () => {
    const thread = await threadsService.create(orgA, userId, { projectId: project.id });
    await preferencesService.setCompaction(userId, { mode: "disabled", afterTokens: null });
    await projectsService.update(orgA, userId, project.id, {
      compactionMode: "custom",
      compactionAfterTokens: 12_000,
    });

    await messages.send(orgA, userId, thread.id, { prompt: "carry on" });

    expect(started.at(-1)?.compactAfterTokens).toBe(12_000);
  });

  test("automatic compaction leaves the field out", async () => {
    const thread = await threadsService.create(orgA, userId, { projectId: project.id });
    await projectsService.update(orgA, userId, project.id, {
      compactionMode: "auto",
      compactionAfterTokens: null,
    });
    await preferencesService.setCompaction(userId, { mode: "auto", afterTokens: null });

    await messages.send(orgA, userId, thread.id, { prompt: "carry on" });

    expect(started.at(-1)?.compactAfterTokens).toBeUndefined();
  });
});
