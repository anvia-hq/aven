import type {
  BotMemoryParams,
  BotPeer,
  BotReplyInfo,
  BotReplyProject,
  CockpitAccess,
  ComputerState,
  ControlPlaneToRuntime,
  MachineOp,
  McpConnectResult,
  MessageMention,
  RunAttachment,
  ProcessLogs,
  ProcessView,
  RepoAccess,
  RunEnvVar,
  RunEvent,
  RunGithub,
  RunIdentityCredential,
  RunMemory,
  RunModel,
  RunSkill,
  RunThreadInfo,
  RunWebSearch,
  RunLens,
  RuntimeCalls,
  RuntimeToControlPlane,
  SteerResult,
  ToolUiPayload,
} from "@aven/protocol/types";
import type {
  AskQuestion,
  CockpitHost,
  ComputerHost,
  CreateBot,
  DeleteBot,
  ForkHost,
  GoalHost,
  ImageFiles,
  McpServersHost,
  MemoryHost,
  ProvidersHost,
  ReactToMessage,
  ScheduleHost,
  SendMessage,
  TakenChanges,
  ApiHost,
  ProjectFilesHost,
  ThreadsHost,
  UpdateSelf,
} from "@aven/agents/tools/types";
import type { Agent, AgentMemoryOptions, AgentPrompt, AnyTool } from "@anvia/core";
import type {
  KeptAttachment,
  MachineProvider,
  McpNote,
  SandboxPaths,
  SkillListing,
  SubagentType,
} from "@aven/agents/types";
import type {
  DefinedGoal,
  DurableAgentRegistration,
  DurableRun,
  DurableRuntime,
} from "@anvia/durable";
import type { SandboxRuntime } from "@anvia/sandbox";
import type { GoalRequest } from "@aven/agents/tools/define-goal";
import type { RunOutbox } from "./runs/run-outbox";
import type { RunRecords } from "./runs/run-records";
import type { IdleRelease } from "./sandboxes/idle-release";
import type { ProcessEndWatch } from "./processes/process-end-watch";
import type { ArtifactStore } from "./files/artifacts";
import type { UploadStore } from "./files/uploads";
import type { SkillStore } from "./files/skills";
import type {
  AgentBackendSet,
  DurableEnd,
  GoalState,
  Emit,
  RunInput,
  FollowedRun,
  AgentBackend,
  CommandResult,
  Source,
} from "@aven/agent-backend/types";

export type BotReplyMessage = Extract<ControlPlaneToRuntime, { type: "bot.reply" }>;

export type CreateBotReplyAgent = (input: {
  bot: BotReplyInfo;
  model: RunModel;
  send: SendMessage;
  react: ReactToMessage;
  onUi?: (ui: ToolUiPayload) => void | Promise<void>;
  onActivity?: (label: string | null) => void;
  memory: AgentMemoryOptions;
  computer: readonly AnyTool[];
  paths?: SandboxPaths;
  createBot?: CreateBot;
  deleteBot?: DeleteBot;
  askQuestion?: AskQuestion;
  goals: GoalHost;
  schedules: ScheduleHost;
  peers: BotPeer[];
  updateSelf: UpdateSelf;
  skills: readonly SkillListing[];
  mcp?: { tools: readonly AnyTool[]; note: McpNote };
  mcpServers: McpServersHost;
  providers: ProvidersHost;
  threads: ThreadsHost;
  api?: ApiHost;
  notes?: { memory: RunMemory; host: MemoryHost };
  cockpit?: { access: CockpitAccess; host: CockpitHost; files?: ImageFiles };
  context?: string;
  projects?: readonly BotReplyProject[];
  projectFiles?: ProjectFilesHost;
  webSearch?: RunWebSearch;
  lens?: RunLens;
}) => Pick<Agent<unknown>, "generate">;

