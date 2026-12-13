import { runMemoryCommand } from "./modules/memory/commands";
import { memoryService } from "./modules/memory/service";
import { describeError } from "@aven/server-kit/errors";
import { botMemoryStore, memoryStore } from "./memory-store";
import { createGoalDriver } from "./modules/goals/driver";
import { goalsService } from "./modules/goals/service";
import { createBotChats } from "./modules/bots/chats";
import { registeredComputerOf } from "./modules/bots/default-runtime";
import { RemoteBotReplier } from "./modules/bots/remote-replier";
import { BotRunner } from "./modules/bots/runner";
import { botsService } from "./modules/bots/service";
import { preferencesService } from "./modules/preferences/service";
import { createScheduler } from "./modules/schedules/scheduler";
import { createAutomations } from "./modules/automations/service";
import { createAutomationScheduler } from "./modules/automations/scheduler";
import { createWebhooks } from "./modules/webhooks/service";
import { schedulesService } from "./modules/schedules/service";
import { cockpitService } from "./modules/cockpit/service";
import { githubService } from "./modules/github/service";
import { projectsService } from "./modules/projects/service";
import { RemoteRuntime } from "./modules/runs/remote-runtime";
import { LensProxy } from "./modules/lens/proxy";
import { lensSettingsService } from "./modules/lens/service";
import { runIdentities } from "./modules/workload-identity/grants";
import { createRunNarrator } from "./modules/runs/narrator";
import { RunManager } from "./modules/runs/service";
import type { RunEnding } from "./modules/runs/types";
import { runGateway } from "./modules/runtimes/gateway";
import { DEFAULT_GRACE_MS, RuntimeHub } from "./modules/runtimes/hub";
import { localRunnerMode } from "./modules/runtimes/local";
import { reachRunner } from "./modules/runtimes/providers";
import { idleCheckMs } from "@aven/sandbox/idle";
import { LOCAL_RUNTIME_ID, runtimesService } from "./modules/runtimes/service";
import { createPreviewService } from "./modules/preview/service";
import { previewSettings } from "./modules/preview/config";
import { createActionsService } from "./modules/actions/service";
import { createShipService } from "./modules/ship/service";
import { threadWatchService } from "./modules/thread-watch/service";
import { ThreadEventNotes } from "./modules/thread-events/event-notes";
import { createPullRequestWatch } from "./modules/thread-events/pull-request-watch";
import { createWaitingEvents } from "./modules/thread-events/waiting";
import { createThreadWatcher } from "./modules/thread-watch/watcher";
import { botMcp } from "./modules/mcp/bot-access";
import { mcpService } from "./modules/mcp/service";
import { botProviders } from "./modules/providers/bot-access";
import { skillsService } from "./modules/skills/service";
import { ActivityDigests } from "./modules/bots/activity-digest";
import { BotWorld } from "./modules/bots/bot-world";
import { botWorldSource } from "./modules/bots/bot-world-source";
import { fetchBrief, ProjectBriefs } from "./modules/bots/project-briefs";
import { createBotThreads } from "./modules/threads/bot-access";
import { createDiffService } from "./modules/diff/service";
import { createThreadContinuation } from "./modules/threads/continuation";
import { createThreadForks } from "./modules/threads/forks";
import { createProcessEnds } from "./modules/threads/process-ends";
import { processesAnswer } from "./modules/processes/schema";
import { requireUsableRuntime } from "./modules/runtimes/usable";
import { organizationsOf } from "./modules/bot-api/organizations";
import { createBotApi } from "./modules/bot-api/service";
import type { KnownRoute } from "./modules/bot-api/types";
import { createFollowUps } from "./modules/follow-ups/service";
import { createFollowUpGate } from "./modules/follow-ups/gate";
import { suggestFollowUps } from "./modules/follow-ups/suggest";
import { decisionModelService } from "./modules/decision-model/service";
import { followUpDecider, jevModel } from "./modules/decision-model/jev";
import { createThreadMessages } from "./modules/threads/messages";
import { createPullRequestSync } from "./modules/threads/pull-request";
import { createPutAwayThread } from "./modules/threads/put-away";
import { createCloudReconciler } from "./modules/cloud-lifecycle/reconciler";
import { createThreadRetention } from "./modules/threads/retention";
import { threadsService } from "./modules/threads/service";

export const runtimeHub = new RuntimeHub(
  memoryStore,
  (threadId) => projectsService.repoAccess(threadId),
  DEFAULT_GRACE_MS,
  (digest) => skillsService.archive(digest),
  (results) => mcpService.record(results),
  (threadId) => projectsService.folderOf(threadId),
);

const diffService = createDiffService(runtimeHub);

