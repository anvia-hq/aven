import type { AgentPrompt, AnyTool, Message } from "@anvia/core";
import {
  parseAgentContinuation,
  parseAgentInteractionResponse,
} from "@anvia/core/agent/interactions";
import { sentPrompt } from "@aven/agents/attachments";
import { environmentInstructions } from "@aven/agents/environment";
import { forkInstructions } from "@aven/agents/fork-instruction";
import { codingInstructions } from "@aven/agents/instruction";
import { forPaths, SANDBOX_PATHS } from "@aven/agents/sandbox-paths";
import { mcpInstructions } from "@aven/agents/mcp";
import { memoryInstructions } from "@aven/agents/memory";
import { projectInstructions, readProjectInstructions } from "@aven/agents/project-instructions";
import { sessionContextInstructions } from "@aven/agents/session-context";
import { skillsInstructions } from "@aven/agents/skills";
import { subagentInstructions } from "@aven/agents/subagent-instruction";
import { createToolUiRecorder } from "@aven/agents/tool-ui";
import { createShowArtifactTool } from "@aven/agents/tools/show-artifact";
import type { ComputerHost } from "@aven/agents/tools/types";
import type { GoalRequest } from "@aven/agents/tools/define-goal";
import {
  CODING_MAX_TURNS,
  HAND_OFF_NOTICE,
  HAND_OFF_TURN,
  WRAP_UP_NOTICE,
  WRAP_UP_TURN,
} from "@aven/agents/turn-limits";
import { asRecord, errorMessage } from "@aven/agents/values";
import { SHOW_ARTIFACT_TOOL_NAME } from "@aven/protocol/events";
import { backendRefusal } from "@aven/protocol/runtime-wire";

import { keepAttachments, promptOf, promptWith } from "../files/attachments";
import { createForkHost } from "../git/fork-host";
import { McpConnectionPool } from "../mcp/connection-pool";
import { connectMcpForMachine } from "../mcp/machine-mcp";
import { connectMcpServers } from "../mcp/mcp-servers";
import { runEnvironmentResume, runEnvironmentSetup } from "../sandboxes/environment-setup";
import { sandboxProvider } from "../sandboxes/machine-provider";
import { envOf } from "../security/project-env";
import { redactingTools, runSecretsRedactor } from "../security/secret-redaction";
import { timing } from "../timing";
import { wakingTools } from "../tools/late-bound-tools";
import { withPlacedUploads } from "../tools/placed-uploads";
import { toolsForRun } from "../tools/run-tools";
import { verifyWith } from "./goal-assessment";
import { goalReport, goalSessionMessage } from "./goal-report";
import { createHostedRunInput } from "./hosted-input";
import { createSandboxReporter } from "./sandbox-reporter";
import type {
  RunDrainReason,
  RunModel,
  RunSecrets,
  RunThreadInfo,
  SteerResult,
} from "@aven/protocol/types";
import type {
  AgentBackend,
  DurableEnd,
  Emit,
  FollowedGoal,
  FollowedRun,
  GoalEnd,
  RunInput,
} from "@aven/agent-backend/types";
import type {
  ConnectedMcp,
  DriverContext,
  RunMessage,
  RunRecord,
  SteerParams,
  StoredRunModel,
  ThreadWorkspaces,
  Timing,
} from "../types";

type Live = {
  threadId: string;
  machine?: string;
  save(changes: Partial<RunRecord>): void;
  followed?: Pick<FollowedRun, "cancel">;
  goal?: FollowedGoal;
  cancelReason?: string;
  drained?: boolean;
  steers: { steerId: string; message: AgentPrompt }[];
  mcp?: ConnectedMcp;
  mcpGoing?: Promise<ConnectedMcp | undefined>;
  skillsUnavailable?: string[];
};

type RunScope = {
  readonly runId: string;
  readonly thread: RunThreadInfo;
  readonly run: Live;
  readonly clock: Timing;
  readonly backend: AgentBackend;
  readonly record: RunRecord;
  save(changes: Partial<RunRecord>): void;
  current(): readonly AnyTool[] | undefined;
  build(id: string, attended: boolean): Promise<RunInput>;
  claudeInput(options?: { attended?: boolean }): Promise<RunInput>;
  codexInput(options?: { attended?: boolean }): Promise<RunInput>;
  forward: Emit;
  file(messages: Message[]): Promise<void>;
  stopIfCancelled(): void;
};

const withoutPrompt = (messages: Message[]) =>
  messages[0]?.role === "user" ? messages.slice(1) : messages;

const FIRST_OUTPUT = new Set(["text", "reasoning", "tool_start"]);

const RUN_GONE = "The run is gone: this runner has no record of it";

const DRAIN_PROMPTS: Record<RunDrainReason, string> = {
  hard_wall:
    "[drain] This sandbox reached its maximum continuous runtime limit and is stopping. Finish your current step cleanly, do not start new work, summarize where things stand, and end your turn now.",
  budget:
    "[drain] This workspace reached its cloud sandbox spend limit and the sandbox is stopping. Finish your current step cleanly, do not start new work, summarize where things stand, and end your turn now.",
  provider_switch:
    "[drain] This sandbox provider is being drained and the sandbox is stopping. Finish your current step cleanly, do not start new work, summarize where things stand, and end your turn now.",
};

