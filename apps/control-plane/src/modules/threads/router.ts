import { Elysia, sse, status } from "elysia";

import { orNotFound, UnprocessableError } from "@aven/server-kit/errors";
import { threadAccess } from "./access";
import { exportContentType, exportFormat, renderExport } from "./export";
import type { RunManager } from "../runs/service";
import {
  answerQuestionBody,
  declineQuestionBody,
  compactBody,
  continueBody,
  createThreadBody,
  exportQuery,
  messagesBeforeQuery,
  respondUiBody,
  sendMessageBody,
  threadParams,
  updateThreadBody,
} from "./schema";
import { threadMentionsService } from "./mentions";
import { threadPinsService } from "./pins";
import { threadPullRequestChecks } from "./pull-request-checks";
import { threadsService } from "./service";
import { exchangeOf, threadTitler } from "./title";
import type { PutAwayThread, ThreadContinuation, ThreadMessages } from "./types";

export const threadsRouter = (
  runs: RunManager,
  messages: ThreadMessages,
  putAway: PutAwayThread,
  continuation: ThreadContinuation,
) =>
  new Elysia({ prefix: "/threads" })
    .use(threadAccess)
    .get(
      "/",
      async ({ organizationId, user }) => {
        const rows = await threadsService.list({ organizationId, userId: user.id });
        return rows.map((thread) => ({ ...thread, running: runs.isRunning(thread.id) }));
      },
      { auth: true, org: true },
    )
    .get(
      "/mentioned",
      ({ organizationId, user }) => threadMentionsService.waiting(organizationId, user.id),
      { auth: true, org: true },
    )
    .get(
      "/mentions",
      ({ organizationId, user }) => threadMentionsService.list(organizationId, user.id),
      {
        auth: true,
        org: true,
      },
    )
    .post(
      "/mentions/read",
      async ({ organizationId, user }) => {
        await threadMentionsService.seenAll(organizationId, user.id);
        return { ok: true };
      },
      { auth: true, org: true },
    )
    .post(
      "/",
      ({ body, organizationId, user }) => threadsService.create(organizationId, user.id, body),
      { auth: true, org: true, body: createThreadBody },
    )
    .get(
      "/:id",
      async ({ thread }) => {
        const shown = await runs.latest(thread);
        return {
          ...thread,
          running: runs.isRunning(thread.id),
          messages: shown.messages,
          hidden: shown.hidden,
        };
      },
      { thread: "read", params: threadParams },
    )
    .get(
      "/:id/export",
      async ({ query, thread }) => {
        const format = exportFormat(query.format);
        const body = renderExport(format, thread.title, await runs.history(thread));
        return new Response(body, {
          headers: { "content-type": exportContentType(format) },
        });
      },
      { thread: "read", params: threadParams, query: exportQuery },
    )
    .get("/:id/messages", async ({ query, thread }) => runs.before(thread, query.before), {
      thread: "read",
      params: threadParams,
      query: messagesBeforeQuery,
    })
    .get(
      "/:id/pull-requests/checks",
      ({ organizationId, thread }) => threadPullRequestChecks(organizationId, thread),
      { thread: "read", params: threadParams },
    )
    .patch(
      "/:id",
      async ({ params, body, organizationId, user }) => {
        const thread = orNotFound(
          await threadsService.update({ organizationId, userId: user.id }, params.id, body),
          "Thread not found",
        );

        if (body.state === "archived") putAway({ id: thread.id, runtimeId: thread.runtimeId });

        return thread;
      },
      { thread: "own", params: threadParams, body: updateThreadBody },
    )
    .post(
      "/:id/title",
      async ({ params, organizationId, user, thread, request }) => {
        const exchange = exchangeOf(await runs.history(thread));

        if (!exchange) throw new UnprocessableError("There is nothing to title yet");

        const title = await threadTitler.suggest(exchange, user.id, {
          thread,
          signal: request.signal,
        });
        return orNotFound(
          await threadsService.update({ organizationId, userId: user.id }, params.id, { title }),
          "Thread not found",
        );
      },
      { thread: "own", params: threadParams },
    )
    .put("/:id/pin", ({ params, user }) => threadPinsService.pin(user.id, params.id), {
      thread: "own",
      params: threadParams,
    })
    .delete("/:id/pin", ({ params, user }) => threadPinsService.unpin(user.id, params.id), {
      thread: "own",
      params: threadParams,
    })
    .post(
      "/:id/messages",
      async ({ params, body, organizationId, user }) => {
        const { steered } = await messages.send(organizationId, user.id, params.id, body);
        return status(202, { ok: true, steered });
      },
      { thread: "drive", params: threadParams, body: sendMessageBody },
    )
    .post(
      "/:id/mentions/seen",
      async ({ params, user }) => {
        await threadMentionsService.seen(user.id, params.id);
        return { ok: true };
      },
      { thread: "read", params: threadParams },
    )
    .post(
      "/:id/compact",
      async ({ params, body, organizationId, user }) => {
        await messages.compact(organizationId, user.id, params.id, body);
        return status(202, { ok: true });
      },
      { thread: "own", params: threadParams, body: compactBody },
    )
    .post(
      "/:id/continue",
      ({ params, body, organizationId, user }) => {
        const { runtimeId, ...selection } = body;
        return continuation.continueOn(
          { organizationId, userId: user.id },
          params.id,
          runtimeId,
          selection,
        );
      },
      { thread: "own", params: threadParams, body: continueBody },
    )
    .post(
      "/:id/answer",
      async ({ params, body, organizationId, user }) => {
        await messages.answer(organizationId, user.id, params.id, body);
        return status(202, { ok: true });
      },
      { thread: "drive", params: threadParams, body: answerQuestionBody },
    )
    .post(
      "/:id/respond-ui",
      async ({ params, body, organizationId, user }) => {
        await messages.respondUi(organizationId, user.id, params.id, body);
        return status(202, { ok: true });
      },
      { thread: "drive", params: threadParams, body: respondUiBody },
    )
    .post(
      "/:id/decline",
      async ({ params, body, organizationId, user }) => {
        await messages.answer(
          organizationId,
          user.id,
          params.id,
          { answers: [], secretScope: "project", ...body },
          { decline: true },
        );
        return status(202, { ok: true });
      },
      { thread: "drive", params: threadParams, body: declineQuestionBody },
    )
    .post("/:id/cancel", ({ params }) => ({ cancelled: runs.cancel(params.id) }), {
      thread: "drive",
      params: threadParams,
    })
    .get(
      "/:id/events",
      async function* ({ thread, user, request, server }) {
        server?.timeout(request, 0);
        for await (const event of runs.events(thread, request.signal, user.id)) {
          yield event ? sse({ data: event }) : sse({ event: "ping", data: "" });
        }
      },
      { thread: "read", params: threadParams },
    );