const syncPullRequest = createPullRequestSync({
  thread: (organizationId, id) => threadsService.get(organizationId, id),
  project: (organizationId, projectId) => projectsService.get(organizationId, projectId),
  find: (installationRowId, fullName, branchPrefix) =>
    githubService.findPullRequests(installationRowId, fullName, branchPrefix),
  branch: (organizationId, threadId) => diffService.branch(organizationId, threadId),
  findByBranch: (installationRowId, fullName, branch) =>
    githubService.branchPullRequests(installationRowId, fullName, branch),
  save: (threadId, pullRequests) => threadsService.savePullRequests(threadId, pullRequests),
});

export const previews = createPreviewService({
  settings: previewSettings(),
  usable: async (organizationId, userId, runtimeId) =>
    (await runtimesService.get(organizationId, runtimeId, userId)) !== null,
  online: (runtimeId) => runtimeHub.isOnline(runtimeId),
  openPort: (runtimeId, port, sink) => runtimeHub.openPort(runtimeId, port, sink),
});

export const lensProxy = new LensProxy(
  () => lensSettingsService.forRun(),
  (runtimeId) => runtimeHub.isOnline(runtimeId),
);

function automationEndingOf(ending: RunEnding): {
  status: "done" | "failed";
  error?: string;
} {
  if (ending.outcome === "done") return { status: "done" };

  if (ending.outcome === "failed") return { status: "failed", error: ending.error };

  if (ending.outcome === "cancelled") return { status: "failed", error: "Cancelled" };

  return { status: "failed", error: "Stopped to ask a question" };
}

export const runsService = new RunManager({
  store: memoryStore,
  runtime: new RemoteRuntime(
    runtimeHub,
    runGateway,
    runIdentities,
    localRunnerMode(process.env.AVEN_LOCAL_RUNNER) !== "off",
    lensProxy,
  ),
  onRunFinished: async (thread, ending, run) => {
    const updated = (async () => {
      await threadsService.touch(thread.id);
      await syncPullRequest(thread).catch((error: unknown) => {
        console.warn(
          `Could not look for the pull request of thread ${thread.id}:`,
          describeError(error),
        );
      });
    })();
    const told = await threadWatcher.ended(thread.id, run.startedAt, ending, updated);
    await updated;

    if (ending.outcome === "question" && !told) {
      await waitingEvents.waiting(thread.id, run.startedAt).catch((error: unknown) => {
        console.warn(
          `Could not tell the main bot that thread ${thread.id} waits for an answer:`,
          describeError(error),
        );
      });
    } else {
      waitingEvents.cancel(thread.id);
    }

    await runtimeHub.forks.ended(thread, ending);
    const automationEnd = automationEndingOf(ending);
    await automations
      .recordThreadEnded(thread.id, automationEnd.status, automationEnd.error)
      .catch((error: unknown) => {
        console.warn(
          `Could not record automation completion for thread ${thread.id}:`,
          describeError(error),
        );
      });
  },
  continuations: {
    save: (threadId, continuation) => threadsService.saveContinuation(threadId, continuation),
    clear: (threadId) => threadsService.clearContinuation(threadId),
  },
  failures: {
    record: (threadId, message) => threadsService.saveLastError(threadId, message),
    read: (threadId) => threadsService.lastError(threadId),
  },
  workedTimes: {
    record: (threadId, index, ms, finishedAt) =>
      threadsService.saveWorkedTime(threadId, index, ms, finishedAt),
    read: (threadId) => threadsService.workedTimes(threadId),
    readFinishedAt: (threadId) => threadsService.finishedTimes(threadId),
  },
  limits: {
    record: (threadId, limits) => threadsService.savePlanLimits(threadId, limits),
    read: (threadId) => threadsService.planLimits(threadId),
  },
  splits: {
    record: (threadId, split) => threadsService.saveContextSplit(threadId, split),
    read: (threadId) => threadsService.contextSplit(threadId),
  },
  senders: {
    record: (threadId, index, senderId) => threadsService.saveSender(threadId, index, senderId),
    read: (threadId) => threadsService.senders(threadId),
  },
  narrations: {
    record: (threadId, narration) => threadsService.saveNarration(threadId, narration),
    read: (threadId) => threadsService.narrations(threadId),
  },
  narrator: createRunNarrator(),
});

export const threadMessages = createThreadMessages(runsService);

