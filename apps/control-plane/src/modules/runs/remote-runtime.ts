import { parseAgentContinuation } from "@anvia/core/agent/interactions";
import { threadBranch } from "@aven/protocol/thread-branch";
import { z } from "zod";

import type { LensProxy } from "../lens/proxy";
import { environmentModel } from "../providers/resolve-model";
import type { RunGateway } from "../runtimes/gateway";
import {
  BackendUnavailableError,
  RuntimeOfflineError,
  type RuntimeConnection,
  type RuntimeHub,
} from "../runtimes/hub";
import { reachRunner } from "../runtimes/providers";
import { LOCAL_RUNTIME_ID, runtimesService } from "../runtimes/service";
import { runIdentities, type RunIdentities } from "../workload-identity/grants";
import type {
  Placement,
  ResumeRunInput,
  RunResult,
  RunSharedInput,
  RunThread,
  Runtime,
  RuntimeRun,
  StartRunInput,
} from "./types";
import type { ModelConfig } from "@aven/agents/types";
import type {
  ControlPlaneToRuntime,
  RunEvent,
  RunIdentityCredential,
  RunModel,
  RunOutcome,
  RunSecrets,
  RunThreadInfo,
  SandboxPhase,
} from "@aven/protocol/types";

const STEER_TIMEOUT_MS = 10_000;

const steerResult = z.discriminatedUnion("status", [
  z.object({ status: z.literal("queued") }),
  z.object({ status: z.literal("closed") }),
  z.object({ status: z.literal("refused"), reason: z.string().max(500) }),
]);

class EventQueue implements AsyncIterable<RunEvent> {
  #items: RunEvent[] = [];
  #waiting: (() => void) | undefined;
  #done = false;
  #failure: Error | undefined;

  push(event: RunEvent) {
    this.#items.push(event);
    this.#wake();
  }

  close() {
    this.#done = true;
    this.#wake();
  }

  fail(error: Error) {
    this.#failure = error;
    this.close();
  }