export type BotRepliesContext = {
  sandbox: ThreadWorkspaces;
  backends?: AgentBackendSet;
  machines?: ThreadWorkspaces;
  machineCall?: (botId: string) => MachineCall;
  createAgent: CreateBotReplyAgent;
  send(message: RuntimeToControlPlane): boolean;
  call<M extends keyof RuntimeCalls>(
    method: M,
    params: RuntimeCalls[M]["params"],
  ): Promise<RuntimeCalls[M]["result"]>;
  boxes: Map<string, ThreadSandbox>;
  starting(botId: string): Promise<void>;
  finished(botId: string): void;
  pause?: (ms: number, signal?: AbortSignal) => Promise<void>;
};

export type SteerParams = {
  runId: string;
  steerId: string;
  prompt: string;
  mentions?: MessageMention[];
  attachments?: RunAttachment[];
};

export type ControlPlaneCallsContext = {
  send(message: RuntimeToControlPlane): boolean;
  timeoutMs: number;
};

export type ViewerLink = {
  send(message: RuntimeToControlPlane): void;
  sendBinary(frame: Uint8Array): void;
  buffered(): number;
};

export type GoalContext = { verify: () => Promise<CommandResult[]> };

export type GoalJournal = {
  runtime: DurableRuntime;
  goal: DefinedGoal;
  contexts: Map<string, GoalContext>;
  registerOrKeep(input: RunInput): Promise<void>;
  follow(run: DurableRun, input: RunInput, onEvent: Emit, options?: FollowOptions): FollowedRun;
  release(agentId: string, end: DurableEnd): Promise<void>;
  revive(agentIds: readonly string[]): Promise<void>;
  steer(durableId: string, prompt: AgentPrompt, requestId: string): Promise<boolean>;
};

export type ToolConcurrencyProbe = (registration: DurableAgentRegistration) => void;

export type FollowOptions = {
  agentId?: string;
  after?: number;
  keepAgent?: boolean;
};

export type ThreadRef = {
  id: string;
  machine?: string;
  organizationId?: string;
  forkOf?: string;
  branch?: string;
  projectId?: string;
  ownerId?: string;
  bot?: boolean;
};

export type Fetched = { branch: string; commit: string; previous: string | null };

export type EnvironmentSetup = { digest: string; output: string };

export type RepositoryAddress = { url: string; host: string; owner: string; name: string };

export type Git = (
  args: string[],
  options: { cwd: string; env?: Record<string, string>; timeoutMs?: number },
) => Promise<CommandOutput>;

export type IdleReleaseContext = {
  sandbox: Pick<ThreadWorkspaces, "release">;
  boxes: Map<string, ThreadSandbox>;
  idleMs: number;
  stopped(): boolean;
  hasRun(threadId: string): boolean;
  isWatched(threadId: string): boolean;
};

export type ResolveHost = (host: string) => Promise<string[]>;

export type ConnectedMcpServer = { id: string; name: string; tools: AnyTool[] };

export type ConnectedMcp = {
  tools: AnyTool[];
  servers: ConnectedMcpServer[];
  results: McpConnectResult[];
  note: McpNote;
  close(): Promise<void>;
};

export type ProcessEndWatchContext = {
  box(threadId: string): ThreadSandbox | undefined;
  send(message: RuntimeToControlPlane): boolean;
  hasRun(threadId: string): boolean;
  stopped(): boolean;
  pollMs?: number;
};

export type BotMemoryCall = (params: BotMemoryParams) => Promise<unknown>;

export type CommandOutput = { code: number; stdout: string; stderr: string; timedOut?: true };

export type CreateRuntimeAgent = (input: {
  thread: RunThreadInfo;
  id: string;
  attended: boolean;
  tools: readonly AnyTool[];
  skills?: readonly SkillListing[];
  skillsUnavailable?: readonly string[];
  envNames?: readonly string[];
  paths?: SandboxPaths;
  machine?: MachineProvider;
  mcp?: McpNote;
  memory?: RunMemory;
  project?: string;
  sessionContext?: string;
  runtimeNotices?: readonly string[];
  webSearch?: RunWebSearch;
  lens?: RunLens;
  forks?: boolean;
  model?: RunModel;
  role?: SubagentType;
  compact?: boolean;
  compactAfterTokens?: number | null;
}) => { agent: Agent<unknown>; compaction?: DurableAgentRegistration["compaction"] };