export const automations = createAutomations({
  runner: {
    createThread: async ({ organizationId, userId, projectId, runtimeId, title }) => {
      const thread = await threadsService.create(organizationId, userId, {
        projectId,
        runtimeId,
        title,
      });
      return { threadId: thread.id, runtimeId: thread.runtimeId };
    },
    startRun: async ({ organizationId, userId, threadId, prompt }) => {
      await threadMessages.start(
        organizationId,
        userId,
        threadId,
        { prompt, attachments: [], mentions: [] },
        { onPersonsWord: false },
      );
    },
    abandonThread: async ({ organizationId, userId, threadId, runtimeId }) => {
      await threadsService.update({ organizationId, userId }, threadId, { state: "archived" });
      putAwayThread({ id: threadId, runtimeId });
    },
  },
});

export const automationScheduler = createAutomationScheduler({
  fireDue: (id, now) => automations.fireScheduled(id, now),
  intervalMs: 30_000,
});

export const followUps = createFollowUps({
  messagesOf: async (viewer, threadId) =>
    (await runsService.latest(await threadsService.readable(viewer, threadId))).messages,
  worthSuggesting: createFollowUpGate({
    configOf: (organizationId) => decisionModelService.config(organizationId),
    deciderFor: (config) => followUpDecider(jevModel(config)),
  }),
  suggest: suggestFollowUps,
});

runtimeHub.forks = createThreadForks({ runs: runsService, messages: threadMessages });

runtimeHub.processEnds = createProcessEnds({
  messages: threadMessages,
  watch: threadWatchService,
  runs: runsService,
});
runtimeHub.machines = {
  reach: (place) => reachRunner(runtimeHub, place, "The computer is offline"),
};

export const threadContinuation = createThreadContinuation({
  runs: runsService,
  hub: runtimeHub,
  messages: threadMessages,
  putAway: (thread) => putAwayThread(thread),
  patchOf: async (organizationId, threadId) => {
    const diff = await diffService.get(organizationId, threadId, "all");
    return diff.available ? { patch: diff.patch, truncated: diff.truncated } : null;
  },
});

export const putAwayThread = createPutAwayThread({
  cancel: (threadId) => runsService.cancel(threadId),
  hub: runtimeHub,
  openThreads: (runtimeId) => runtimesService.openThreadsOn(runtimeId),
});

const botThreads = createBotThreads({
  runs: runsService,
  messages: threadMessages,
  watch: threadWatchService,
  putAway: putAwayThread,
  pullRequests: async (userId, projectId) => {
    const project = (await projectsService.listForPerson(userId)).find(
      (found) => found.id === projectId,
    );

    if (!project?.githubInstallationId || !project.repoFullName || project.directory) return null;

    const { githubInstallationId: installationId, repoFullName: repo } = project;
    return {
      pull: (number) => githubService.pull(installationId, repo, number),
      comments: (number) => githubService.unresolvedReviewComments(installationId, repo, number),
    };
  },
});

const activityDigests = new ActivityDigests(memoryService, {
  threads: async (userId) => [
    ...(await botThreads.list(userId, {})),
    ...(await botThreads.list(userId, { archived: true })),
  ],
  tasks: (organizationId) => cockpitService.tasks.list(organizationId),
});

const botWorld = new BotWorld(
  botThreads,
  botWorldSource,
  new ProjectBriefs((source) => fetchBrief(botWorldSource.github, source)),
);

export const actionsService = createActionsService(runtimeHub, { send: threadMessages.start });
export const shipService = createShipService(runtimeHub, { send: threadMessages.start });

export const botApiApp: {
  current?: { routes(): KnownRoute[]; handle(request: Request): Promise<Response> };
} = {};

export const botApi = createBotApi({
  routes: () => botApiApp.current?.routes() ?? [],
  handle: async (request) => {
    if (!botApiApp.current) throw new Error("The server is not ready");

    return botApiApp.current.handle(request);
  },
  organizationsOf,
});

export const botRuntimeId = process.env.AVEN_BOT_RUNNER || LOCAL_RUNTIME_ID;

export const botDefaultRuntime = process.env.AVEN_BOT_RUNNER
  ? async () => null
  : (userId: string) => registeredComputerOf(userId, (runtimeId) => runtimeHub.isOnline(runtimeId));

