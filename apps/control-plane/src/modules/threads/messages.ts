import type { JsonValue } from "@anvia/core";
import { COMPACT_PROMPT } from "@aven/agents/compaction-agent";
import { timing } from "@aven/runtime-client/timing";

import { driverPrompt, isDriving, ownPrompt } from "@aven/protocol/drivers";
import { threadBranch } from "@aven/protocol/thread-branch";
import { claudeEffortOf } from "@aven/protocol/claude-models";
import { codexEffortOf } from "@aven/protocol/codex-models";
import { backendRefusal, backendSupports } from "@aven/protocol/runtime-wire";
import { prepareAttachments, withoutBytes } from "@aven/server-kit/attachments";
import { ConflictError, UnprocessableError } from "@aven/server-kit/errors";
import { selectionForRun } from "../providers/selection";
import { providersService } from "../providers/service";
import { requireSubscriptionToken } from "../providers/token";
import { githubUserTokenService } from "../github/user-tokens";
import { runtimesService } from "../runtimes/service";
import { assertSeesImages, resolveModel } from "../providers/resolve-model";
import type { RunManager } from "../runs/service";
import { lensSettingsService } from "../lens/service";
import { webSearchForRun } from "../runs/web-search";
import { mcpService } from "../mcp/service";
import { threadCockpit } from "../cockpit/commands";
import { memoryService } from "../memory/service";
import { projectsService } from "../projects/service";
import { preferencesService } from "../preferences/service";
import { skillsService } from "../skills/service";
import { usersService } from "../users/service";
import { variablesService } from "../variables/service";
import { decisionModelService } from "../decision-model/service";
import { addressingDecider, jevModel } from "../decision-model/jev";
import { threadMentionsService } from "./mentions";
import { createAddressingGate, recentOf, recentSenders } from "./addressing-gate";
import { declinedAnswer } from "./declined-question";
import { asksForSecret, keepSecretAnswers } from "./secret-answers";
import type { CompactionMode, QueuedSteer, RunThreadInfo } from "@aven/protocol/types";
import { parseSaved } from "../runs/continuation";
import type { AnswerQuestionBody, CompactBody, RespondUiBody, SendMessageBody } from "./schema";
import { threadsService } from "./service";
import type { RunIdentity } from "../workload-identity/types";
import type { Acting, AddressingGate } from "./types";

const defaultGate = createAddressingGate({
  configOf: (organizationId) => decisionModelService.config(organizationId),
  deciderFor: (config) => addressingDecider(jevModel(config)),
});

async function runIdentity(
  thread: { id: string; organizationId: string; projectId: string },
  userId: string,
  driverId?: string,
): Promise<RunIdentity | undefined> {
  const person = await usersService.get(userId);

  if (!person) return undefined;

  const identity: RunIdentity = {
    organizationId: thread.organizationId,
    projectId: thread.projectId,
    threadId: thread.id,
    userId,
    email: person.email,
  };

  if (driverId !== undefined) identity.driverId = driverId;

  return identity;
}

async function senderExtras(userId: string, runtimeId: string, driverId?: string) {
  const skills = await skillsService.forRun(userId);
  const notices: string[] = [];
  let mcp: Awaited<ReturnType<typeof mcpService.forRun>> = [];

  if (driverId === undefined) {
    const resolved = await mcpService.forRunWithDropped(userId, "threads");
    mcp = resolved.servers;

    if (resolved.dropped.length > 0) {
      notices.push(
        `Configured MCP server(s) could not be decrypted and were skipped: ${resolved.dropped.join(", ")}. Ask the person to re-save their headers in Settings > MCP Servers.`,
      );
    }
  } else {
    notices.push(
      "This turn was sent by a teammate (driver): owner personal env vars, owner MCP servers, and memory writes are disabled for this turn.",
    );
  }

  const githubMode = await runtimesService.githubModeOf(runtimeId);
  const github =
    githubMode === "person" ? await githubUserTokenService.forRun(driverId ?? userId) : undefined;

  if (githubMode === "person" && !github) {
    notices.push(
      "GitHub is set to per-person mode on this runner, but no active GitHub token was available for this user (not connected or token expired).",
    );
  }

  return { skills, mcp, github, notices };
}

export function effectiveCompactAfterTokens(user: {
  mode: CompactionMode;
  afterTokens: number | null;
}): number | null | undefined {
  if (user.mode === "disabled") return null;

  if (user.mode === "custom") return user.afterTokens ?? undefined;

  return undefined;
}