function namedBackend(value: unknown) {
  return typeof value === "string" ? value : undefined;
}

export function truncatedOutputError(messages: readonly Message[]): string | undefined {
  const last = messages.at(-1);

  if (last?.role !== "assistant") return undefined;

  const generation = asRecord(asRecord(asRecord(last.metadata).anvia).generation);

  if (generation.finishReason !== "length") return undefined;

  const hasVisibleText =
    typeof last.content === "string"
      ? last.content.trim() !== ""
      : last.content.some((part) => part.type === "text" && part.text.trim() !== "");

  return hasVisibleText
    ? "The model hit its output token limit and stopped mid-reply. Ask it to continue, or try a lower reasoning effort."
    : "The model used its entire output token limit while reasoning and stopped before replying. Ask it to continue, or try a lower reasoning effort.";
}

function storedModel(model: RunModel | undefined): StoredRunModel | undefined {
  if (!model) return undefined;

  const { gatewayToken: _gatewayToken, ...stored } = model;
  return stored;
}

function liveModel(stored: StoredRunModel | undefined, secrets: RunSecrets): RunModel | undefined {
  if (!stored) return undefined;

  return { ...stored, gatewayToken: secrets.gatewayToken ?? "" };
}

function messageSecrets(message: RunMessage): RunSecrets {
  return {
    env: message.env,
    github: message.github,
    identity: message.identity,
    mcp: message.mcp,
    gatewayToken: message.model?.gatewayToken,
    webSearch: message.webSearch,
    claudeToken: message.claudeToken,
    codexToken: message.codexToken,
    lens: message.lens,
  };
}

async function prepareRun(
  sandbox: ThreadWorkspaces,
  runId: string,
  threadId: string,
  secrets: RunSecrets | undefined,
  controlPlane: string,
  cloud = false,
) {
  const { github, identity, env } = secrets ?? {};
  await Promise.all([
    sandbox.signInGithub?.(threadId, github).catch((error: unknown) => {
      console.warn(`Run ${runId} could not sign in to GitHub:`, errorMessage(error));
    }),
    sandbox.signInIdentity?.(threadId, identity, controlPlane).catch((error: unknown) => {
      console.warn(`Run ${runId} could not sign in to mint identity tokens:`, errorMessage(error));
    }),
  ]);
  let sandboxEnv = env;

  if (cloud && !env?.some((variable) => variable.name === "AVEN_CLOUD")) {
    const next = env ? [...env] : [];
    next.push({ name: "AVEN_CLOUD", value: "1", secret: false });
    sandboxEnv = next;
  }

  sandbox.setProjectEnv?.(threadId, sandboxEnv);
}

async function inputFor(
  backend: AgentBackend,
  scope: RunScope,
  attended: boolean,
  native: () => Promise<RunInput>,
) {
  if (backend.kind === "claude") return scope.claudeInput({ attended });

  if (backend.kind === "codex") return scope.codexInput({ attended });

  return native();
}

async function saveEnvironment({
  context,
  thread,
  runId,
  signal,
}: {
  context: DriverContext;
  thread: RunThreadInfo;
  runId: string;
  signal?: AbortSignal;
}) {
  const runtime = context.boxes.get(thread.id)?.runtime;

  if (!runtime)
    throw new Error("This thread's computer is not ready, so its environment cannot be saved");

  const root = await context.sandbox.workspace(thread.id);

  if (!root) throw new Error("This thread has no workspace yet");

  const current = await context.call("environment.read", { runId });

  if (current?.status === "saving")
    return "This project's environment is already being saved. New threads start from it once it is ready.";

  const { digest, output } = await runEnvironmentSetup({ runtime, root, signal });
  const saved = await context.call("environment.save", { runId, setupDigest: digest });
  const done = output.length > 0 ? `\n\nLast output of .aven/setup:\n${output}` : "";

  if (saved.status === "saving")
    return `The environment is being saved. New threads of this project start from it once it is ready.${done}`;

  if (saved.status === "failed")
    return `The environment could not be saved, so new threads still run .aven/setup themselves.${done}`;

  const until = saved.expiresAt
    ? new Date(saved.expiresAt).toISOString().slice(0, 16).replace("T", " ")
    : "72 hours";
  return `The environment is saved, and new threads of this project start from it until ${until} UTC. System packages, toolchains, and home-directory caches carry over; each new thread still gets a fresh clone in its own workspace and runs .aven/resume (if present). Commit the .aven folder if you changed it.${done}`;
}

