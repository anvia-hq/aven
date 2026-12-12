import { describe, expect, test } from "bun:test";
import type { Message } from "@anvia/core";
import { mkdtemp, readdir, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { AGENT_BACKEND_CAPABILITIES } from "@aven/protocol/runtime-wire";

import { backendFor } from "./agent-backends";
import { HAND_OFF_NOTICE, HAND_OFF_TURN } from "@aven/agents/turn-limits";
import { createRunDriver } from "./run-driver";
import { RunOutbox, openRunDatabase } from "./run-outbox";
import { RunRecords } from "./run-records";
import { journalPath } from "@aven/agent-backend/testing/journal-path";
import { noProcesses } from "../thread-processes";
import type { RunEvent, RuntimeToControlPlane } from "@aven/protocol/types";
import type { AgentBackend, DurableEnd, FollowedRun, RunInput } from "@aven/agent-backend/types";
import type { CreateRuntimeAgent, RunMessage, RunRecord, ThreadWorkspaces } from "../types";

const thread = { id: "thread-1", organizationId: "org-1" };

const continuation = {
  version: 1,
  agentId: "run-asked",
  sourceRunId: "durable-1",
  interaction: {
    type: "tool-question",
    id: "i1",
    toolName: "ask_user",
    toolCallId: "c1",
    internalCallId: "ic1",
    questions: [{ id: "q1", text: "Which?" }],
  },
  state: {},
};

const response = { type: "tool-question", answers: [{ questionId: "q1", value: "red" }] };

const until = async (condition: () => boolean) => {
  for (let i = 0; i < 50 && !condition(); i++) await Bun.sleep(10);
  expect(condition()).toBe(true);
};

function fakeBackend(kind: AgentBackend["kind"] = "native") {
  const calls: { method: string; id: string }[] = [];
  const inputs: RunInput[] = [];
  const emitted: { current?: (event: RunEvent) => void } = {};
  const steered: string[] = [];
  const pending = new Map<string, (end: DurableEnd) => void>();
  let parked: { runId: string; agentId: string } | undefined;
  const followed = (id: string): FollowedRun => {
    const done = new Promise<DurableEnd>((resolve) => pending.set(id, resolve));
    return {
      durableId: `durable-${id}`,
      done,
      cancel: async () => {},
    };
  };
  const backend: AgentBackend = {
    kind,
    capabilities: AGENT_BACKEND_CAPABILITIES[kind],
    asked: async () => parked,
    async start(runId, _thread, _prompt, input, emit) {
      inputs.push(input);
      emitted.current = emit as (event: RunEvent) => void;
      const run = followed(runId);
      calls.push({ method: "start", id: runId });
      return run;
    },
    async rejoin(durableId, input) {
      inputs.push(input);
      const run = followed(durableId);
      calls.push({ method: "rejoin", id: durableId });
      return run;
    },
    async answer(asked) {
      const run = followed(asked.runId);
      calls.push({ method: "answer", id: asked.runId });
      return run;
    },
    async steer(durableId, prompt) {
      steered.push(String(prompt));
      calls.push({ method: "steer", id: durableId });
      return true;
    },
    startGoal: async () => {
      throw new Error("no goal");
    },
    transcriptTurn: () => 1,
    unfinishedMessages: async () => [],
    async cancelRun(durableId) {
      calls.push({ method: "cancel", id: durableId });
    },
    close: async () => {},
  };
  return {
    backend,
    calls,
    inputs,
    steered,
    emitted,
    park(run: { runId: string; agentId: string }) {
      parked = run;
    },
    finish(id: string, messages: Message[] = []) {
      pending.get(id)?.({ type: "response", messages });
    },
  };
}

function harness(
  native: Promise<AgentBackend>,
  other?: Promise<AgentBackend>,
  dbPath: string = journalPath(),
  options?: { onStart?: () => Promise<void> },
) {
  const db = openRunDatabase(dbPath);
  const records = new RunRecords(db);
  const outbox = new RunOutbox(db);
  const reported: RuntimeToControlPlane[] = [];
  const appended: Message[][] = [];
  const made: string[] = [];
  const handed: Parameters<CreateRuntimeAgent>[0][] = [];
  const acquired: string[] = [];
  const installed = new Map<string, Promise<AgentBackend>>([["native", native]]);

  if (other) installed.set("other", other);

  const sandbox: ThreadWorkspaces = {
    async acquire(threadRef) {
      acquired.push(threadRef.id);
      return {
        tools: [],
        hasRunningProcesses: async () => false,
        processes: noProcesses,
        start: options?.onStart,
      };
    },
    workspace: async () => undefined,
    async release() {},
    async dispose() {},
  };
  const driver = createRunDriver({
    backend: (kind) => backendFor(installed, kind),
    records,
    outbox,
    sandbox,
    createAgent: (input) => {
      made.push(input.id);
      handed.push(input);
      return { agent: {} as never };
    },
    call: async (method, params) => {
      if (method === "memory.append") {
        appended.push((params as { messages: Message[] }).messages);
        return {};
      }

      throw new Error("no call");
    },
    report: (runId, make) => {
      const message = outbox.push(runId, make);

      if (message) reported.push(message);
    },
    boxes: new Map(),
    starting: async () => {},
    finished: () => {},
    controlPlane: "http://localhost",
    stopped: () => false,
  });
  return { driver, records, outbox, reported, appended, made, handed, acquired };
}

const start = (runId: string, backend?: string): RunMessage =>
  ({ type: "run.start", runId, thread, prompt: "hi", backend }) as RunMessage;

const ended = (reported: RuntimeToControlPlane[]) =>
  reported.filter((message) => message.type === "run.end");

describe("the run driver chooses the thread's backend (decision 0220)", () => {
  test("a run that names none, and one that names native, both use native", async () => {
    const native = fakeBackend();
    const other = fakeBackend();
    const { driver, records, reported } = harness(
      Promise.resolve(native.backend),
      Promise.resolve(other.backend),
    );

    const first = driver.start(start("run-1"));
    await until(() => native.calls.some((call) => call.method === "start"));
    expect(records.get("run-1")?.backend).toBe("native");
    native.finish("run-1");
    await first;

    const second = driver.start(start("run-2", "native"));
    await until(() => native.calls.filter((call) => call.method === "start").length === 2);
    native.finish("run-2");
    await second;

    expect(other.calls).toEqual([]);
    expect(ended(reported).map((message) => message.outcome)).toEqual(["response", "response"]);
  });

  test("a run uses the backend it names, including a steer and an answer", async () => {
    const native = fakeBackend();
    const other = fakeBackend();
    const { driver, records } = harness(
      Promise.resolve(native.backend),
      Promise.resolve(other.backend),
    );
    other.park({ runId: "parked", agentId: "run-asked" });

    const running = driver.start(start("run-1", "other"));
    await until(() => records.get("run-1")?.durableId === "durable-run-1");
    expect(other.calls).toEqual([{ method: "start", id: "run-1" }]);
    expect(native.calls).toEqual([]);

    expect(await driver.steer({ runId: "run-1", steerId: "s1", prompt: "more" })).toEqual({
      status: "queued",
    });
    expect(other.calls).toContainEqual({ method: "steer", id: "durable-run-1" });
    other.finish("run-1");
    await running;

    const answering = driver.start({
      type: "run.resume",
      runId: "run-2",
      thread,
      continuation,
      response,
      backend: "other",
    } as unknown as RunMessage);
    await until(() => other.calls.some((call) => call.method === "answer"));
    other.finish("parked");
    await answering;

    expect(native.calls).toEqual([]);
    expect(other.calls).toContainEqual({ method: "answer", id: "parked" });
  });

  test("a backend this runner does not drive ends the run before any agent starts", async () => {
    const native = fakeBackend();
    const { driver, reported, made, acquired } = harness(Promise.resolve(native.backend));

    await driver.start(start("run-1", "other"));

    expect(ended(reported)).toMatchObject([
      { outcome: "error", error: "This runner does not drive the other agent backend" },
    ]);
    expect(native.calls).toEqual([]);
    expect(made).toEqual([]);
    expect(acquired).toEqual([]);

    await driver.start(start("run-2", ""));
    expect(ended(reported)[1]).toMatchObject({
      outcome: "error",
      error: "This runner does not drive that agent backend",
    });
  });

  test("a run taken up again uses the backend it was started with, and native when a record from before names none", async () => {
    const native = fakeBackend();
    const other = fakeBackend();
    const { driver, records, outbox } = harness(
      Promise.resolve(native.backend),
      Promise.resolve(other.backend),
    );
    const older: RunRecord = {
      runId: "run-old",
      thread: { id: "thread-old", organizationId: "org-1" },
      kind: "start",
      agentId: "run-run-old",
      durableId: "durable-old",
      turn: 0,
      phase: "chat",
    };
    const named: RunRecord = {
      ...older,
      runId: "run-named",
      thread: { id: "thread-named", organizationId: "org-1" },
      durableId: "durable-named",
      backend: "other",
    };
    records.save(older);
    records.save(named);
    outbox.open(older.runId);
    outbox.open(named.runId);

    const first = driver.restore(older.runId);
    await until(() => native.calls.some((call) => call.id === "durable-old"));
    native.finish("durable-old");
    await first;

    const second = driver.restore(named.runId);
    await until(() => other.calls.some((call) => call.id === "durable-named"));
    other.finish("durable-named");
    await second;

    expect(native.calls).toEqual([{ method: "rejoin", id: "durable-old" }]);
    expect(other.calls).toEqual([{ method: "rejoin", id: "durable-named" }]);
  });
});

describe("a long run is told to hand off to a goal", () => {
  test("the notice is sent once, at the hand-off turn", async () => {
    const native = fakeBackend();
    const { driver, records } = harness(Promise.resolve(native.backend));
    const running = driver.start(start("run-1"));
    await until(() => records.get("run-1")?.durableId === "durable-run-1");
    const usage = { type: "usage", turn: {} } as unknown as RunEvent;

    for (let i = 0; i < HAND_OFF_TURN - 1; i++) native.emitted.current?.(usage);
    expect(native.steered).toEqual([]);

    native.emitted.current?.(usage);
    native.emitted.current?.(usage);
    await until(() => native.steered.length === 1);
    expect(native.steered).toEqual([HAND_OFF_NOTICE]);
    native.finish("run-1");
    await running;
  });
});

describe("a long Claude run counts its tool batches as turns", () => {
  test("the notice is sent at the hand-off turn and parallel calls in one batch count as one turn", async () => {
    const claude = fakeBackend("claude");
    const { driver, records } = harness(Promise.resolve(claude.backend));
    const running = driver.start(start("run-1"));
    await until(() => records.get("run-1")?.durableId === "durable-run-1");
    const usage = { type: "usage", turn: {} } as unknown as RunEvent;
    const toolStart = { type: "tool_start", tool: {} } as unknown as RunEvent;
    const toolEnd = {
      type: "tool_end",
      id: "t",
      status: "done",
      output: "",
    } as unknown as RunEvent;

    for (let i = 0; i < HAND_OFF_TURN; i++) claude.emitted.current?.(usage);
    expect(claude.steered).toEqual([]);

    for (let i = 0; i < 4; i++) claude.emitted.current?.(toolStart);
    for (let i = 0; i < 4; i++) claude.emitted.current?.(toolEnd);
    expect(claude.steered).toEqual([]);

    for (let i = 1; i < HAND_OFF_TURN; i++) {
      claude.emitted.current?.(toolStart);
      claude.emitted.current?.(toolEnd);
    }

    await until(() => claude.steered.length === 1);
    claude.finish("run-1");
    await running;
  });
});

describe("a native run is handed the Anvia Lens setting it carries", () => {
  const lens = {
    baseUrl: "https://lens.example.com",
    publicKey: "pk_lens",
    secretKey: "sk_lens",
    captureMode: "safe" as const,
  };

  test("run.start hands the setting to the agent it builds", async () => {
    const native = fakeBackend();
    const { driver, handed } = harness(Promise.resolve(native.backend));

    const running = driver.start({ ...start("run-1"), lens } as RunMessage);
    await until(() => handed.length > 0);
    native.finish("run-1");
    await running;

    expect(handed[0]?.lens).toEqual(lens);
  });

  test("a run with no setting hands the agent none, and keeps it out of the record", async () => {
    const native = fakeBackend();
    const { driver, handed, records } = harness(Promise.resolve(native.backend));

    const running = driver.start(start("run-1"));
    await until(() => handed.length > 0);
    native.finish("run-1");
    await running;

    expect(handed[0]?.lens).toBeUndefined();
    expect(JSON.stringify(records.get("run-1"))).not.toContain("sk_lens");
  });

  test("run.start hands compactAfterTokens (custom number or null to disable) to the agent", async () => {
    const native = fakeBackend();
    const { driver, handed } = harness(Promise.resolve(native.backend));

    const custom = driver.start({
      ...start("run-custom"),
      compactAfterTokens: 24_000,
    } as RunMessage);
    await until(() => handed.length > 0);
    native.finish("run-custom");
    await custom;

    const disabled = driver.start({ ...start("run-off"), compactAfterTokens: null } as RunMessage);
    await until(() => handed.length > 1);
    native.finish("run-off");
    await disabled;

    expect(handed[0]?.compactAfterTokens).toBe(24_000);
    expect(handed[1]?.compactAfterTokens).toBeNull();
  });
});

describe("persisted run state never stores plaintext secrets on disk", () => {
  test("strips gatewayToken and webSearch.apiKey from disk while passing them live and restoring via secrets", async () => {
    const dir = await mkdtemp(join(tmpdir(), "aven-secrets-disk-"));
    try {
      const statePath = join(dir, "journal.db.state");
      const native = fakeBackend();
      const { driver, handed, records, outbox } = harness(
        Promise.resolve(native.backend),
        undefined,
        statePath,
      );
      const gatewayToken = "gw_secret_token_never_on_disk_9876";
      const webSearchKey = "tvly_secret_api_key_never_on_disk_5432";

      const running = driver.start({
        ...start("run-secret"),
        model: {
          provider: "anthropic",
          modelId: "claude-sonnet",
          gatewayPath: "/gateway/anthropic",
          gatewayToken,
        },
        webSearch: { apiKey: webSearchKey },
      } as RunMessage);
      await until(() => handed.length === 1);

      expect(handed[0]?.model?.gatewayToken).toBe(gatewayToken);
      expect(handed[0]?.webSearch).toEqual({ apiKey: webSearchKey });

      const stored = records.get("run-secret");
      expect(stored?.model).toEqual({
        provider: "anthropic",
        modelId: "claude-sonnet",
        gatewayPath: "/gateway/anthropic",
      });
      expect(JSON.stringify(stored)).not.toContain(gatewayToken);
      expect(JSON.stringify(stored)).not.toContain(webSearchKey);

      for (const name of await readdir(dir)) {
        const raw = await readFile(join(dir, name), "utf8");
        expect(raw).not.toContain(gatewayToken);
        expect(raw).not.toContain(webSearchKey);
      }

      native.finish("run-secret");
      await running;

      const resumedRecord: RunRecord = {
        ...stored!,
        runId: "run-restored",
        durableId: "durable-restored",
        done: undefined,
      };
      records.save(resumedRecord);
      outbox.open("run-restored");
      const restored = driver.restore("run-restored", {
        gatewayToken: "gw_reattached_token_1111",
        webSearch: { apiKey: "tvly_reattached_2222" },
      });
      await until(() => handed.length === 2);
      expect(handed[1]?.model?.gatewayToken).toBe("gw_reattached_token_1111");
      expect(handed[1]?.webSearch).toEqual({ apiKey: "tvly_reattached_2222" });
      native.finish("durable-restored");
      await restored;
      await driver.close();
    } finally {
      await rm(dir, { recursive: true, force: true });
    }
  });

  test("compaction on hosted backends redacts claudeToken and secret env variables", async () => {
    const claude = fakeBackend("claude");
    const { driver } = harness(Promise.resolve(claude.backend));
    const running = driver.start({
      ...start("run-compact", "native"),
      compact: true,
      claudeToken: "sk-claude-compact-secret-7777",
      env: [{ name: "DB_PASS", value: "db-pass-secret-8888", secret: true }],
    } as RunMessage);
    await until(() => claude.inputs.length === 1);

    const redacted = claude.inputs[0]?.claude?.redact(
      "token=sk-claude-compact-secret-7777 pass=db-pass-secret-8888",
    );
    expect(redacted).not.toContain("sk-claude-compact-secret-7777");
    expect(redacted).not.toContain("db-pass-secret-8888");
    claude.finish("run-compact");
    await running;
    await driver.close();
  });
});

describe("cloud sandbox preparation events", () => {
  const sandboxEvents = (frames: RuntimeToControlPlane[]) =>
    frames.flatMap((frame) =>
      frame.type === "run.event" && frame.event.type === "sandbox_status"
        ? [frame.event.phase]
        : [],
    );

  test("emits preparing then ready on the first run of a cloud sandbox, and not on subsequent runs or manual runtimes", async () => {
    const claude = fakeBackend("claude");
    const { driver, reported } = harness(Promise.resolve(claude.backend));

    const first = driver.start({
      ...start("run-cloud-1"),
      thread: { ...thread, provider: "lizard" },
    } as RunMessage);
    await until(() => claude.calls.some((call) => call.id === "run-cloud-1"));
    claude.finish("run-cloud-1");
    await first;

    expect(sandboxEvents(reported)).toEqual(["preparing", "ready"]);

    const second = driver.start({
      ...start("run-cloud-2"),
      thread: { ...thread, provider: "lizard" },
    } as RunMessage);
    await until(() => claude.calls.some((call) => call.id === "run-cloud-2"));
    claude.finish("run-cloud-2");
    await second;

    expect(sandboxEvents(reported)).toEqual(["preparing", "ready"]);

    const manual = driver.start({
      ...start("run-manual-1"),
      thread: { id: "thread-manual", organizationId: "org-1", provider: "manual" },
    } as RunMessage);
    await until(() => claude.calls.some((call) => call.id === "run-manual-1"));
    claude.finish("run-manual-1");
    await manual;

    expect(sandboxEvents(reported)).toEqual(["preparing", "ready"]);
    await driver.close();
  });

  test("emits preparing then ready on a native cloud sandbox run when text streams without a tool call", async () => {
    const native = fakeBackend("native");
    const { driver, reported } = harness(Promise.resolve(native.backend));

    const running = driver.start({
      ...start("run-native-cloud"),
      thread: { id: "thread-native-cloud", organizationId: "org-1", provider: "boat" },
    } as RunMessage);
    await until(() => native.calls.some((call) => call.id === "run-native-cloud"));
    expect(sandboxEvents(reported)).toEqual(["preparing"]);

    native.emitted.current?.({ type: "text", delta: "Ready!" });
    expect(sandboxEvents(reported)).toEqual(["preparing", "ready"]);

    native.finish("run-native-cloud");
    await running;
    await driver.close();
  });

  test("holds preparing until wake finishes on a native cloud sandbox tool call, then emits ready once", async () => {
    const native = fakeBackend("native");
    const wakeGate = Promise.withResolvers<void>();
    const { driver, handed, reported } = harness(
      Promise.resolve(native.backend),
      undefined,
      undefined,
      {
        onStart: () => wakeGate.promise,
      },
    );

    const running = driver.start({
      ...start("run-native-tool"),
      thread: { id: "thread-native-tool", organizationId: "org-1", provider: "lizard" },
    } as RunMessage);
    await until(() => handed.length === 1);
    expect(sandboxEvents(reported)).toEqual(["preparing"]);

    const wakeTool = handed[0]?.tools.find((tool) => tool.name === "computer_wake");
    expect(wakeTool).toBeDefined();
    const waking = wakeTool!.call({});
    await Bun.sleep(20);
    expect(sandboxEvents(reported)).toEqual(["preparing"]);

    wakeGate.resolve();
    await waking;
    expect(sandboxEvents(reported)).toEqual(["preparing", "ready"]);

    native.emitted.current?.({ type: "text", delta: "All set" });
    expect(sandboxEvents(reported)).toEqual(["preparing", "ready"]);

    native.finish("run-native-tool");
    await running;
    await driver.close();
  });
});

describe("truncated output (finishReason: length)", () => {
  test("saves messages and ends with an error when the model exhausts max_tokens while reasoning", async () => {
    const native = fakeBackend("native");
    const { driver, reported, appended } = harness(Promise.resolve(native.backend));

    const running = driver.start(start("run-truncated-thinking"));
    await until(() => native.calls.some((call) => call.id === "run-truncated-thinking"));

    const messages: Message[] = [
      { role: "user", content: "Build the 3D scene" },
      {
        role: "assistant",
        content: [{ type: "reasoning", id: "thinking_0", text: "" }],
        metadata: {
          anvia: {
            generation: {
              finishReason: "length",
              providerFinishReason: "max_tokens",
            },
          },
        },
      },
    ];
    native.finish("run-truncated-thinking", messages);
    await running;

    expect(appended).toEqual([messages]);
    expect(ended(reported)).toMatchObject([
      {
        outcome: "error",
        error: expect.stringContaining("while reasoning"),
      },
    ]);
    await driver.close();
  });

  test("saves partial reply and ends with an error when the model hits max_tokens mid-reply", async () => {
    const native = fakeBackend("native");
    const { driver, reported, appended } = harness(Promise.resolve(native.backend));

    const running = driver.start(start("run-truncated-text"));
    await until(() => native.calls.some((call) => call.id === "run-truncated-text"));

    const messages: Message[] = [
      { role: "user", content: "Write the module" },
      {
        role: "assistant",
        content: [{ type: "text", text: "Here is the first half..." }],
        metadata: {
          anvia: {
            generation: {
              finishReason: "length",
              providerFinishReason: "max_tokens",
            },
          },
        },
      },
    ];
    native.finish("run-truncated-text", messages);
    await running;

    expect(appended).toEqual([messages]);
    expect(ended(reported)).toMatchObject([
      {
        outcome: "error",
        error: expect.stringContaining("stopped mid-reply"),
      },
    ]);
    await driver.close();
  });
});
