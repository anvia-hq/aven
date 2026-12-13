import { Agent, type AgentMemoryOptions, type AnyTool, type MemoryStore } from "@anvia/core";

import { compactionFor, resolveAgentModel } from "./agent-model";
import { activityLabelOf, THINKING_LABEL } from "./bot-activity";
import { botInstructions } from "./bot-instruction";
import { lensObservability } from "./lens";
import { SANDBOX_PATHS } from "./sandbox-paths";
import { withStrictToolOutput } from "./strict-tool-output";
import { createToolUiRecorder } from "./tool-ui";
import { createApiTools } from "./tools/api";
import { ASK_QUESTION_TOOL_NAME, createAskQuestionTool } from "./tools/ask-question";
import { createCreateBotTool } from "./tools/create-bot";
import { createDeleteBotTool } from "./tools/delete-bot";
import { createGenerativeUiTools } from "./tools/generative-ui";
import { createGoalTools } from "./tools/goals";
import { createListBotsTool } from "./tools/list-bots";
import { createMcpServerTools } from "./tools/mcp-servers";
import { ASK_PROVIDER_KEY_TOOL_NAME, createProviderTools } from "./tools/providers";
import { createReadProjectFileTool } from "./tools/read-project-file";
import { createReactToMessageTool } from "./tools/react-to-message";
import { createThreadTools } from "./tools/threads";
import { createCockpitTool } from "./tools/cockpit";
import { createMemoryTool } from "./tools/memory";
import { createScheduleTools } from "./tools/schedules";
import { createSendMessageTool, SEND_MESSAGE_TOOL_NAME } from "./tools/send-message";
import { createUpdateSelfTool } from "./tools/update-self";
import { createWebFetchTool } from "./tools/web-fetch";
import { createWebSearchTool } from "./tools/web-search";
import type { McpNote, ModelSource, SandboxPaths, SkillListing, ToolUiRecorder } from "./types";
import type {
  AskQuestion,
  CockpitHost,
  CreateBot,
  DeleteBot,
  GoalHost,
  ImageFiles,
  McpServersHost,
  MemoryHost,
  ProjectFilesHost,
  ProvidersHost,
  ReactToMessage,
  ScheduleHost,
  SendMessage,
  ApiHost,
  ThreadsHost,
  UpdateSelf,
} from "./tools/types";
import type {
  BotPeer,
  BotReplyProject,
  CockpitAccess,
  RunLens,
  RunMemory,
  RunWebSearch,
  ToolUiPayload,
} from "@aven/protocol/types";

export const BOT_MAX_TURNS = 200;

type BotPartsOptions = {
  paths?: SandboxPaths;
  name: string;
  handle: string;
  instruction: string;
  send: SendMessage;
  react?: ReactToMessage;
  computer?: readonly AnyTool[];
  createBot?: CreateBot;
  deleteBot?: DeleteBot;
  peers: readonly BotPeer[];
  goals?: GoalHost;
  schedules?: ScheduleHost;
  timezone?: string;
  description?: string;
  askQuestion?: AskQuestion;
  updateSelf?: UpdateSelf;
  skills?: readonly SkillListing[];
  mcp?: { tools: readonly AnyTool[]; note: McpNote };
  mcpServers?: McpServersHost;
  providers?: ProvidersHost;
  threads?: ThreadsHost;
  api?: ApiHost;
  notes?: { memory: RunMemory; host: MemoryHost };
  cockpit?: { access: CockpitAccess; host: CockpitHost; files?: ImageFiles };
  context?: string;
  projects?: readonly BotReplyProject[];
  projectFiles?: ProjectFilesHost;
  webSearch?: RunWebSearch;
  onUi?: (ui: ToolUiPayload) => void | Promise<void>;
};

type BotAgentOptions = ModelSource &
  BotPartsOptions & {
    id: string;
    memory: AgentMemoryOptions;
    compactAfterTokens?: number;
    lens?: RunLens;
    onActivity?: (label: string | null) => void;
  };

export function botAgentParts(options: BotPartsOptions) {
  const {
    name,
    handle,
    instruction,
    send,
    react,
    computer = [],
    createBot,
    deleteBot,
    peers,
    askQuestion,
    goals,
    schedules,
    timezone,
    description = "",
    updateSelf,
    skills,
    mcp,
    mcpServers,
    providers,
    threads,
    api,
    notes,
    cockpit,
    context,
    projects,
    projectFiles,
    paths,
    webSearch,
    onUi,
  } = options;

  const toolUi = createToolUiRecorder();

  return {
    toolUi,
    instructions: botInstructions({
      name,
      handle,
      instruction,
      computer: computer.length > 0,
      createBots: Boolean(createBot),
      deleteBots: Boolean(deleteBot),
      questions: Boolean(askQuestion),
      reactions: Boolean(react),
      goals: Boolean(goals),
      schedules: schedules && timezone ? { timezone } : undefined,
      peers,
      self: updateSelf ? { description } : undefined,
      skills,
      mcp: mcp?.note,
      mcpServers: Boolean(mcpServers),
      providers: providers ? { keyForm: Boolean(providers.askKey) } : undefined,
      threads: Boolean(threads),
      cockpit: Boolean(cockpit),
      api: Boolean(api),
      notes: notes?.memory,
      context,
      projects,
      readProjects: Boolean(projectFiles),
      paths: paths ?? SANDBOX_PATHS,
    }),
    maxTurns: BOT_MAX_TURNS,
    tools: [
      createSendMessageTool(send, (artifacts, text) =>
        toolUi.record(SEND_MESSAGE_TOOL_NAME, text, { artifacts }),
      ),
      createListBotsTool(() => peers),
      ...reacting(react),
      ...computer,
      ...asking(askQuestion, toolUi),
      ...working(goals),
      ...scheduling(schedules && timezone ? schedules : undefined),
      ...makingBots(createBot),
      ...deletingBots(deleteBot),
      ...changingSelf(updateSelf),
      ...usingMcp(mcp),
      ...keepingMcpServers(mcpServers),
      ...keepingProviders(providers, toolUi),
      ...workingThreads(threads),
      ...usingApi(api),
      ...keepingNotes(notes?.host),
      ...workingCockpit(cockpit),
      ...readingProjects(projectFiles),
      ...webFetching(computer),
      ...searching(webSearch),
      ...createGenerativeUiTools({ interactiveForm: false, onRender: onUi }),
    ].map(withStrictToolOutput),
  };
}