async function threadExtras(
  organizationId: string,
  thread: {
    id: string;
    organizationId: string;
    projectId: string;
    title: string;
    branchPrefix?: string | null;
    parentThreadId: string | null;
    lastError: string | null;
    pullRequests: readonly {
      number: number;
      url: string;
      title: string;
      state: "open" | "closed" | "merged";
      branch?: string | null;
    }[];
  },
  userId: string,
  onPersonsWord = true,
  driverId?: string,
  notices: readonly string[] = [],
  knownProject?: Awaited<ReturnType<typeof projectsService.get>>,
) {
  const env = await variablesService.forRun({
    organizationId,
    projectId: thread.projectId,
    userId,
    withoutPersonal: driverId !== undefined,
  });
  const identity = await runIdentity(thread, userId, driverId);
  const memory = await runMemory(thread, userId, onPersonsWord && driverId === undefined);
  await threadsService.markRunBy(thread.id, userId);
  const cockpit = threadCockpit(organizationId);
  const [project, userCompaction, timezone, liveForks] = await Promise.all([
    knownProject !== undefined
      ? Promise.resolve(knownProject)
      : projectsService.get(organizationId, thread.projectId),
    preferencesService.compaction(driverId ?? userId),
    preferencesService.timezone(driverId ?? userId),
    thread.parentThreadId ? Promise.resolve([]) : threadsService.liveForkList(thread.id),
  ]);
  const compactAfterTokens = effectiveCompactAfterTokens(userCompaction);
  const threadContext: Partial<RunThreadInfo> = {
    title: thread.title,
    branch: threadBranch(thread.id, thread.branchPrefix),
    timezone,
  };

  if (project) {
    threadContext.repository = project.repoFullName ?? project.directory ?? project.name;

    if (project.defaultBranch) threadContext.defaultBranch = project.defaultBranch;
  }

  if (thread.lastError) threadContext.lastError = thread.lastError;

  if (thread.pullRequests.length > 0) {
    threadContext.pullRequests = thread.pullRequests.map((pr) => ({
      number: pr.number,
      url: pr.url,
      title: pr.title,
      state: pr.state,
    }));
  }

  if (liveForks.length > 0) {
    threadContext.liveForks = liveForks.map((fork) => ({ id: fork.id, title: fork.title }));
  }

  if (notices.length > 0) threadContext.notices = [...notices];

  return {
    env,
    identity,
    memory,
    cockpit,
    webSearch: webSearchForRun,
    lens: await lensSettingsService.forRun(),
    compactAfterTokens,
    threadContext,
  };
}

async function runMemory(
  thread: { id: string; projectId: string },
  userId: string,
  writable: boolean,
) {
  const owner = { userId, projectId: thread.projectId };
  return {
    caller: { owner, actor: { source: "thread" as const, threadId: thread.id }, writable },
    index: { folders: await memoryService.folders(owner), writable },
  };
}

async function requireLiveProject(organizationId: string, projectId: string) {
  const project = await projectsService.get(organizationId, projectId);

  if (!project) throw new ConflictError("This thread's project was deleted");

  return project;
}

export async function acting(organizationId: string, userId: string, threadId: string) {
  const thread = await threadsService.drivable({ organizationId, userId }, threadId);

  if (thread.createdBy === userId) {
    return { thread, ownerId: userId, driverId: undefined, said: ownPrompt };
  }

  const person = await usersService.get(userId);
  const said = (text: string) => driverPrompt(person?.name ?? "", text);
  return { thread, ownerId: thread.createdBy, driverId: userId, said };
}

