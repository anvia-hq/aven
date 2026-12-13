import {
  parseMessage,
  type AgentPrompt,
  type Message,
  type ToolCallPart,
  type ToolResultPart,
} from "@anvia/core";
import type { AgentInteractionResponse } from "@anvia/core/agent/interactions";
import {
  agentVersion,
  DurableConflictError,
  DurableRuntime,
  type DefinedGoal,
  type DurableEvent,
  type DurableOperation,
  type DurableRun,
} from "@anvia/durable";
import { SqliteDurableStore } from "@anvia/durable/sqlite";
import { sandboxToolRecovery } from "@anvia/sandbox";
import { projectToolEnd } from "@aven/agents/tool-projection";
import { FIND_TOOL_NAME } from "@aven/agents/tools/find";
import { GLOB_TOOL_NAME } from "@aven/agents/tools/glob";
import { GREP_TOOL_NAME } from "@aven/agents/tools/grep";
import { TODO_TOOL_NAME } from "@aven/agents/tools/todo";
import { WEB_FETCH_TOOL_NAME } from "@aven/agents/tools/web-fetch";
import { asRecord } from "@aven/agents/values";
import { Database } from "bun:sqlite";
import { chmodSync, existsSync, mkdirSync } from "node:fs";
import { hostname } from "node:os";
import { dirname } from "node:path";

import { TOOL_DID_NOT_RUN } from "@aven/protocol/events";
import { AGENT_BACKEND_CAPABILITIES } from "@aven/protocol/runtime-wire";

import { createDurableEventMapper } from "./durable-events";
import { defineAvenGoal, startGoal } from "./durable-goals";
import { assertDurableToolConcurrency } from "./durable-tool-concurrency";
import { runnerHoldsLease } from "./lease-holder";
import { openRunDatabase } from "./run-outbox";
import type {
  AgentBackend,
  DurableEnd,
  Emit,
  FollowedGoal,
  FollowedRun,
  GoalSpec,
  RunInput,
} from "@aven/agent-backend/types";
import type { FollowOptions, GoalContext, GoalJournal } from "../types";

const TOOL_CONCURRENCY = 4;

const SAFE_TOOLS = new Set<string>([
  ...Object.entries(sandboxToolRecovery).flatMap(([name, mode]) => (mode === "safe" ? [name] : [])),
  "write_file",
]);

const SAFE_OWN_TOOLS = [
  GREP_TOOL_NAME,
  FIND_TOOL_NAME,
  GLOB_TOOL_NAME,
  WEB_FETCH_TOOL_NAME,
  TODO_TOOL_NAME,
];

const MAX_PAYLOAD_BYTES = 64 * 1024 * 1024;

const held = new Map<string, DurableRuns>();

class TranscriptTurns {
  #db: Database;
  #ownsDb: boolean;

  constructor(db: Database, ownsDb: boolean) {
    this.#db = db;
    this.#ownsDb = ownsDb;
    db.run(
      "create table if not exists transcript_turns (run_id text primary key, turn integer not null)",
    );
  }

  from(runId: string) {
    return (
      this.#db
        .query<{ turn: number }, [string]>("select turn from transcript_turns where run_id = ?")
        .get(runId)?.turn ?? 0
    );
  }

  to(runId: string, turn: number) {
    this.#db
      .query("insert or replace into transcript_turns (run_id, turn) values (?, ?)")
      .run(runId, turn);
  }

  forget(runId: string) {
    this.#db.query("delete from transcript_turns where run_id = ?").run(runId);
  }