export type RunMessage = Extract<ControlPlaneToRuntime, { type: "run.start" | "run.resume" }>;

export type DriverContext = {
  backend(kind: string | undefined): Promise<AgentBackend>;
  machineCall?: (threadId: string) => MachineCall;
  records: RunRecords;
  outbox: RunOutbox;
  sandbox: ThreadWorkspaces;
  createAgent: CreateRuntimeAgent;
  call<M extends keyof RuntimeCalls>(
    method: M,
    params: RuntimeCalls[M]["params"],
  ): Promise<RuntimeCalls[M]["result"]>;
  report(
    runId: string,
    make: (seq: number) => Extract<RuntimeToControlPlane, { type: "run.event" | "run.end" }>,
    source?: Source,
  ): void;
  boxes: Map<string, ThreadSandbox>;
  starting(threadId: string): Promise<void>;
  finished(threadId: string, ended?: DurableEnd["type"]): void;
  controlPlane: string;
  stopped(): boolean;
};

export type StoredRunModel = Omit<RunModel, "gatewayToken">;

export type RunRecord = {
  runId: string;
  thread: RunThreadInfo;
  model?: StoredRunModel;
  kind: "start" | "answer";
  prompt?: string;
  compact?: boolean;
  compactAfterTokens?: number | null;
  attachments?: KeptAttachment[];
  mentions?: MessageMention[];
  skills?: RunSkill[];
  skillListing?: SkillListing[];
  memory?: RunMemory;
  cockpit?: CockpitAccess;
  agentId: string;
  durableId?: string;
  turn: number;
  phase: "chat" | "goal" | "report";
  goal?: GoalRequest;
  goalState?: GoalState;
  reportId?: string;
  done?: boolean;
  backend?: string;
  claudeModel?: string;
  claudeEffort?: string;
  codexModel?: string;
  codexEffort?: string;
};

export type RunToolsInput = {
  sandbox: ThreadWorkspaces;
  thread: RunThreadInfo;
  tools: readonly AnyTool[];
  current: () => readonly AnyTool[] | undefined;
  model?: RunModel;
  mcp?: { tools: readonly AnyTool[]; current: () => readonly AnyTool[] | undefined };
  attended: boolean;
  repoAccess: () => Promise<RepoAccess>;
  saveEnvironment?: (signal?: AbortSignal) => Promise<string>;
  defineGoal: (goal: GoalRequest) => void;
  createSubagent: CreateSubagent;
  emit: (event: RunEvent) => void;
  memory?: MemoryHost;
  forks?: ForkHost;
  initialForks?: readonly { id: string; title: string }[];
  cockpit?: CockpitHost;
  computer?: ComputerHost;
  paths?: SandboxPaths;
  redact?: <T>(value: T) => T;
};

export type MachineProcessWatch = {
  begin(threadId: string): Promise<void>;
  end(threadId: string, phase: "settle" | "suspend"): void;
  has(threadId: string): boolean;
};

export type RunnerCallsContext = {
  sandbox: ThreadWorkspaces;
  boxes: Map<string, ThreadSandbox>;
  idle: Pick<IdleRelease, "schedule" | "starting" | "releaseNow">;
  update?: {
    start(release: string | undefined): void;
    busy(): string | undefined;
  };
  processEnds: Pick<ProcessEndWatch, "ignore">;
  machineProcesses: MachineProcessWatch;
  steer(params: SteerParams): Promise<SteerResult>;
  dirs?: string[];
  clone?: (repository: string) => Promise<{ path: string }>;
  stopped?: () => boolean;
};

export type ThreadArtifacts = Pick<ArtifactStore, "save" | "keep" | "read">;

export type UploadPlacement = {
  settle(threadId: string): Promise<void>;
  placed(threadId: string, name: string): string | undefined;
  claim(threadId: string, name: string): void;
  placedNote(threadId: string): string | undefined;
};