export const botRunner = new BotRunner({
  store: botMemoryStore,
  defaultRuntime: botDefaultRuntime,
  replier: new RemoteBotReplier(
    runtimeHub,
    runGateway,
    botMemoryStore,
    botRuntimeId,
    {
      list: (userId) => botsService.list(userId),
      create: (userId, bot) => botsService.create(userId, bot),
      update: (userId, id, changes) => botsService.update(userId, id, changes),
      remove: async (userId, id) => void (await botChats.remove(userId, id)),
      deliver: (letter) => botChats.deliver(letter),
      greet: (userId, botId, hops) => botChats.greet(userId, botId, hops),
      usableRuntime: requireUsableRuntime,
      api: botApi,
      timezone: (userId) => preferencesService.timezone(userId),
      goals: {
        get: (botId) => goalsService.get(botId),
        start: (userId, botId, input) => goalsService.start(userId, botId, input),
        update: (botId, action, reason) => goalsService.update(botId, action, reason),
      },
      schedules: {
        list: (userId) => schedulesService.list(userId),
        create: (userId, selfId, input) => schedulesService.create(userId, selfId, input),
        update: (userId, id, patch) => schedulesService.update(userId, id, patch),
        remove: (userId, id) => schedulesService.remove(userId, id),
      },
    },
    skillsService,
    botMcp,
    botProviders,
    botThreads,
    {
      keepDigest: (userId, botId) => activityDigests.keep(userId, botId),
      folders: (owner) => memoryService.folders(owner),
      run: (caller, command) => runMemoryCommand(caller, command),
    },
    botWorld,
    localRunnerMode(process.env.AVEN_LOCAL_RUNNER) !== "off",
    undefined,
    lensProxy,
  ),
  settled: (reply) => goalDriver.settled(reply),
  said: (botId, askedQuestion) => {
    void botsService
      .markSaid(botId, askedQuestion)
      .catch((error: unknown) => console.warn(`Could not note that bot ${botId} spoke:`, error));
  },
});

export const botChats = createBotChats(botRunner);

export const webhooks = createWebhooks({
  fire: (userId, botId, note) => botChats.fire(userId, botId, note),
});

export const scheduler = createScheduler({
  fire: ({ userId, botId }, note, onSettled) =>
    botChats.fire(userId, botId, note, undefined, { onSettled }),
  isBusy: (botId) => botRunner.busy(botId),
  intervalMs: 30_000,
});

export const goalDriver = createGoalDriver({
  wake: (userId, botId, note) => botChats.fire(userId, botId, note),
  isIdle: (botId) => botRunner.isIdle(botId),
  intervalMs: 30_000,
});

export const threadRetention = createThreadRetention({
  archive: async ({ id, organizationId, createdBy, runtimeId }) => {
    await threadsService.update({ organizationId, userId: createdBy }, id, { state: "archived" });
    putAwayThread({ id, runtimeId });
  },
  isRunning: (threadId) => runsService.isRunning(threadId),
  intervalMs: 60 * 60_000,
});

export const cloudReconciler = createCloudReconciler({
  intervalMs: idleCheckMs(),
  hub: runtimeHub,
  running: (threadId) => runsService.isRunning(threadId),
  botRunning: (runtimeId) => runtimeHub.hasBotActivity(runtimeId),
  lastEventAt: (threadId) => runsService.activity(threadId)?.lastEventAt,
});

async function hasBackgroundWork(threadId: string, startedAt: number | null): Promise<boolean> {
  const thread = await threadsService.byId(threadId);

  if (!thread) return false;

  const connection = runtimeHub.get(thread.runtimeId);

  if (!connection) return false;

  try {
    const raw = await connection.call("processes.list", { threadId });
    const parsed = processesAnswer.safeParse(raw);

    if (!parsed.success) return false;

    return parsed.data.processes.some(
      (process) =>
        process.status === "running" &&
        (startedAt === null || Date.parse(process.startedAt) >= startedAt - 1_000),
    );
  } catch {
    return false;
  }
}

export const threadWatcher = createThreadWatcher({
  get: (userId, threadId) => botThreads.look(userId, threadId),
  lastError: (threadId) => threadsService.lastError(threadId),
  activity: (threadId) => runsService.activity(threadId),
  hasBackgroundWork,
  wake: (userId, botId, note, threadId) => botChats.fire(userId, botId, note, threadId),
  intervalMs: 60_000,
});

const threadEventNotes = new ThreadEventNotes(async (userId, note, options) => {
  const main = (await botsService.list(userId)).find((bot) => bot.isMain);

  if (main) {
    await botChats.fire(userId, main.id, note, undefined, {
      stillRelevant: options?.stillRelevant,
    });
  }
});

export const waitingEvents = createWaitingEvents({
  thread: (id) => threadsService.byId(id),
  look: (userId, id) => botThreads.look(userId, id),
  notes: threadEventNotes,
  isViewing: (threadId, userId) => runsService.isViewing(threadId, userId),
});

export const pullRequestWatch = createPullRequestWatch({
  notes: threadEventNotes,
  source: {
    openPulls: (limit) => threadsService.openPullRequests(limit),
    inspect: (pull) => githubService.pull(pull.installationId, pull.repository, pull.number),
    saveEnded: (pull, state) =>
      threadsService.savePullRequests(pull.threadId, [
        { number: pull.number, url: pull.url, branch: pull.branch, title: pull.title, state },
      ]),
  },
});