  close() {
    if (this.#ownsDb) this.#db.close();
  }
}

function releaseStaleLease(databasePath: string) {
  if (!existsSync(databasePath)) return;

  const database = new Database(databasePath);
  try {
    const owner = database
      .query("SELECT token, pid, host FROM anvia_durable_owner WHERE singleton = 1")
      .get() as { token: string | null; pid: number | null; host: string | null } | null;

    if (!owner || owner.token === null) return;

    const stale =
      owner.host !== hostname() ||
      owner.pid === process.pid ||
      !runnerHoldsLease(Number(owner.pid));

    if (stale)
      database
        .query(
          "UPDATE anvia_durable_owner SET token = NULL, pid = NULL, host = NULL WHERE singleton = 1 AND token = ?",
        )
        .run(owner.token);
  } catch {
  } finally {
    database.close();
  }
}

const INTERRUPTED =
  "The runner restarted while this tool call was running, so its outcome is unknown: it may have finished, partly finished, or not started. Check the current state (files, git status, running processes) before repeating it, and do not assume it succeeded.";

const MODEL_RETRY = { maxAttempts: 5, initialDelayMs: 1_000, maxDelayMs: 30_000 };

export class DurableRuns implements AgentBackend {
  readonly kind = "native" as const;
  readonly capabilities = AGENT_BACKEND_CAPABILITIES.native;
  #runtime: DurableRuntime;
  #goals: GoalJournal;
  #turns: TranscriptTurns;
  #open = true;

  private constructor(
    runtime: DurableRuntime,
    goal: DefinedGoal,
    contexts: Map<string, GoalContext>,
    path: string,
    stateDb?: Database,
  ) {
    this.#turns = stateDb
      ? new TranscriptTurns(stateDb, false)
      : new TranscriptTurns(openRunDatabase(`${path}.state`), true);
    this.#runtime = runtime;
    this.#goals = {
      runtime,
      goal,
      contexts,
      registerOrKeep: (input) => this.#registerOrKeep(input),
      follow: (run, input, onEvent, options) => this.#follow(run, input, onEvent, options),
      release: (agentId, end) => this.#release(agentId, end),
      revive: (agentIds) => this.#revive(agentIds),
      steer: (durableId, prompt, requestId) => this.steer(durableId, prompt, requestId),
    };
  }

  static async open(
    databasePath: string,
    keepAgents: ReadonlySet<string> = new Set(),
    onFatalError?: (error: unknown) => void,
    stateDb?: Database,
  ) {
    mkdirSync(dirname(databasePath), { recursive: true });
    const owner = held.get(databasePath);

    if (owner !== undefined && owner.#open)
      throw new Error(`The run journal ${databasePath} is already open`);

    held.delete(databasePath);
    releaseStaleLease(databasePath);
    const contexts = new Map<string, GoalContext>();
    const goal = defineAvenGoal(contexts);
    const runtime = await DurableRuntime.open({
      store: new SqliteDurableStore(databasePath),
      tasks: [{ registration: goal.registration }],
      limits: { maxPayloadBytes: MAX_PAYLOAD_BYTES },
      onFatalError: (error) => (onFatalError ?? console.error)(error),
    });

    if (databasePath !== ":memory:" && existsSync(databasePath)) chmodSync(databasePath, 0o600);

    let runs: DurableRuns | undefined;
    try {
      assertDurableToolConcurrency((registration) => runtime.registerAgents([registration]));
      runs = new DurableRuns(runtime, goal, contexts, databasePath, stateDb);
      held.set(databasePath, runs);
      await runs.#endInterrupted(keepAgents);
      return runs;
    } catch (error) {
      held.delete(databasePath);
      await (runs?.close() ?? runtime.close()).catch(() => undefined);
      throw error;
    }
  }

  async #endInterrupted(keepAgents: ReadonlySet<string>) {
    for (const status of [
      "queued",
      "pending",
      "running",
      "retry_wait",
      "needs_attention",
    ] as const) {
      for (let after: number | undefined; ;) {
        const page = await this.#runtime.listRuns({ status, after, limit: 100 });
        for (const run of page.runs)
          if (!keepAgents.has(run.agentId))
            await this.#runtime.getRun(run.id).then((r) => r.cancel());

        if (page.nextCursor === undefined) break;

        after = page.nextCursor;
      }
    }
  }