  #wake() {
    this.#waiting?.();
    this.#waiting = undefined;
  }

  async *[Symbol.asyncIterator]() {
    for (;;) {
      const item = this.#items.shift();

      if (item) {
        yield item;
        continue;
      }

      if (this.#failure) throw this.#failure;

      if (this.#done) return;

      await new Promise<void>((resolve) => {
        this.#waiting = resolve;
      });
    }
  }
}

export class RemoteRuntime implements Runtime {
  constructor(
    private hub: RuntimeHub,
    private gateway: Pick<RunGateway, "issue" | "revoke">,
    private identities: Pick<RunIdentities, "issue" | "revoke"> = runIdentities,
    private agentOnControlPlane = true,
    private lensProxy?: Pick<LensProxy, "forRunner">,
  ) {}

  async start(input: StartRunInput): Promise<RuntimeRun> {
    const { thread, prompt, compact, attachments, mentions, model, onSandboxPhase } = input;
    return this.#launch(
      thread,
      model,
      input,
      undefined,
      (runId, runModel, credential, placed, runnerLens) => {
        const message: Extract<ControlPlaneToRuntime, { type: "run.start" }> = {
          type: "run.start",
          runId,
          thread: placed,
          prompt,
          compact: compact || undefined,
          attachments: attachments?.length ? attachments : undefined,
          mentions: mentions?.length ? mentions : undefined,
          ...sharedRunFields(input, credential, runnerLens),
        };

        if (runModel) message.model = runModel;

        return message;
      },
      compact ? undefined : onSandboxPhase,
    );
  }

  async resume(input: ResumeRunInput): Promise<RuntimeRun> {
    const { thread, continuation, response, model } = input;
    return this.#launch(
      thread,
      model,
      input,
      askedBy(continuation),
      (runId, runModel, credential, placed, runnerLens) => ({
        type: "run.resume",
        runId,
        thread: placed,
        continuation,
        response,
        model: runModel,
        ...sharedRunFields(input, credential, runnerLens),
      }),
    );
  }

  async #launch(
    thread: RunThread,
    model: ModelConfig | undefined,
    {
      skills,
      mcp,
      identity,
      memory,
      cockpit,
      github,
      env,
      webSearch,
      lens,
      claudeToken,
      codexToken,
      threadContext,
    }: Pick<
      StartRunInput,
      | "skills"
      | "mcp"
      | "identity"
      | "memory"
      | "cockpit"
      | "github"
      | "env"
      | "webSearch"
      | "lens"
      | "claudeToken"
      | "codexToken"
      | "threadContext"
    >,
    tokenOf: string | undefined,
    message: (
      runId: string,
      runModel: RunModel | undefined,
      credential: RunIdentityCredential | undefined,
      placed: RunThreadInfo,
      runnerLens: StartRunInput["lens"],
    ) => ControlPlaneToRuntime,
    onSandboxPhase?: (phase: SandboxPhase) => void | Promise<void>,
  ): Promise<RuntimeRun> {
    const provider = await runtimesService.providerOf(thread.runtimeId);
    const isCloud = provider !== undefined && provider !== "manual";

    if (isCloud && !this.hub.get(thread.runtimeId)) {
      await onSandboxPhase?.("preparing");
    }

    const { connection, hostId, machine } = await this.#placementFor(thread);
    const placed = forkable(thread, machine, provider, threadContext);
    const runId = crypto.randomUUID();
    const backend = threadBackend(thread);
    const runModel =
      backend === "claude" || backend === "codex"
        ? undefined
        : this.gateway.issue(runId, model ?? environmentModel(), thread.id, tokenOf);
    const rawLens = nativeLens(lens, thread);
    const runnerLens =
      rawLens && this.lensProxy ? this.lensProxy.forRunner(hostId, rawLens) : rawLens;
    const queue = new EventQueue();
    const result = Promise.withResolvers<RunResult>();
    result.promise.catch(() => undefined);

    const credential = identity && { credential: this.identities.issue(runId, identity) };
    connection.startRun(
      runId,
      placed,
      this.#sink(runId, queue, result),
      skills?.map((skill) => skill.digest),
      mcp?.map((server) => server.id),
      memory?.caller,
      cockpit,
      keptSecrets(
        github,
        env,
        credential,
        mcp,
        runModel?.gatewayToken,
        webSearch,
        claudeToken,
        codexToken,
        runnerLens,
      ),
    );
    this.#post(connection, runId, message(runId, runModel, credential, placed, runnerLens));

    return {
      events: queue,
      result: result.promise,
      sandbox: isCloud,
      cancel: (reason) => this.hub.cancelRun(hostId, runId, reason),
      steer: async ({ id, prompt, mentions }, attachments) =>
        steerResult.parse(
          await connection.call(
            "run.steer",
            { runId, steerId: id, prompt, mentions, attachments },
            STEER_TIMEOUT_MS,
          ),
        ),
    };
  }

  dispose() {
    this.hub.closeAll();
  }

  async #placementFor(thread: RunThread): Promise<Placement> {
    const backend = threadBackend(thread);

    if (this.agentOnControlPlane && backend === "native" && thread.runtimeId !== LOCAL_RUNTIME_ID) {
      const connection = this.hub.get(LOCAL_RUNTIME_ID);

      if (!connection)
        throw new RuntimeOfflineError("The control plane's own runner is not running");

      if (!connection.offers(backend)) throw new BackendUnavailableError();

      return { connection, hostId: LOCAL_RUNTIME_ID, machine: thread.runtimeId };
    }

    const connection = await reachRunner(this.hub, {
      runtimeId: thread.runtimeId,
      threadId: thread.id,
    });

    if (!connection.offers(backend)) throw new BackendUnavailableError();

    return { connection, hostId: thread.runtimeId };
  }

  #sink(runId: string, queue: EventQueue, result: PromiseWithResolvers<RunResult>) {
    return {
      event: (event: RunEvent) => queue.push(event),
      end: (outcome: RunOutcome, error?: string, continuation?: unknown) => {
        this.#revoke(runId);
        queue.close();

        if (error) result.reject(new Error(error));
        else result.resolve({ type: outcome, continuation });
      },
      lost: (error: Error) => {
        this.#revoke(runId);
        queue.fail(error);
        result.reject(error);
      },
    };
  }

  #revoke(runId: string) {
    this.gateway.revoke(runId);
    this.identities.revoke(runId);
  }

  #post(connection: RuntimeConnection, runId: string, message: ControlPlaneToRuntime) {
    try {
      connection.post(message);
    } catch (error) {
      this.#revoke(runId);
      connection.endRun(runId);
      throw error;
    }
  }
}