export type MachineCall = (op: MachineOp, args?: unknown) => Promise<unknown>;

export type MachineCallsContext = Pick<
  RunnerCallsContext,
  "sandbox" | "boxes" | "idle" | "machineProcesses" | "stopped"
>;

export type RuntimeOptions = {
  url: string;
  token: string;
  build?: string;
  host?: boolean;
  githubLogin?: () => Promise<string | null>;
  dirs?: string[];
  clone?: (repository: string) => Promise<{ path: string }>;
  update?: (release: string | undefined) => void;
  createAgent?: CreateRuntimeAgent;
  createBotAgent?: CreateBotReplyAgent;
  typingPause?: BotRepliesContext["pause"];
  sandbox: ThreadWorkspaces;
  journalPath: string;
  onRefused?: (reason: string) => void;
  callTimeoutMs?: number;
  idleReleaseMs?: number;
  processPollMs?: number;
  statsIntervalMs?: number;
  heartbeatIntervalMs?: number;
  heartbeatTimeoutMs?: number;
};

export type AcquireOptions = {
  lazy?: boolean;
  folder?: () => Promise<string | null>;
};

export type ThreadSandbox = {
  tools: readonly AnyTool[];
  runtime?: SandboxRuntime;
  hasRunningProcesses(): Promise<boolean>;
  processes: ThreadProcesses;
  start?(): Promise<void>;
  state?(): ComputerState;
};

export interface ThreadWorkspaces {
  acquire(
    thread: ThreadRef,
    repo?: () => Promise<RepoAccess>,
    options?: AcquireOptions,
  ): Promise<ThreadSandbox>;
  shell?(
    threadId: string,
    sessionId: string,
  ): { argv: string[]; env: Record<string, string>; hangup: string[] } | undefined;
  workspace(threadId: string): Promise<string | undefined>;
  local?(threadId: string): boolean;
  paths?(threadId: string): SandboxPaths | undefined;
  markTurn?(threadId: string): Promise<boolean>;
  fetchBranch?(threadId: string, access: RepoAccess, branch?: string): Promise<Fetched>;
  takeFork?(threadId: string, forkId: string): Promise<TakenChanges>;
  release(threadId: string): Promise<void>;
  putAway?(threadId: string): Promise<void>;
  running?(): number;
  signInGithub?(threadId: string, github: RunGithub | undefined): Promise<void>;
  signInIdentity?(
    threadId: string,
    identity: RunIdentityCredential | undefined,
    controlPlane: string,
  ): Promise<void>;
  setProjectEnv?(threadId: string, env: readonly RunEnvVar[] | undefined): void;
  readonly artifacts?: ThreadArtifacts;
  readonly uploads?: Pick<UploadStore, "save"> &
    Partial<Pick<UploadStore, "put">> &
    Partial<UploadPlacement>;
  readonly skills?: Pick<SkillStore, "install">;
  dispose(): Promise<void>;
}

export type FetchSkill = (digest: string) => Promise<Uint8Array>;

export type CreateSubagent = (input: {
  type: SubagentType;
  id: string;
  tools: AnyTool[];
}) => Agent<unknown>;

export type FakeControlPlaneOptions = {
  storesTranscripts?: boolean;
  answer?: (message: Extract<RuntimeToControlPlane, { type: "call" }>) => unknown;
};

export type ThreadProcesses = {
  start(command: string): Promise<ProcessView>;
  list(): Promise<ProcessView[]>;
  stop(processId: string): Promise<ProcessView[]>;
  logs(processId: string): Promise<ProcessLogs>;
};

export type Timing = {
  mark(step: string): void;
};

export type Spawned = ReturnType<typeof Bun.spawn>;

export type Terminate = (proc: Spawned) => Promise<void>;

export type Launch = (input: {
  argv: string[];
  cwd: string;
  inside: string;
  env?: Readonly<Record<string, string>>;
}) => Spawned;

export type HostSandboxConfig = {
  home?: string;
  dirs?: string[];
  git?: Git;
};