  async asked(threadId: string) {
    const { runs } = await this.#runtime.listRuns({
      sessionId: threadId,
      status: "waiting",
      limit: 1,
    });
    return runs[0] && { runId: runs[0].id, agentId: runs[0].agentId };
  }

  async start(
    runId: string,
    threadId: string,
    prompt: AgentPrompt,
    input: RunInput,
    onEvent: Emit,
  ) {
    await this.#register(input);
    try {
      const agent = this.#agent(input);
      const run = await this.#runtime.submit(
        { agentId: agent.id, sessionId: threadId, requestId: runId, prompt },
        { enqueue: true },
      );
      return this.#follow(run, input, onEvent);
    } catch (error) {
      const agent = input.agent;

      if (agent) await this.#runtime.unregisterAgent(agent.id).catch(() => undefined);

      throw error;
    }
  }

  async steer(durableId: string, prompt: AgentPrompt, requestId: string) {
    const run = await this.#runtime.getRun(durableId);
    try {
      await run.steer({ prompt }, { requestId });
      return true;
    } catch (error) {
      if (error instanceof DurableConflictError) return false;

      throw error;
    }
  }

  async answer(
    asked: { runId: string; agentId: string },
    question: { id: string; toolCallId: string },
    response: AgentInteractionResponse,
    restore: () => RunInput,
    onEvent: Emit,
  ) {
    const input = restore();
    await this.#registerOrKeep(input);
    const run = await this.#runtime.getRun(asked.runId);

    if (response.type === "tool-question") {
      onEvent(
        projectToolEnd(question.toolCallId, { type: "json", value: { answers: response.answers } }),
      );
    } else if (response.type === "tool-response") {
      onEvent(projectToolEnd(question.toolCallId, { type: "json", value: response.output }));
    }

    const followed = this.#follow(run, input, onEvent, {
      agentId: asked.agentId,
      after: await this.#cursor(run),
    });
    try {
      await run.respond(question.id, response);
    } catch (error) {
      followed.done.catch(() => undefined);
      void followed.cancel();
      throw error;
    }
    return followed;
  }

  startGoal(goal: GoalSpec): Promise<FollowedGoal> {
    return startGoal(this.#goals, goal);
  }

  async rejoin(
    durableId: string,
    input: RunInput,
    after: number,
    onEvent: Emit,
  ): Promise<FollowedRun> {
    await this.#registerOrKeep(input);
    const run = await this.#runtime.getRun(durableId);
    const followed = this.#follow(run, input, onEvent, { after });
    followed.done.catch(() => undefined);
    await this.#revive([this.#agent(input).id]);
    return followed;
  }

  async #revive(agentIds: readonly string[]) {
    await this.#runtime.resume();
    for (let attempt = 0; attempt < 20; attempt++) {
      let waiting = false;
      for (const status of ["queued", "pending", "needs_attention"] as const) {
        const { runs } = await this.#runtime.listRuns({ status, limit: 100 });
        for (const summary of runs.filter((run) => agentIds.includes(run.agentId))) {
          waiting = true;

          if (status !== "needs_attention") continue;

          const run = await this.#runtime.getRun(summary.id);

          if (summary.blockedOperation) await this.#resolveUnknown(run, summary.blockedOperation);
          else await run.retry();
        }
      }

      if (!waiting) return;

      await Bun.sleep(50);
    }
  }

  transcriptTurn(durableId: string, end: Exclude<DurableEnd, { type: "error" }>) {
    const from = this.#turns.from(durableId);

    if (end.type === "interaction") this.#turns.to(durableId, from + end.messages.length);
    else this.#turns.forget(durableId);

    return from;
  }

  async unfinishedMessages(durableId: string): Promise<Message[]> {
    try {
      const { run, operations } = await (
        await this.#runtime.getRun(durableId)
      ).snapshot({ operations: true });

      if (run.status !== "failed" && run.status !== "cancelled") return [];

      const { messages, prompt, continuation, response } = run.input;
      const compacted = run.contextPrepared
        ? run.contextCheckpoint?.compactedMessageCount
        : undefined;
      const historyStart = Array.isArray(messages)
        ? Math.max(0, messages.length - 1)
        : run.history.length - (compacted === undefined ? 0 : compacted - 1);

      if (run.exhaustion) return run.exhaustion.messages.slice(historyStart);

      const asked: Message[] = [];

      if (messages) asked.push(...messages.slice(historyStart));
      else if (prompt !== undefined) {
        asked.push(typeof prompt === "string" ? { role: "user", content: prompt } : prompt);
      } else if (continuation !== undefined && response !== undefined) {
        const resumed = resumedToolMessage(run.epoch, continuation, response, operations);

        if (resumed) asked.push(resumed);
      }

      const epochPrefix = `${run.epoch}:`;
      const steeredByTurn = new Map<number, Message[]>();

      for (const [key, checkpoint] of Object.entries(run.steering?.checkpoints ?? {})) {
        if (!key.startsWith(epochPrefix)) continue;

        const turn = Number(key.slice(epochPrefix.length));

        if (!Number.isSafeInteger(turn) || turn < 0) continue;

        const entries = checkpoint.entries.flatMap((entry) => entry.messages);

        if (entries.length > 0) steeredByTurn.set(turn, entries);
      }

      const completed = completedTurnMessages(run.epoch, operations, steeredByTurn);
      const remainingSteered = [...steeredByTurn.entries()]
        .toSorted(([left], [right]) => left - right)
        .flatMap(([, entries]) => entries);
      return [...asked, ...completed, ...remainingSteered];
    } catch {
      return [];
    }
  }

  async cancelRun(durableId: string) {
    await (await this.#runtime.getRun(durableId)).cancel().catch(() => undefined);
  }

  async close() {
    this.#open = false;
    try {
      await this.#runtime.close();
    } finally {
      this.#turns.close();
    }
  }

  #registerOrKeep(input: RunInput) {
    return this.#register(input).catch((error: unknown) => {
      if (!(error instanceof DurableConflictError)) throw error;
    });
  }

  #agent(input: RunInput) {
    if (!input.agent) throw new Error("The native agent backend was started without an agent");

    return input.agent;
  }

  async #register(input: RunInput) {
    const agent = this.#agent(input);
    this.#runtime.registerAgents([
      {
        agent,
        version: await agentVersion(agent),
        stream: true,
        toolConcurrency: TOOL_CONCURRENCY,
        modelRetry: MODEL_RETRY,
        compaction: input.compaction,
        toolRecovery: Object.fromEntries(
          agent.tools.flatMap((tool) =>
            SAFE_TOOLS.has(tool.name) || SAFE_OWN_TOOLS.includes(tool.name)
              ? [[tool.name, "safe" as const]]
              : [],
          ),
        ),
      },
    ]);
  }

  async #cursor(run: DurableRun) {
    return (await run.snapshot({ operations: false })).cursor;
  }

  #follow(
    run: DurableRun,
    input: RunInput,
    onEvent: Emit,
    options: FollowOptions = {},
  ): FollowedRun {
    const { agentId = this.#agent(input).id, after, keepAgent } = options;
    const mapper = createDurableEventMapper({
      contextWindow: input.contextWindow,
      compacting: input.compacting,
    });

    const done = (async (): Promise<DurableEnd> => {
      if (after) await this.#replay(run.id, after, mapper);

      for await (const event of run.stream({ after })) {
        const { events, end } = mapper.map(await this.#withOutcome(run, event));
        for (const mapped of events) onEvent(mapped, { id: run.id, sequence: event.sequence });

        if (event.type === "status") await this.#resolveInterrupted(run, event);

        if (end) {
          if (!keepAgent) await this.#release(agentId, end);

          return end;
        }
      }
      return { type: "error", error: "The run's journal ended without an outcome" };
    })();
    return {
      durableId: run.id,
      done,
      cancel: () => run.cancel().catch(() => undefined),
    };
  }

  async #withOutcome(run: DurableRun, event: DurableEvent): Promise<DurableEvent> {
    const data = asRecord(event.data);

    if (event.type !== "status" || data.outcome !== undefined) return event;

    if (data.status !== "completed" && data.status !== "waiting") return event;

    const { run: record } = await run.snapshot({ operations: false });
    return { ...event, data: { ...data, outcome: record.outcome } } as DurableEvent;
  }

  async #replay(runId: string, upTo: number, mapper: ReturnType<typeof createDurableEventMapper>) {
    for (let at = 0; at < upTo;) {
      const page = await this.#runtime.events(runId, at);

      if (page.length === 0) return;

      for (const event of page) if (event.sequence <= upTo) mapper.map(event);
      at = page.at(-1)!.sequence;
    }
  }

  async #resolveInterrupted(run: DurableRun, event: DurableEvent) {
    if (asRecord(event.data).status !== "needs_attention") return;

    const { blockedOperation } = await run.status();

    if (blockedOperation) await this.#resolveUnknown(run, blockedOperation);
  }

  async #resolveUnknown(run: DurableRun, operationId: string) {
    await run.resolveTool(operationId, { type: "error-text", value: INTERRUPTED });
  }

  async #release(agentId: string, end: DurableEnd) {
    if (end.type === "interaction") return;

    try {
      await this.#runtime.unregisterAgent(agentId);
    } catch {}
  }
}