export const createThreadMessages = (runs: RunManager, gate: AddressingGate = defaultGate) => {
  async function keptFromAgent(
    organizationId: string,
    userId: string,
    who: Acting,
    { prompt, attachments = [], mentions = [] }: SendMessageBody,
  ) {
    const { thread, said } = who;

    if (runs.isRunning(thread.id)) return false;

    if (attachments.length > 0 || mentions.length > 0) return false;

    if (!isDriving(thread.drivingUntil)) return false;

    const author = (await usersService.get(userId))?.name ?? "";
    const owner =
      thread.createdBy === userId
        ? author
        : ((await usersService.get(thread.createdBy))?.name ?? "");
    const { messages } = await runs.latest(thread);
    const names = new Map<string, string>();
    for (const id of recentSenders(messages)) {
      const name = (await usersService.get(id))?.name;

      if (name) names.set(id, name);
    }
    const verdict = await gate({
      organizationId,
      prompt,
      author,
      owner,
      recent: recentOf(messages, names),
    });

    if (verdict.agentAction) return false;

    await runs.note(thread, said(prompt), userId);
    return true;
  }

  async function start(
    organizationId: string,
    userId: string,
    threadId: string,
    { prompt, attachments: files = [], mentions = [], ...selection }: SendMessageBody,
    { onPersonsWord = true, known }: { onPersonsWord?: boolean; known?: Acting } = {},
  ) {
    const { thread, ownerId, driverId, said } =
      known ?? (await acting(organizationId, userId, threadId));
    const clock = timing(`message ${threadId}`);
    clock.mark("thread");
    const project = await requireLiveProject(organizationId, thread.projectId);

    if (thread.awaitingAnswer) throw new ConflictError("Answer the agent's question first");

    const attachments = prepareAttachments(files);
    const hosted = thread.agentBackend === "claude" || thread.agentBackend === "codex";
    const chosen = await selectionForRun(driverId ?? ownerId, thread, selection);
    const model = hosted ? undefined : await resolveModel(driverId ?? ownerId, chosen);

    if (!hosted && model && attachments.some((file) => file.image)) await assertSeesImages(model);

    const credential = await hostedRun(thread.agentBackend, thread.createdBy, chosen);
    clock.mark("model");
    const { notices, ...sender } = await senderExtras(ownerId, thread.runtimeId, driverId);
    clock.mark("sender");
    const scoped = await threadExtras(
      organizationId,
      thread,
      ownerId,
      onPersonsWord,
      driverId,
      notices,
      project,
    );
    clock.mark("thread extras");
    await runs.start(thread, said(prompt), model, {
      attachments,
      mentions,
      senderId: userId,
      ...credential,
      ...sender,
      ...scoped,
    });
    clock.mark("started");
    await threadsService.rememberModel(thread, chosen, selection);
    await threadsService.reopen(thread);
    clock.mark("reopened");
  }

  async function steer(
    organizationId: string,
    userId: string,
    threadId: string,
    { prompt, steerId, attachments = [], mentions = [] }: SendMessageBody,
    known?: Acting,
  ) {
    const { thread, ownerId, driverId, said } =
      known ?? (await acting(organizationId, userId, threadId));
    await requireLiveProject(organizationId, thread.projectId);

    if (thread.awaitingAnswer) throw new ConflictError("Answer the agent's question first");

    if (prompt.length === 0 && attachments.length === 0) {
      throw new ConflictError("Write a message to send to the agent");
    }

    if (!backendSupports(thread.agentBackend, "steering")) {
      throw new ConflictError(backendRefusal(thread.agentBackend, "steering"));
    }

    const files = prepareAttachments(attachments);

    if (files.some((file) => file.image)) {
      const hosted = thread.agentBackend === "claude" || thread.agentBackend === "codex";

      if (!hosted) {
        const active = runs.activeModel?.(thread.id);
        const model =
          active ??
          (await resolveModel(
            driverId ?? ownerId,
            await selectionForRun(driverId ?? ownerId, thread, {}),
          ));

        if (model) await assertSeesImages(model);
      }
    }

    const message: QueuedSteer = {
      id: steerId ?? crypto.randomUUID(),
      prompt: said(prompt),
      mentions,
      senderId: userId,
    };

    if (files.length > 0) message.attachments = files.map(withoutBytes);

    const queued = (await runs.steer(thread, message, files)) === "queued";

    if (queued) await threadsService.reopen(thread);

    return queued;
  }

  async function resumeUi(
    organizationId: string,
    thread: Acting["thread"],
    project: Awaited<ReturnType<typeof requireLiveProject>>,
    ownerId: string,
    driverId: string | undefined,
    stored: unknown,
    output: JsonValue,
    selection: { providerId?: string; modelId?: string; reasoningEffort?: string },
  ) {
    const hosted = thread.agentBackend === "claude" || thread.agentBackend === "codex";
    const chosen = await selectionForRun(driverId ?? ownerId, thread, selection);
    const model = hosted ? undefined : await resolveModel(driverId ?? ownerId, chosen);
    const credential = await hostedRun(thread.agentBackend, thread.createdBy, chosen);
    const { notices, ...sender } = await senderExtras(ownerId, thread.runtimeId, driverId);
    const scoped = await threadExtras(
      organizationId,
      thread,
      ownerId,
      true,
      driverId,
      notices,
      project,
    );
    await runs.respondUi(thread, stored, output, model, {
      ...sender,
      ...scoped,
      ...credential,
    });
    await threadsService.rememberModel(thread, chosen, selection);
    await threadsService.reopen(thread);
  }

  return {
    start,

    async send(
      organizationId: string,
      userId: string,
      threadId: string,
      body: SendMessageBody,
      options: { onPersonsWord?: boolean } = {},
    ): Promise<{ steered: boolean; agentAction?: false }> {
      const known = await acting(organizationId, userId, threadId);
      const delivered = async (): Promise<{ steered: boolean; agentAction?: false }> => {
        if (await keptFromAgent(organizationId, userId, known, body)) {
          return { steered: false, agentAction: false };
        }

        if (
          runs.isRunning(threadId) &&
          (await steer(organizationId, userId, threadId, body, known))
        ) {
          return { steered: true };
        }

        await start(organizationId, userId, threadId, body, { ...options, known });
        return { steered: false };
      };
      const result = await delivered();
      await threadMentionsService
        .record(threadId, userId, body.prompt)
        .catch((error) => console.error(`mention not recorded for ${threadId}`, error));
      return result;
    },

    async compact(
      organizationId: string,
      userId: string,
      threadId: string,
      selection: CompactBody = {},
    ) {
      const thread = await threadsService.owned({ organizationId, userId }, threadId);
      await requireLiveProject(organizationId, thread.projectId);

      if (thread.awaitingAnswer) throw new ConflictError("Answer the agent's question first");

      if (!backendSupports(thread.agentBackend, "compaction")) {
        throw new UnprocessableError(backendRefusal(thread.agentBackend, "compaction"));
      }

      const hosted = thread.agentBackend === "claude" || thread.agentBackend === "codex";
      const chosen = await selectionForRun(userId, thread, selection);
      const model = hosted ? undefined : await resolveModel(userId, chosen);
      const credential = await hostedRun(thread.agentBackend, thread.createdBy, chosen);
      await runs.start(thread, COMPACT_PROMPT, model, {
        compact: true,
        ...credential,
      });
      await threadsService.rememberModel(thread, chosen, selection);
      await threadsService.reopen(thread);
    },

    async answer(
      organizationId: string,
      userId: string,
      threadId: string,
      { answers, secretScope, skipSecrets, ...selection }: AnswerQuestionBody,
      { decline = false }: { decline?: boolean } = {},
    ) {
      const { thread, ownerId, driverId } = await acting(organizationId, userId, threadId);
      const project = await requireLiveProject(organizationId, thread.projectId);
      const stored = await threadsService.continuation(thread.id);

      if (!stored) throw new ConflictError("The agent is not waiting for an answer");

      if (decline && asksForSecret(stored)) {
        throw new ConflictError("A request for a secret is declined with its own button");
      }

      if (decline && parseSaved(stored).interaction.type === "tool-response") {
        await resumeUi(
          organizationId,
          thread,
          project,
          ownerId,
          driverId,
          stored,
          { declined: true },
          selection,
        );
        runs.cancel(thread.id);
        return;
      }

      const declined = decline ? declinedAnswer(stored) : undefined;
      const continuation = declined?.continuation ?? stored;

      if (driverId !== undefined && asksForSecret(continuation)) {
        throw new ConflictError("Only the thread's creator can answer a request for a secret");
      }

      const hosted = thread.agentBackend === "claude" || thread.agentBackend === "codex";
      const chosen = await selectionForRun(driverId ?? ownerId, thread, selection);
      const model = hosted ? undefined : await resolveModel(driverId ?? ownerId, chosen);
      const credential = await hostedRun(thread.agentBackend, thread.createdBy, chosen);
      const { notices, ...sender } = await senderExtras(ownerId, thread.runtimeId, driverId);
      const kept = await keepSecretAnswers({
        organizationId,
        userId: ownerId,
        projectId: thread.projectId,
        continuation,
        answers: declined?.answers ?? answers,
        scope: secretScope,
        skip: skipSecrets,
      });
      const scoped = await threadExtras(
        organizationId,
        thread,
        ownerId,
        true,
        driverId,
        notices,
        project,
      );
      await runs.answer(thread, continuation, kept, model, {
        ...sender,
        ...scoped,
        ...credential,
      });
      await threadsService.rememberModel(thread, chosen, selection);
      await threadsService.reopen(thread);

      if (decline) runs.cancel(thread.id);
    },

    async respondUi(
      organizationId: string,
      userId: string,
      threadId: string,
      { values, ...selection }: RespondUiBody,
    ) {
      const { thread, ownerId, driverId } = await acting(organizationId, userId, threadId);
      const project = await requireLiveProject(organizationId, thread.projectId);
      const stored = await threadsService.continuation(thread.id);

      if (!stored) throw new ConflictError("The agent is not waiting for a form response");

      await resumeUi(
        organizationId,
        thread,
        project,
        ownerId,
        driverId,
        stored,
        values as JsonValue,
        selection,
      );
    },
  };
};

async function hostedRun(
  backend: string | null | undefined,
  ownerId: string,
  selection: { providerId?: string; modelId?: string; reasoningEffort?: string },
) {
  if (backend !== "claude" && backend !== "codex") return {};

  const token = await requireSubscriptionToken(ownerId, backend);
  const row = await providersService.rowForBackend(ownerId, backend);
  const modelId = selection.modelId ?? row?.modelId ?? undefined;
  const effort =
    selection.reasoningEffort ??
    (!selection.modelId || selection.modelId === (row?.modelId ?? "default")
      ? (row?.reasoningEffort ?? undefined)
      : undefined);

  if (backend === "claude") {
    return {
      claudeToken: token,
      claudeModel: modelId,
      claudeEffort: claudeEffortOf(effort),
    };
  }

  return {
    codexToken: token,
    codexModel: modelId,
    codexEffort: codexEffortOf(effort),
  };
}