export function createBotAgent(options: BotAgentOptions) {
  const { id, memory, compactAfterTokens, onActivity, ...rest } = options;
  const agentModel = resolveAgentModel(rest);
  const parts = botAgentParts(rest);
  const compaction = compactionFor(rest, agentModel.model, compactAfterTokens, undefined, {
    instructions: parts.instructions,
    tools: parts.tools,
  });
  const store = wrapMemoryStore(memory.store, parts.toolUi);

  return new Agent({
    ...agentModel,
    id: `bot-${id}`,
    instructions: parts.instructions,
    lifecycle: onActivity && {
      onStart: () => onActivity(THINKING_LABEL),
      onToolStart: ({ toolName, input }) => onActivity(activityLabelOf(toolName, input)),
      onToolFinish: () => onActivity(THINKING_LABEL),
      onFinish: () => onActivity(null),
      onError: () => onActivity(null),
    },
    maxTurns: parts.maxTurns,
    observability: lensObservability(options.lens),
    memory: compaction ? { ...memory, store, compaction } : { ...memory, store },
    tools: parts.tools,
  });
}

const readingProjects = (host?: ProjectFilesHost) =>
  host ? [createReadProjectFileTool(host)] : [];
const searching = (webSearch?: RunWebSearch) =>
  webSearch ? [createWebSearchTool({ apiKey: webSearch.apiKey })] : [];
const webFetching = (computer: readonly AnyTool[]) =>
  computer.length === 0 ? [createWebFetchTool()] : [];
const usingApi = (host?: ApiHost) => (host ? createApiTools(host) : []);
const reacting = (react?: ReactToMessage) => (react ? [createReactToMessageTool(react)] : []);
const keepingNotes = (host?: MemoryHost) => (host ? [createMemoryTool(host)] : []);
const workingCockpit = (cockpit?: {
  access: CockpitAccess;
  host: CockpitHost;
  files?: ImageFiles;
}) => (cockpit ? [createCockpitTool(cockpit.host, cockpit.access, cockpit.files)] : []);
const working = (goals?: GoalHost) => (goals ? createGoalTools(goals) : []);
const scheduling = (schedules?: ScheduleHost) => (schedules ? createScheduleTools(schedules) : []);
const asking = (askQuestion: AskQuestion | undefined, toolUi: ToolUiRecorder) =>
  askQuestion
    ? [
        createAskQuestionTool(askQuestion, (via, text) =>
          toolUi.record(ASK_QUESTION_TOOL_NAME, text, {
            relayed: { handle: via.handle, text: via.text },
          }),
        ),
      ]
    : [];
const makingBots = (createBot?: CreateBot) => (createBot ? [createCreateBotTool(createBot)] : []);
const deletingBots = (deleteBot?: DeleteBot) => (deleteBot ? [createDeleteBotTool(deleteBot)] : []);
const changingSelf = (updateSelf?: UpdateSelf) =>
  updateSelf ? [createUpdateSelfTool(updateSelf)] : [];
const usingMcp = (mcp?: { tools: readonly AnyTool[] }) => (mcp ? mcp.tools : []);
const keepingMcpServers = (host?: McpServersHost) => (host ? createMcpServerTools(host) : []);
const keepingProviders = (host: ProvidersHost | undefined, toolUi: ToolUiRecorder) =>
  host
    ? createProviderTools(host, (provider, text) =>
        toolUi.record(ASK_PROVIDER_KEY_TOOL_NAME, text, { provider }),
      )
    : [];
const workingThreads = (host?: ThreadsHost) => (host ? createThreadTools(host) : []);

function wrapMemoryStore(store: MemoryStore, toolUi: ToolUiRecorder): MemoryStore {
  const wrapped: MemoryStore = {
    get inspector() {
      return store.inspector;
    },
    get compaction() {
      return store.compaction;
    },
    load: (options) => store.load(options),
    append: (options) => store.append({ ...options, messages: toolUi.attach(options.messages) }),
    clear: (options) => store.clear(options),
  };

  if (store.loadVersioned) wrapped.loadVersioned = (options) => store.loadVersioned!(options);

  if (store.recordError) wrapped.recordError = (options) => store.recordError!(options);

  return wrapped;
}