function firstString(primary: unknown, fallback: unknown): string | undefined {
  if (typeof primary === "string") return primary;

  if (typeof fallback === "string") return fallback;

  return undefined;
}

function makeToolResultPart(
  toolCallId: string,
  toolName: string,
  callId: string | undefined,
  output: unknown,
) {
  if (callId === undefined) return { type: "tool-result", toolCallId, toolName, output };

  return { type: "tool-result", toolCallId, toolName, callId, output };
}

function resumedToolMessage(
  epoch: number,
  rawContinuation: unknown,
  rawResponse: unknown,
  operations: readonly DurableOperation[],
): Message | undefined {
  const continuation = asRecord(rawContinuation);
  const response = asRecord(rawResponse);
  const state = asRecord(continuation.state);
  const interaction = asRecord(continuation.interaction);
  const pending = asRecord(state.pending);
  const pendingCall = asRecord(pending.toolCall);
  const toolCallId = firstString(pendingCall.toolCallId, interaction.toolCallId);
  const toolName = firstString(pendingCall.toolName, interaction.toolName);

  if (!toolCallId || !toolName) return undefined;

  const callId = firstString(pendingCall.callId, interaction.callId);
  const resumePrefix = `${epoch}:tool:resume:`;
  const resumeOps = new Map<string, DurableOperation>();

  for (const operation of operations) {
    if (
      operation.status === "completed" &&
      operation.kind === "tool" &&
      operation.key.startsWith(resumePrefix)
    ) {
      resumeOps.set(operation.key.slice(resumePrefix.length), operation);
    }
  }

  const parts: unknown[] = Array.isArray(state.completedResults) ? [...state.completedResults] : [];
  const interactionCall: ToolCallPart =
    callId === undefined
      ? { type: "tool-call", toolCallId, toolName, input: {} }
      : { type: "tool-call", toolCallId, toolName, callId, input: {} };

  if (response.type === "tool-question") {
    parts.push(
      makeToolResultPart(toolCallId, toolName, callId, {
        type: "json",
        value: { answers: response.answers ?? [] },
      }),
    );
  } else if (response.type === "tool-response") {
    const output =
      typeof response.output === "string"
        ? { type: "text", value: response.output }
        : { type: "json", value: response.output ?? null };
    parts.push(makeToolResultPart(toolCallId, toolName, callId, output));
  } else if (response.type === "tool-approval") {
    if (response.approved === true) {
      parts.push(toolResultPartFor(interactionCall, resumeOps.get(toolCallId)));
    } else {
      parts.push(
        makeToolResultPart(toolCallId, toolName, callId, {
          type: "execution-denied",
          reason:
            typeof response.reason === "string" ? response.reason : "Tool approval was rejected.",
        }),
      );
    }
  } else {
    return undefined;
  }

  if (Array.isArray(state.remainingToolCalls)) {
    for (const rawCall of state.remainingToolCalls) {
      const record = asRecord(rawCall);

      if (typeof record.toolCallId !== "string" || typeof record.toolName !== "string") continue;

      const remainingCall: ToolCallPart =
        typeof record.callId === "string"
          ? {
              type: "tool-call",
              toolCallId: record.toolCallId,
              toolName: record.toolName,
              callId: record.callId,
              input: {},
            }
          : {
              type: "tool-call",
              toolCallId: record.toolCallId,
              toolName: record.toolName,
              input: {},
            };
      parts.push(toolResultPartFor(remainingCall, resumeOps.get(remainingCall.toolCallId)));
    }
  }

  try {
    return parseMessage({ role: "tool", content: parts });
  } catch {
    return undefined;
  }
}