export function createRunDriver(context: DriverContext) {
  const { records, outbox, report } = context;
  const live = new Map<string, Live>();
  const tasks = new Set<Promise<void>>();
  const activeRun = (threadId: string) =>
    [...live.values()].find((run) => run.threadId === threadId);
  const runGoing = (threadId: string) =>
    [...live.values()].some((run) => run.threadId === threadId);
  const mcpPool = new McpConnectionPool({
    inUse: (threadId) => context.boxes.has(threadId) || runGoing(threadId),
    stopped: context.stopped,
  });

  async function connectMcp(run: Live, runId: string, threadId: string, secrets: RunSecrets) {
    const configs = secrets.mcp ?? [];

    if (!configs.length) return undefined;

    const connected = await mcpPool.connect(threadId, configs, (servers) =>
      run.machine
        ? connectMcpForMachine(servers, context.machineCall?.(threadId))
        : connectMcpServers(servers),
    );
    run.mcp = connected;
    context.call("mcp.report", { runId, results: connected.results }).catch((error: unknown) => {
      console.warn(`Run ${runId} could not report on its MCP servers:`, errorMessage(error));
    });
    return connected;
  }

  async function execute(
    initial: RunRecord,
    message?: RunMessage,
    secrets: RunSecrets = message ? messageSecrets(message) : {},
  ) {
    const { runId, thread } = initial;
    const clock = timing(`run ${runId}`);
    const state = { record: initial };
    const save = (changes: Partial<RunRecord>) => {
      state.record = { ...state.record, ...changes };

      if (!context.stopped()) records.save(state.record);
    };
    const run: Live = { threadId: thread.id, machine: thread.machine, save, steers: [] };
    live.set(runId, run);
    let ended: DurableEnd["type"] | undefined;
    try {
      const chosen = await context.backend(initial.backend);

      if (initial.compact && !chosen.capabilities.compaction) {
        throw new Error(backendRefusal(chosen.kind, "compaction"));
      }

      if (run.cancelReason) throw new Error(run.cancelReason);

      if (message?.type === "run.start" && message.attachments?.length) {
        save({
          attachments: await keepAttachments(context.sandbox, thread.id, message.attachments),
        });
      }

      clock.mark("attachments");
      const scope = await acquire(initial, state, run, secrets, clock, chosen);
      const end = await phases(scope, message);
      ended = run.cancelReason ? undefined : end.type;
      finish(runId, end, run.cancelReason);
    } catch (error) {
      finish(runId, { type: "error", error: errorMessage(error) });
    } finally {
      live.delete(runId);

      if (run.mcpGoing) await run.mcpGoing.catch(() => undefined);

      context.finished(thread.id, ended);
    }
  }

  async function installSkills({ runId, thread, skills = [] }: RunRecord) {
    const store = context.sandbox.skills;

    if (!store) return [];

    const fetch = async (digest: string) =>
      Uint8Array.fromBase64((await context.call("skills.get", { runId, digest })).data);
    return store.install(thread.id, skills, fetch, await context.sandbox.workspace(thread.id));
  }

  function reporting({ runId }: RunRecord, state: { record: RunRecord }, run: Live) {
    return {
      forward: ((event, source) =>
        report(runId, (seq) => ({ type: "run.event", runId, seq, event }), source)) as Emit,
      async file(messages: Message[]) {
        if (messages.length === 0) return;

        await context.call("memory.append", { runId, turn: state.record.turn, messages });
        run.save({ turn: state.record.turn + messages.length });
      },
      stopIfCancelled() {
        if (run.cancelReason) throw new Error(run.cancelReason);
      },
    };
  }

  async function compactionScope(
    initial: RunRecord,
    state: { record: RunRecord },
    run: Live,
    secrets: RunSecrets,
    clock: Timing,
    backend: AgentBackend,
  ): Promise<RunScope> {
    const { runId, thread } = initial;
    const model = liveModel(initial.model, secrets);
    const compactHosted = async (kind: "claude" | "codex") => {
      const token = kind === "claude" ? secrets.claudeToken : secrets.codexToken;
      const cwd =
        (await context.sandbox.workspace(thread.id).catch(() => undefined)) ??
        context.sandbox.paths?.(thread.id)?.workspace ??
        process.cwd();
      return createHostedRunInput(kind, {
        token,
        workspace: () => Promise.resolve(cwd),
        env: secrets.env,
        secrets,
        tools: {},
        compact: true,
        questions: false,
        children: false,
        model: kind === "claude" ? state.record.claudeModel : state.record.codexModel,
        effort: kind === "claude" ? state.record.claudeEffort : state.record.codexEffort,
        instructions: "Compact this conversation and reply with one short note that you did.",
      });
    };
    return {
      runId,
      thread,
      run,
      clock,
      backend,
      current: () => undefined,
      get record() {
        return state.record;
      },
      save: run.save,
      build: async (id) => ({
        ...context.createAgent({ thread, id, attended: false, tools: [], model, compact: true }),
        contextWindow: model?.contextWindow,
        compacting: true,
      }),
      claudeInput: () => compactHosted("claude"),
      codexInput: () => compactHosted("codex"),
      ...reporting(initial, state, run),
    };
  }

  async function acquire(
    initial: RunRecord,
    state: { record: RunRecord },
    run: Live,
    secrets: RunSecrets,
    clock: Timing,
    backend: AgentBackend,
  ): Promise<RunScope> {
    const { env } = secrets;
    const { runId, thread } = initial;
    const model = liveModel(initial.model, secrets);

    if (initial.compact) return compactionScope(initial, state, run, secrets, clock, backend);

    const { forward: send, file, stopIfCancelled } = reporting(initial, state, run);
    const sandboxReporter = createSandboxReporter(
      sandboxProvider(thread) !== undefined && !context.boxes.has(thread.id),
      send,
    );

    const repoAccess = () => context.call("repo.access", { runId });
    const folder = () => context.call("repo.folder", { runId }).then(({ directory }) => directory);
    await context.starting(thread.id);
    run.mcpGoing = connectMcp(run, runId, thread.id, secrets);
    run.mcpGoing.catch(() => undefined);
    sandboxReporter.preparing();

    const box = await context.sandbox.acquire(thread, repoAccess, { lazy: true, folder });
    context.boxes.set(thread.id, box);
    let turnMarked = state.record.kind !== "start" || Boolean(state.record.durableId);
    const markCurrentTurn = async () => {
      if (turnMarked || !context.sandbox.markTurn) return;

      if (!(await context.sandbox.workspace(thread.id))) return;

      turnMarked = true;
      await context.sandbox.markTurn(thread.id).catch(() => false);
    };
    await markCurrentTurn();
    const runtimeNotices = thread.notices ? [...thread.notices] : [];
    const pendingToolNotices: string[] = [];
    let promptBuilt = false;
    const resumeEnvironment = async () => {
      const runtime = box.runtime;

      if (!runtime) return;

      const root =
        (await context.sandbox.workspace(thread.id)) ??
        context.sandbox.paths?.(thread.id)?.workspace;

      if (!root) return;

      const outcome = await runEnvironmentResume({ runtime, root, env: envOf(env) }).catch(
        (error: unknown) => {
          const msg = `.aven/resume failed: ${errorMessage(error)}`;
          console.warn(`Thread ${thread.id} could not run .aven/resume:`, errorMessage(error));
          return { ran: false, warning: msg };
        },
      );

      if (outcome.warning) {
        if (promptBuilt) pendingToolNotices.push(outcome.warning);
        else runtimeNotices.push(outcome.warning);
      }
    };
    let waking: Promise<void> | undefined;
    const wake = () => {
      waking ??= (async () => {
        await box.start?.();
        clock.mark("sandbox");

        if (run.cancelReason) throw new Error(run.cancelReason);

        await prepareRun(
          context.sandbox,
          runId,
          thread.id,
          secrets,
          context.controlPlane,
          sandboxProvider(thread) !== undefined,
        );
        clock.mark("sign-in");

        if (sandboxProvider(thread)) await resumeEnvironment();

        await markCurrentTurn();
        clock.mark("turn");
        sandboxReporter.ready();
      })().catch((error: unknown) => {
        waking = undefined;

        if (!run.machine) {
          run.cancelReason ??= errorMessage(error);
          void run.followed?.cancel();
        }

        throw error;
      });
      return waking;
    };
    const computer: ComputerHost = {
      status: async () => box.state?.() ?? "awake",
      async wake() {
        const before = box.state?.() ?? "awake";
        await wake();
        return { before, state: box.state?.() ?? "awake" };
      },
    };
    let project: Promise<string | undefined> | undefined;
    const projectOf = () => {
      project ??=
        context.sandbox.local?.(thread.id) === false
          ? Promise.resolve(undefined)
          : context.sandbox
              .workspace(thread.id)
              .then(readProjectInstructions)
              .catch(() => undefined);
      return project;
    };
    const mcp = await run.mcpGoing;
    clock.mark("mcp");

    if (run.cancelReason) throw new Error(run.cancelReason);

    if (!state.record.skillListing) {
      try {
        run.save({ skillListing: await installSkills(state.record) });
      } catch (error) {
        if (!run.machine) throw error;

        run.skillsUnavailable = (state.record.skills ?? []).map(({ name }) => name);
        console.warn(
          `No skills for ${thread.id}, its computer is unreachable:`,
          errorMessage(error),
        );
      }
    }

    clock.mark("skills");
    const redact = runSecretsRedactor(secrets);
    const toolUi = createToolUiRecorder();
    const showArtifact =
      box.runtime && context.sandbox.artifacts
        ? createShowArtifactTool(
            {
              readFile: (options) => {
                const runtime = context.boxes.get(thread.id)?.runtime ?? box.runtime;

                if (!runtime) throw new Error("The thread's sandbox is not running");

                return runtime.readFile(options);
              },
              save: (bytes, mediaType) =>
                context.sandbox.artifacts!.save(thread.id, bytes, mediaType),
            },
            (artifacts, text) =>
              toolUi.record(SHOW_ARTIFACT_TOOL_NAME, text, {
                artifacts: redact ? redact(artifacts) : artifacts,
              }),
          )
        : undefined;
    const withShowArtifact = (tools: readonly AnyTool[]) =>
      showArtifact
        ? tools.map((tool) => (tool.name === SHOW_ARTIFACT_TOOL_NAME ? showArtifact : tool))
        : tools;
    const drainNote = () => {
      const parts: string[] = [];
      const placed = context.sandbox.uploads?.placedNote?.(thread.id);

      if (placed) parts.push(placed);

      if (pendingToolNotices.length > 0) {
        parts.push(...pendingToolNotices.splice(0).map((notice) => `[runtime notice] ${notice}`));
      }

      return parts.length > 0 ? parts.join("\n") : undefined;
    };
    const noted = (tools: readonly AnyTool[]) =>
      withPlacedUploads(wakingTools(withShowArtifact(tools), wake), drainNote);
    const current = () => {
      const live = context.boxes.get(thread.id)?.tools;
      const tools = live && noted(live);
      return tools && redact ? redactingTools(tools, redact) : tools;
    };

    let answered = false;
    const toolNames = new Map<string, string>();
    const forward = ((event, source) => {
      if (!answered && FIRST_OUTPUT.has(event.type)) {
        answered = true;
        clock.mark("first output");
      }

      if (event.type === "text") sandboxReporter.ready();

      if (event.type === "tool_start") {
        toolNames.set(event.tool.id, event.tool.name);

        if (redact && event.tool.ui) {
          send({ ...event, tool: { ...event.tool, ui: redact(event.tool.ui) } }, source);
          return;
        }
      }

      if (event.type === "tool_ui_delta" && redact) {
        send({ ...event, delta: redact(event.delta) }, source);
        return;
      }

      if (
        event.type === "tool_end" &&
        !event.artifacts &&
        toolNames.get(event.id) === SHOW_ARTIFACT_TOOL_NAME
      ) {
        const ui = toolUi.takeLive(SHOW_ARTIFACT_TOOL_NAME, event.output ?? "");

        if (ui?.artifacts?.length) {
          send({ ...event, artifacts: ui.artifacts }, source);
          return;
        }
      }

      send(event, source);
    }) as Emit;

    const sessionContextOf = async () => {
      const runningProcesses = box.runtime
        ? await box.runtime
            .listProcesses()
            .then((list) =>
              list.flatMap((proc) =>
                proc.status === "running"
                  ? [{ id: proc.id, command: redact ? redact(proc.command) : proc.command }]
                  : [],
              ),
            )
            .catch(() => [])
        : [];
      const isLocal = !sandboxProvider(thread) && context.sandbox.local?.(thread.id) !== false;
      return sessionContextInstructions(thread, {
        platform: isLocal ? process.platform : undefined,
        arch: isLocal ? process.arch : undefined,
        runningProcesses,
      });
    };

    const assembled = (attended: boolean, agentId: string, projectText?: string) => {
      const skills = state.record.skillListing;
      const envNames = env?.map(({ name }) => name);
      const forking = attended && !thread.forkOf;
      const savingEnvironment = sandboxProvider(thread) !== undefined;
      const paths = context.sandbox.paths?.(thread.id);
      const tools = toolsForRun({
        sandbox: context.sandbox,
        thread,
        tools: noted(box.tools),
        model,
        computer,
        current,
        paths,
        initialForks: thread.liveForks,
        redact,
        mcp: mcp && {
          tools: mcp.tools,
          current: () => mcpPool.get(thread.id)?.tools,
        },
        attended,
        repoAccess,
        defineGoal: (goal) => activeRun(thread.id)?.save({ goal }),
        memory:
          state.record.memory &&
          (async (command) => {
            const answer = await context.call("memory.notes", {
              runId,
              command: redact ? redact(command) : command,
            });
            return redact ? redact(answer) : answer;
          }),
        cockpit:
          state.record.cockpit &&
          (async (command) => {
            const answer = await context.call("cockpit.read", { runId, command });
            return redact ? redact(answer) : answer;
          }),
        forks: forking
          ? createForkHost({
              runId,
              thread,
              sandbox: context.sandbox,
              call: context.call,
              redact,
            })
          : undefined,
        saveEnvironment: savingEnvironment
          ? (signal?: AbortSignal) => saveEnvironment({ context, thread, runId, signal })
          : undefined,
        emit: (event) => forward(event),
        createSubagent: ({ type, id: subagentId, tools }) =>
          context.createAgent({
            thread,
            id: `${agentId}-${subagentId}`,
            attended: false,
            machine: sandboxProvider(thread),
            tools,
            skills,
            skillsUnavailable: run.skillsUnavailable,
            envNames,
            paths,
            mcp: mcp?.note,
            project: projectText,
            webSearch: type === "general" ? secrets.webSearch : undefined,
            lens: secrets.lens,
            model,
            role: type,
          }).agent,
      });
      return { skills, envNames, forking, tools, paths };
    };

    const hostedInput = async (
      kind: "claude" | "codex",
      options?: { attended?: boolean },
    ): Promise<RunInput> => {
      const attended = options?.attended !== false;
      await wake();
      const cwd =
        (await context.sandbox.workspace(thread.id)) ??
        context.sandbox.paths?.(thread.id)?.workspace ??
        process.cwd();
      const token = kind === "claude" ? secrets.claudeToken : secrets.codexToken;
      const projectText = kind === "claude" ? projectInstructions(await projectOf()) : "";
      const sessionContext = await sessionContextOf();
      promptBuilt = true;
      const { skills, envNames, forking, tools, paths } = assembled(
        attended,
        `run-${runId}`,
        projectText,
      );
      const effectivePaths = paths ?? SANDBOX_PATHS;
      const trustedParts = [
        codingInstructions(CODING_MAX_TURNS, attended, sandboxProvider(thread), {
          webSearch: Boolean(secrets.webSearch),
        }),
        skillsInstructions(skills ?? [], run.skillsUnavailable ?? []),
        environmentInstructions(envNames ?? []),
        mcpInstructions(mcp?.note),
      ];

      if (forking) trustedParts.push(forkInstructions());

      trustedParts.push(
        "Use the aven tools for files, commands, git, processes, artifacts, memory and goals.",
      );
      const noticesBlock =
        runtimeNotices.length > 0
          ? [
              "<runtime_notices>",
              ...runtimeNotices.map((line) => `- ${line.replaceAll("</runtime_notices>", "")}`),
              "</runtime_notices>",
            ].join("\n")
          : "";
      const instructions = [
        forPaths(trustedParts.filter((part) => part.length > 0).join("\n\n"), effectivePaths),
        sessionContext,
        noticesBlock,
        memoryInstructions(state.record.memory),
        projectText,
      ]
        .filter((part) => part.length > 0)
        .join("\n\n");
      return createHostedRunInput(kind, {
        token,
        workspace: () => Promise.resolve(cwd),
        env,
        secrets,
        caller: context,
        machine: sandboxProvider(thread),
        instructions,
        subagentInstructions: (type) => {
          const subTrusted = forPaths(
            [
              subagentInstructions(type, sandboxProvider(thread)),
              skillsInstructions(skills ?? [], run.skillsUnavailable ?? []),
              environmentInstructions(envNames ?? []),
              mcpInstructions(mcp?.note),
            ]
              .filter(Boolean)
              .join("\n\n"),
            effectivePaths,
          );
          return [subTrusted, projectText].filter(Boolean).join("\n\n");
        },
        model: kind === "claude" ? state.record.claudeModel : state.record.codexModel,
        effort: kind === "claude" ? state.record.claudeEffort : state.record.codexEffort,
        questions: attended,
        tools: {
          catalog: tools,
          questions: attended,
          emit: forward,
          webSearch: secrets.webSearch,
        },
      });
    };

    return {
      runId,
      thread,
      run,
      clock,
      backend,
      current,
      get record() {
        return state.record;
      },
      save: run.save,
      async build(id, attended) {
        const [projectText, sessionContext] = await Promise.all([
          projectOf().then(projectInstructions),
          sessionContextOf(),
        ]);
        promptBuilt = true;
        const { skills, envNames, forking, tools, paths } = assembled(attended, id, projectText);
        const { agent, compaction } = context.createAgent({
          thread,
          id,
          attended,
          forks: forking,
          machine: sandboxProvider(thread),
          paths,
          tools,
          skills,
          skillsUnavailable: run.skillsUnavailable,
          envNames,
          mcp: mcp?.note,
          memory: state.record.memory,
          project: projectText,
          sessionContext,
          runtimeNotices,
          webSearch: secrets.webSearch,
          lens: secrets.lens,
          model,
          compactAfterTokens: state.record.compactAfterTokens,
        });
        return { agent, compaction, contextWindow: model?.contextWindow };
      },
      claudeInput: (options) => hostedInput("claude", options),
      codexInput: (options) => hostedInput("codex", options),
      forward,
      file: (messages) => file(toolUi.attach(messages)),
      stopIfCancelled,
    };
  }

  async function phases(scope: RunScope, message?: RunMessage): Promise<DurableEnd> {
    let end: DurableEnd = { type: "response", messages: [] };

    if (scope.record.phase === "chat") end = await runChat(scope, message);

    const goal = scope.record.goal;

    if (goal && scope.record.phase === "goal") return runGoal(scope, goal);

    if (goal && scope.record.phase === "report") return reportOnGoal(scope, goal);

    return end;
  }

  async function runChat(scope: RunScope, message?: RunMessage): Promise<DurableEnd> {
    const { runId, thread, run, backend, save, build } = scope;
    let followed: FollowedRun | undefined;
    let turns = 0;
    const inFlightTools = new Set<string>();
    let unkeyedInFlight = 0;
    const isHosted = backend.kind === "claude" || backend.kind === "codex";
    const send = scope.forward;
    const notifyBudget = (notice: string, tag: string) => {
      if (!followed) return;

      void backend.steer(followed.durableId, notice, `${tag}-${runId}`).catch((error: unknown) => {
        console.warn(`Could not send ${tag} notice to run ${runId}:`, errorMessage(error));
      });
    };
    const forward: Emit = (event, source) => {
      send(event, source);
      let stepped = false;

      if (isHosted) {
        if (event.type === "tool_start") {
          if (inFlightTools.size === 0 && unkeyedInFlight === 0) stepped = true;

          if (event.tool.id) inFlightTools.add(event.tool.id);
          else unkeyedInFlight += 1;
        } else if (event.type === "tool_end") {
          if (!inFlightTools.delete(event.id) && unkeyedInFlight > 0) unkeyedInFlight -= 1;
        }
      } else if (event.type === "usage") {
        stepped = true;
      }

      if (!stepped) return;

      turns += 1;

      if (turns === HAND_OFF_TURN) notifyBudget(HAND_OFF_NOTICE, "hand-off");
      else if (turns === WRAP_UP_TURN) notifyBudget(WRAP_UP_NOTICE, "wrap-up");
    };

    if (scope.record.durableId) {
      if (!backend.capabilities.restart) throw new Error(backendRefusal(backend.kind, "restart"));

      followed = await backend.rejoin(
        scope.record.durableId,
        await inputFor(backend, scope, true, () => build(scope.record.agentId, true)),
        outbox.cursor(runId, scope.record.durableId),
        forward,
      );
    } else if (scope.record.kind === "start") {
      followed = await backend.start(
        runId,
        thread.id,
        await promptOf(
          scope.record,
          context.sandbox,
          context.sandbox.paths?.(scope.record.thread.id),
        ),
        await inputFor(backend, scope, true, () => build(scope.record.agentId, true)),
        forward,
      );
    } else {
      if (!backend.capabilities.question) throw new Error(backendRefusal(backend.kind, "question"));

      const asked = await backend.asked(thread.id);

      if (!asked) throw new Error("This thread has no question waiting for an answer");

      save({ agentId: asked.agentId });
      const resume = message?.type === "run.resume" ? message : undefined;
      const { interaction } = parseAgentContinuation(resume?.continuation);
      const restored = await inputFor(backend, scope, true, () => build(asked.agentId, true));
      followed = await backend.answer(
        asked,
        interaction,
        parseAgentInteractionResponse(resume?.response),
        () => restored,
        forward,
      );
    }

    save({ durableId: followed.durableId });
    scope.clock.mark("started");
    run.followed = followed;
    await handOverSteers(run, backend, followed.durableId);

    if (run.cancelReason) void followed.cancel();

    const end = await followed.done;

    if (end.type !== "error") {
      save({ turn: backend.transcriptTurn(followed.durableId, end) });
      await scope.file(end.messages);
    } else {
      await scope.file(await backend.unfinishedMessages(followed.durableId)).catch(() => undefined);
    }

    const truncated = end.type === "response" ? truncatedOutputError(end.messages) : undefined;

    if (truncated) {
      save({ goal: undefined });
      return { type: "error", error: truncated };
    }

    if (end.type === "response" && scope.record.goal) save({ phase: "goal" });
    else save({ goal: undefined });

    return end;
  }

  async function handOverSteers(run: Live, backend: AgentBackend, durableId: string) {
    for (const { steerId, message } of run.steers.splice(0)) {
      await backend.steer(durableId, message, steerId).catch((error: unknown) => {
        console.warn(`Could not hand a message to run ${durableId}:`, errorMessage(error));
      });
    }
  }

  async function runGoal(scope: RunScope, goal: GoalRequest): Promise<DurableEnd> {
    const { runId, run, backend, save, build, forward } = scope;

    if (!backend.capabilities.goals) throw new Error(backendRefusal(backend.kind, "goals"));

    scope.stopIfCancelled();
    const exec = scope.current()?.find((tool) => tool.name === "exec_command");
    const input = await inputFor(backend, scope, false, () => build(`goal-${runId}`, false));
    const working = await backend.startGoal({
      runId,
      request: goal,
      input,
      verify: verifyWith(exec, goal.verifyCommands ?? []),
      onEvent: forward,
      onSession: async (session, messages) =>
        scope.file([goalSessionMessage(session), ...withoutPrompt(messages)]),
      state: scope.record.goalState ?? { sessions: {} },
      saveState: (goalState) => save({ goalState: structuredClone(goalState) }),
      cursorOf: (durableId) => outbox.cursor(runId, durableId),
    });
    run.followed = working;
    run.goal = working;

    if (run.cancelReason) void working.cancel();

    const goalEnd = await working.done;

    if (goalEnd.type === "error") {
      save({ goal: undefined });
      return goalEnd;
    }

    save({ phase: "report" });
    return reportOnGoal(scope, goal, goalEnd);
  }

  async function reportOnGoal(
    scope: RunScope,
    goal: GoalRequest,
    goalEnd?: Exclude<GoalEnd, { type: "error" }>,
  ): Promise<DurableEnd> {
    const { runId, thread, run, backend, save, build, forward } = scope;
    scope.stopIfCancelled();
    const reportAgent = await inputFor(backend, scope, false, () =>
      build(`run-${runId}-report`, false),
    );
    let closing: FollowedRun;
    const { reportId } = scope.record;

    if (reportId) {
      closing = await backend.rejoin(
        reportId,
        reportAgent,
        outbox.cursor(runId, reportId),
        forward,
      );
    } else {
      if (!goalEnd) throw new Error("The goal's outcome is gone, so it cannot be reported");

      closing = await backend.start(
        `${runId}-report`,
        thread.id,
        goalReport(goal.objective, goalEnd),
        reportAgent,
        forward,
      );
    }

    save({ reportId: closing.durableId });
    run.followed = closing;
    const closed = await closing.done;

    if (closed.type !== "error") await scope.file(withoutPrompt(closed.messages));

    const truncated =
      closed.type === "response" ? truncatedOutputError(closed.messages) : undefined;

    if (truncated) return { type: "error", error: truncated };

    return closed;
  }

  function finish(runId: string, end: DurableEnd, cancelReason?: string) {
    if (context.stopped()) return;

    report(runId, (seq) =>
      end.type === "error"
        ? { type: "run.end", runId, seq, outcome: "error", error: cancelReason ?? end.error }
        : {
            type: "run.end",
            runId,
            seq,
            outcome: end.type,
            continuation: end.type === "interaction" ? end.continuation : undefined,
          },
    );
    const record = records.get(runId);

    if (record) records.save({ ...record, done: true });
  }

  function track(task: Promise<void>) {
    tasks.add(task);
    void task.finally(() => tasks.delete(task));
    return task;
  }

  return {
    live,

    start(message: RunMessage) {
      const record: RunRecord = {
        runId: message.runId,
        thread: message.thread,
        model: storedModel(message.model),
        claudeModel: message.claudeModel,
        claudeEffort: message.claudeEffort,
        codexModel: message.codexModel,
        codexEffort: message.codexEffort,
        kind: message.type === "run.start" ? "start" : "answer",
        prompt: message.type === "run.start" ? message.prompt : undefined,
        compact: message.type === "run.start" ? message.compact : undefined,
        compactAfterTokens: message.compactAfterTokens,
        mentions: message.type === "run.start" ? message.mentions : undefined,
        skills: message.skills,
        memory: message.memory,
        cockpit: message.cockpit,
        agentId: `run-${message.runId}`,
        turn: 0,
        phase: "chat",
        backend: namedBackend(message.backend) ?? "native",
      };
      outbox.open(message.runId);
      records.save(record);
      return track(execute(record, message, messageSecrets(message)));
    },

    restore(runId: string, secrets?: RunSecrets) {
      const record = records.get(runId);

      if (!record) {
        outbox.open(runId);
        finish(runId, { type: "error", error: RUN_GONE });
        return;
      }

      if (record.done || live.has(runId)) return;

      return track(execute(record, undefined, secrets ?? {}));
    },

    async steer({
      runId,
      steerId,
      prompt,
      mentions,
      attachments,
    }: SteerParams): Promise<SteerResult> {
      const run = live.get(runId);
      const record = records.get(runId);

      if (!run || !record || record.done) return { status: "closed" };

      const backend = await context.backend(record.backend);

      if (!backend.capabilities.steering) {
        return { status: "refused", reason: backendRefusal(backend.kind, "steering") };
      }

      if (record.compact) {
        return { status: "refused", reason: "The conversation is being compacted" };
      }

      if (record.phase === "report") {
        return {
          status: "refused",
          reason: "The agent is writing up how the goal ended: wait for it to finish",
        };
      }

      const paths = context.sandbox.paths?.(record.thread.id);
      const message = attachments?.length
        ? await promptWith(
            prompt,
            record.thread.id,
            await keepAttachments(context.sandbox, record.thread.id, attachments),
            context.sandbox,
            { mentions, skills: record.skillListing, paths },
          )
        : sentPrompt(prompt, { mentions, skills: record.skillListing, paths });

      if (record.phase === "goal") {
        const taken = (await run.goal?.steer(message, steerId)) ?? false;
        return { status: taken ? "queued" : "closed" };
      }

      if (!record.durableId) {
        run.steers.push({ steerId, message });
        return { status: "queued" };
      }

      const taken = await backend.steer(record.durableId, message, steerId);

      return { status: taken ? "queued" : "closed" };
    },

    async drain(runId: string, reason: RunDrainReason) {
      const run = live.get(runId);
      const record = records.get(runId);

      if (!run || !record || record.done || run.drained) return;

      if (record.compact || record.phase === "report") return;

      const backend = await context.backend(record.backend);

      if (!backend.capabilities.steering || run.drained) return;

      run.drained = true;
      const steerId = `drain-${runId}-${reason}`;
      const prompt = DRAIN_PROMPTS[reason];

      if (record.phase === "goal") {
        await run.goal?.steer(prompt, steerId).catch(() => false);
        return;
      }

      if (!record.durableId) {
        run.steers.push({ steerId, message: prompt });
        return;
      }

      await backend.steer(record.durableId, prompt, steerId).catch(() => false);
    },

    async cancel(runId: string, reason: string) {
      const run = live.get(runId);

      if (run) {
        run.cancelReason = reason;
        void run.followed?.cancel();
        return;
      }

      const record = records.get(runId);

      if (!record || record.done) return;

      if (record.durableId)
        await (await context.backend(record.backend)).cancelRun(record.durableId);

      outbox.attach(runId, Number.MAX_SAFE_INTEGER);
      finish(runId, { type: "error", error: reason }, reason);
    },

    forget(runId: string) {
      records.delete(runId);
    },

    async close() {
      await Promise.allSettled(tasks);
      await mcpPool.close();
    },
  };
}