const ASKING_AGENT = /^run-(.+)$/;

function sharedRunFields(
  input: RunSharedInput,
  credential: RunIdentityCredential | undefined,
  runnerLens?: StartRunInput["lens"],
) {
  const {
    thread,
    skills,
    mcp,
    github,
    env,
    webSearch,
    lens,
    memory,
    cockpit,
    compactAfterTokens,
    claudeToken,
    claudeModel,
    claudeEffort,
    codexToken,
    codexModel,
    codexEffort,
  } = input;
  const fields: {
    skills?: RunSharedInput["skills"];
    mcp?: RunSharedInput["mcp"];
    github?: RunSharedInput["github"];
    env?: RunSharedInput["env"];
    identity?: RunIdentityCredential;
    webSearch?: RunSharedInput["webSearch"];
    lens?: RunSharedInput["lens"];
    memory?: NonNullable<RunSharedInput["memory"]>["index"];
    cockpit?: NonNullable<RunSharedInput["cockpit"]>["access"];
    backend: ReturnType<typeof threadBackend>;
    claudeToken?: string;
    claudeModel?: string;
    claudeEffort?: string;
    codexToken?: string;
    codexModel?: string;
    codexEffort?: string;
    compactAfterTokens?: number | null;
  } = {
    skills: skills?.length ? skills : undefined,
    mcp: mcp?.length ? mcp : undefined,
    github,
    env: env?.length ? env : undefined,
    identity: credential,
    webSearch,
    lens: runnerLens ?? nativeLens(lens, thread),
    memory: memory?.index,
    cockpit: cockpit?.access,
    backend: threadBackend(thread),
  };

  if (claudeToken) fields.claudeToken = claudeToken;

  if (claudeModel) fields.claudeModel = claudeModel;

  if (claudeEffort) fields.claudeEffort = claudeEffort;

  if (codexToken) fields.codexToken = codexToken;

  if (codexModel) fields.codexModel = codexModel;

  if (codexEffort) fields.codexEffort = codexEffort;

  if (compactAfterTokens !== undefined) fields.compactAfterTokens = compactAfterTokens;

  return fields;
}

function nativeLens(lens: StartRunInput["lens"], thread: RunThread) {
  return threadBackend(thread) === "native" ? lens : undefined;
}

function keptSecrets(
  github: StartRunInput["github"],
  env: StartRunInput["env"],
  identity: RunIdentityCredential | undefined,
  mcp: StartRunInput["mcp"],
  gatewayToken: string | undefined,
  webSearch: StartRunInput["webSearch"],
  claudeToken: string | undefined,
  codexToken: string | undefined,
  lens: StartRunInput["lens"],
): RunSecrets {
  const secrets: RunSecrets = {
    github,
    env: env?.length ? env : undefined,
    identity,
    mcp: mcp?.length ? mcp : undefined,
  };

  if (gatewayToken) secrets.gatewayToken = gatewayToken;

  if (webSearch) secrets.webSearch = webSearch;

  if (claudeToken) secrets.claudeToken = claudeToken;

  if (codexToken) secrets.codexToken = codexToken;

  if (lens) secrets.lens = lens;

  return secrets;
}

function threadBackend(thread: RunThread) {
  return thread.agentBackend ?? "native";
}

function askedBy(continuation: unknown) {
  try {
    return ASKING_AGENT.exec(parseAgentContinuation(continuation).agentId)?.[1];
  } catch {
    return undefined;
  }
}

function forkable(
  thread: RunThread,
  machine: string | undefined,
  provider: RunThreadInfo["provider"],
  context?: Partial<RunThreadInfo>,
): RunThreadInfo {
  return {
    ...context,
    id: thread.id,
    organizationId: thread.organizationId,
    forkOf: thread.parentThreadId ?? undefined,
    branch: context?.branch ?? threadBranch(thread.id, thread.branchPrefix),
    projectId: thread.projectId,
    ownerId: thread.createdBy,
    machine,
    provider,
  };
}
