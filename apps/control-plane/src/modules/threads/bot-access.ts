import { pendingQuestion } from "@aven/protocol/events";
import { BOT_THREADS_LISTED, threadTitleFrom, threadTurns } from "@aven/protocol/threads";
import { threadBranch } from "@aven/protocol/thread-branch";

import { UnprocessableError } from "@aven/server-kit/errors";
import { asksForSecret } from "./secret-answers";
import { projectsService } from "../projects/service";
import type { RunManager } from "../runs/service";
import { PULL_REQUESTS_NOTE, pullRequestViews } from "./pull-request-view";
import { threadsService } from "./service";
import type { WatchedRun, Watcher } from "../thread-watch/types";
import type {
  BotActor,
  BotThreads,
  PullRequestSources,
  PutAwayThread,
  ThreadMessages,
} from "./types";
import type { BotThreadView } from "@aven/protocol/types";

type ThreadRow = Awaited<ReturnType<typeof threadsService.readableForPerson>>;

const lastActivityAt = (activity?: { lastEventAt: number }) =>
  activity && new Date(activity.lastEventAt).toISOString();

const NO_PROJECT = "There is no project with that id. Use list_projects.";
const QUESTION_MAX = 1000;

export function createBotThreads({
  runs,
  messages,
  watch,
  putAway,
  pullRequests,
}: {
  runs: Pick<RunManager, "isRunning" | "history" | "cancel" | "activity">;
  messages: Pick<ThreadMessages, "send" | "answer">;
  watch: {
    watch(
      threadId: string,
      watcher: Watcher,
      options: { run: WatchedRun; personsWord: boolean },
    ): Promise<void>;
    settle(threadId: string, botId: string): Promise<void>;
    followUp(threadId: string, botId: string): Promise<"ok" | "unwatched" | "spent">;
    giveBack(threadId: string, botId: string): Promise<void>;
  };
  putAway: PutAwayThread;
  pullRequests: PullRequestSources;
}): BotThreads & { look: BotThreads["get"] } {
  const repositories = async (userId: string) =>
    new Map(
      (await projectsService.listForPerson(userId)).map((project) => [
        project.id,
        project.repoFullName ?? project.directory ?? project.name,
      ]),
    );

  const viewOf = (userId: string, thread: ThreadRow, repository: string): BotThreadView => {
    const mine = thread.createdBy === userId;
    return {
      id: thread.id,
      title: thread.title,
      projectId: thread.projectId,
      repository,
      state: thread.state,
      mine,
      createdBy: mine ? undefined : thread.createdByName,
      running: runs.isRunning(thread.id),
      lastActivityAt: lastActivityAt(runs.activity(thread.id)),
      awaitingAnswer: thread.awaitingAnswer,
      pullRequests: thread.pullRequests.map(({ number, url, title, state }) => ({
        number,
        url,
        title,
        state,
      })),
      updatedAt: thread.updatedAt.toISOString(),
      lastError: thread.lastError,
      branch: threadBranch(thread.id, thread.branchPrefix),
    };
  };

  const view = async (userId: string, thread: ThreadRow) =>
    viewOf(userId, thread, (await repositories(userId)).get(thread.projectId) ?? "");

  const watchRun = async (actor: BotActor, id: string) => {
    const run = runs.activity(id)?.startedAt ?? null;
    await watch
      .watch(id, actor, { run, personsWord: actor.via === "person" })
      .catch((error: unknown) => console.warn(`Could not watch thread ${id} for its bot:`, error));
  };

  const followingUp = async <T>(actor: BotActor, id: string, act: () => Promise<T>) => {
    if (actor.via === "person") return act();

    const allowed = await watch.followUp(id, actor.botId);

    if (allowed === "unwatched") {
      throw new UnprocessableError(
        "You did not send this thread its run, so continue or stop it only when the person's own message asks you to.",
      );
    }

    if (allowed === "spent") {
      throw new UnprocessableError(
        "You have followed this thread up as often as you may without the person. Tell the person what it needs instead.",
      );
    }

    try {
      return await act();
    } catch (error) {
      await watch.giveBack(id, actor.botId).catch(() => undefined);
      throw error;
    }
  };

  const look = async (userId: string, id: string) => {
    const thread = await threadsService.readableForPerson(userId, id);
    const history = await runs.history(thread);
    const { turns, earlier } = threadTurns(history);
    const asking = thread.awaitingAnswer ? pendingQuestion(history)?.questions : undefined;
    const questions = asking?.map(({ id, text, choices = [], allowCustom = false }) => ({
      id,
      text: text.slice(0, QUESTION_MAX),
      choices,
      allowCustom,
    }));
    return {
      ...(await view(userId, thread)),
      turns,
      earlier,
      question: asking
        ?.map((question) => question.text)
        .join("\n")
        .slice(0, QUESTION_MAX),
      questions,
    };
  };

  const owned = async (actor: BotActor, id: string) => {
    const thread = await threadsService.ownedForPerson(actor.userId, id);

    if (actor.via === "note" && thread.state === "archived") {
      throw new UnprocessableError("This thread is archived. Leave it, or tell the person.");
    }

    return thread;
  };

  return {
    async projects(userId) {
      return (await projectsService.listForPerson(userId)).map((project) => ({
        id: project.id,
        name: project.name,
        repository: project.repoFullName ?? project.directory ?? project.name,
        defaultBranch: project.defaultBranch ?? "",
      }));
    },

    async list(userId, { projectId, archived = false }) {
      const found = await threadsService.listForPerson(userId, BOT_THREADS_LISTED, {
        archived,
        projectId,
      });
      const repository = await repositories(userId);
      return found.map((thread) => viewOf(userId, thread, repository.get(thread.projectId) ?? ""));
    },

    look,

    async get(userId, id) {
      const seen = await look(userId, id);
      const source =
        seen.pullRequests.length > 0 ? await pullRequests(userId, seen.projectId) : null;
      const details = source ? await pullRequestViews(source, seen.pullRequests) : undefined;
      return {
        ...seen,
        pullRequestDetails: details,
        pullRequestsNote: details ? PULL_REQUESTS_NOTE : undefined,
      };
    },

    async start(actor, { projectId, prompt, title, ...selection }) {
      const { userId } = actor;
      const project = (await projectsService.listForPerson(userId)).find(
        (found) => found.id === projectId,
      );

      if (!project) throw new UnprocessableError(NO_PROJECT);

      const choice = actor.via === "person" ? selection : {};
      const thread = await threadsService.create(project.organizationId, userId, {
        projectId,
        title: title ?? threadTitleFrom(prompt),
        providerId: choice.providerId,
      });
      try {
        await messages.send(
          project.organizationId,
          userId,
          thread.id,
          { prompt, ...choice },
          { onPersonsWord: actor.via === "person" },
        );
      } catch (error) {
        await threadsService
          .update({ organizationId: project.organizationId, userId }, thread.id, {
            state: "archived",
          })
          .catch(() => undefined);
        throw error;
      }
      await watchRun(actor, thread.id);
      return viewOf(userId, thread, project.repoFullName ?? project.directory ?? project.name);
    },

    async continue(actor, id, { prompt, ...selection }) {
      const thread = await owned(actor, id);

      if (thread.awaitingAnswer) {
        throw new UnprocessableError(
          "The agent in this thread asked the person a question and waits for the answer. Tell the person to answer it in the thread: a message from you cannot.",
        );
      }

      const choice = actor.via === "person" ? selection : {};
      await followingUp(actor, id, () =>
        messages.send(
          thread.organizationId,
          actor.userId,
          id,
          { prompt, ...choice },
          { onPersonsWord: actor.via === "person" },
        ),
      );
      await watchRun(actor, id);
      return view(actor.userId, thread);
    },

    async answer(actor, id, { answers }) {
      const thread = await owned(actor, id);

      if (actor.via !== "person") {
        throw new UnprocessableError("Answer a thread's question only on the person's own word.");
      }

      if (!thread.awaitingAnswer) {
        throw new UnprocessableError("This thread asks no question. Look at it with get_thread.");
      }

      const stored = await threadsService.continuation(id);

      if (stored && asksForSecret(stored)) {
        throw new UnprocessableError(
          "The thread asks for a secret: tell the person to give it in the thread.",
        );
      }

      const asking = pendingQuestion(await runs.history(thread))?.questions ?? [];
      const takesWords = asking.some(
        (question) => question.allowCustom || !question.choices?.length,
      );

      if (takesWords) {
        throw new UnprocessableError(
          "The thread asks for words of the person's own, not a choice: tell the person to answer it in the thread.",
        );
      }

      const offered = new Map(
        asking.map((question) => [
          question.id,
          new Set((question.choices ?? []).map((choice) => choice.value)),
        ]),
      );
      const answered = new Set(answers.map((answer) => answer.questionId));

      if (
        answers.length !== asking.length ||
        answered.size !== asking.length ||
        answers.some((answer) => !offered.get(answer.questionId)?.has(answer.value))
      ) {
        throw new UnprocessableError(
          "Give one answer to each question, and each one of the choices get_thread showed.",
        );
      }

      await messages.answer(thread.organizationId, actor.userId, id, {
        answers,
        secretScope: "project",
      });
      await watchRun(actor, id);
      return view(actor.userId, thread);
    },

    async archive(actor, id, archived) {
      const thread = await threadsService.ownedForPerson(actor.userId, id);
      const changed = await threadsService.update(
        { organizationId: thread.organizationId, userId: actor.userId },
        id,
        { state: archived ? "archived" : "open" },
      );

      if (!changed) throw new UnprocessableError("This thread no longer exists");

      if (archived) {
        await watch.settle(id, actor.botId);
        putAway({ id: changed.id, runtimeId: changed.runtimeId });
      }

      return view(actor.userId, changed);
    },

    async stop(actor, id) {
      const thread = await owned(actor, id);

      if (!runs.isRunning(id)) {
        throw new UnprocessableError(
          "No run is going on in this thread. Look at it with get_thread.",
        );
      }

      await followingUp(actor, id, async () => {
        await watch.settle(id, actor.botId);
        runs.cancel(id);
      });
      return { ...(await view(actor.userId, thread)), running: false };
    },
  };
}