function completedTurnMessages(
  epoch: number,
  operations: readonly DurableOperation[],
  steeredByTurn: Map<number, Message[]>,
): Message[] {
  const modelPrefix = `${epoch}:model:`;
  const toolPrefix = `${epoch}:tool:`;
  const models: Array<{ turn: number; operation: DurableOperation }> = [];
  const toolsByKey = new Map<string, DurableOperation>();

  for (const operation of operations) {
    if (operation.status !== "completed") continue;

    if (operation.kind === "model" && operation.key.startsWith(modelPrefix)) {
      const turn = Number(operation.key.slice(modelPrefix.length));

      if (Number.isSafeInteger(turn) && turn >= 1) models.push({ turn, operation });

      continue;
    }

    if (operation.kind === "tool" && operation.key.startsWith(toolPrefix)) {
      toolsByKey.set(operation.key, operation);
    }
  }

  models.sort((left, right) => left.turn - right.turn);

  const recovered: Message[] = [];
  const beforeTurnOne = steeredByTurn.get(0);

  if (beforeTurnOne) {
    recovered.push(...beforeTurnOne);
    steeredByTurn.delete(0);
  }

  for (const { turn, operation } of models) {
    const choice = asRecord(operation.result).choice;

    if (!Array.isArray(choice) || choice.length === 0) continue;

    let assistant: Message;
    try {
      assistant = parseMessage({ role: "assistant", content: choice });
    } catch {
      continue;
    }

    if (assistant.role !== "assistant" || !Array.isArray(assistant.content)) continue;

    recovered.push(assistant);

    const calls = assistant.content.filter(
      (part): part is ToolCallPart => part.type === "tool-call",
    );

    if (calls.length > 0) {
      const results = calls.map((call) =>
        toolResultPartFor(call, toolsByKey.get(`${toolPrefix}${turn}:${call.toolCallId}`)),
      );
      try {
        recovered.push(parseMessage({ role: "tool", content: results }));
      } catch {
        recovered.pop();
        continue;
      }
    }

    const steered = steeredByTurn.get(turn);

    if (steered) {
      recovered.push(...steered);
      steeredByTurn.delete(turn);
    }
  }

  return recovered;
}

function toolResultPartFor(
  call: ToolCallPart,
  operation: DurableOperation | undefined,
): ToolResultPart {
  const rawOutput = operation ? asRecord(operation.result).output : undefined;
  let output: ToolResultPart["output"] = { type: "error-text", value: TOOL_DID_NOT_RUN };

  if (rawOutput !== undefined) {
    try {
      const checked = parseMessage({
        role: "tool",
        content: [
          {
            type: "tool-result",
            toolCallId: call.toolCallId,
            toolName: call.toolName,
            output: rawOutput,
          },
        ],
      });

      if (checked.role === "tool" && checked.content[0]?.type === "tool-result") {
        output = checked.content[0].output;
      }
    } catch {}
  }

  return call.callId === undefined
    ? { type: "tool-result", toolCallId: call.toolCallId, toolName: call.toolName, output }
    : {
        type: "tool-result",
        toolCallId: call.toolCallId,
        toolName: call.toolName,
        callId: call.callId,
        output,
      };
}
