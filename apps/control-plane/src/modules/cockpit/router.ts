import { COCKPIT_IMAGE_MAX_BYTES } from "@aven/protocol/cockpit";
import { Elysia } from "elysia";

import { UnprocessableError, orNotFound } from "@aven/server-kit/errors";

import { authRouter } from "../auth/router";
import {
  createInboxBody,
  createNoteBody,
  createTagBody,
  createTaskBody,
  itemParams,
  tagParams,
  updateInboxBody,
  updateNoteBody,
  updateTagBody,
  updateTaskBody,
} from "./schema";
import { cockpitService } from "./service";

async function readImageBytes(request: Request) {
  if (Number(request.headers.get("content-length") ?? 0) > COCKPIT_IMAGE_MAX_BYTES) {
    throw new UnprocessableError(
      `The image is too large: keep it under ${COCKPIT_IMAGE_MAX_BYTES / 1024 / 1024} MB`,
    );
  }

  const reader = request.body?.getReader();

  if (!reader) return new Uint8Array();

  const chunks: Uint8Array[] = [];
  let length = 0;
  for (;;) {
    const { done, value } = await reader.read();

    if (done) break;

    length += value.length;

    if (length > COCKPIT_IMAGE_MAX_BYTES) {
      await reader.cancel();
      throw new UnprocessableError(
        `The image is too large: keep it under ${COCKPIT_IMAGE_MAX_BYTES / 1024 / 1024} MB`,
      );
    }

    chunks.push(value);
  }
  const bytes = new Uint8Array(length);
  let at = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, at);
    at += chunk.length;
  }
  return bytes;
}

export const cockpitRouter = new Elysia({ prefix: "/cockpit" })
  .use(authRouter)
  .get("/tags", ({ user }) => cockpitService.tags(user.id), { auth: true })
  .post(
    "/tags",
    async ({ user, body, set }) => {
      const tag = await cockpitService.addTag(user.id, body);
      set.status = 201;
      return tag;
    },
    { auth: true, body: createTagBody },
  )
  .patch(
    "/tags/:name",
    ({ user, params, body }) => cockpitService.colorTag(user.id, params.name, body.color),
    { auth: true, params: tagParams, body: updateTagBody },
  )
  .get("/inbox", ({ user }) => cockpitService.inbox.list(user.id), { auth: true })
  .post("/inbox", ({ user, body }) => cockpitService.inbox.create(user.id, body), {
    auth: true,
    body: createInboxBody,
  })
  .patch(
    "/inbox/:id",
    ({ user, params, body }) => cockpitService.inbox.update(user.id, params.id, body),
    { auth: true, params: itemParams, body: updateInboxBody },
  )
  .delete(
    "/inbox/:id",
    async ({ user, params, set }) => {
      await cockpitService.inbox.remove(user.id, params.id);
      set.status = 204;
    },
    { auth: true, params: itemParams },
  )
  .get("/tasks", ({ user }) => cockpitService.tasks.list(user.id), { auth: true })
  .post("/tasks", ({ user, body }) => cockpitService.tasks.create(user.id, body), {
    auth: true,
    body: createTaskBody,
  })
  .patch(
    "/tasks/:id",
    ({ user, params, body }) => cockpitService.tasks.update(user.id, params.id, body),
    { auth: true, params: itemParams, body: updateTaskBody },
  )
  .delete(
    "/tasks/:id",
    async ({ user, params, set }) => {
      await cockpitService.tasks.remove(user.id, params.id);
      set.status = 204;
    },
    { auth: true, params: itemParams },
  )
  .get("/notes", ({ user }) => cockpitService.notes.list(user.id), { auth: true })
  .post("/notes", ({ user, body }) => cockpitService.notes.create(user.id, body), {
    auth: true,
    body: createNoteBody,
  })
  .patch(
    "/notes/:id",
    ({ user, params, body }) => cockpitService.notes.update(user.id, params.id, body),
    { auth: true, params: itemParams, body: updateNoteBody },
  )
  .delete(
    "/notes/:id",
    async ({ user, params, set }) => {
      await cockpitService.notes.remove(user.id, params.id);
      set.status = 204;
    },
    { auth: true, params: itemParams },
  )
  .post(
    "/images",
    async ({ request, user, set }) => {
      const saved = await cockpitService.images.save(user.id, await readImageBytes(request));
      set.status = 201;
      return saved;
    },
    { auth: true, parse: "none" },
  )
  .get(
    "/images/:id",
    async ({ params, user }) => {
      const image = orNotFound(await cockpitService.images.read(user.id, params.id), "No image");

      return new Response(image.data as BodyInit, {
        headers: {
          "content-type": image.contentType,
          "cache-control": "private, max-age=31536000, immutable",
          "x-content-type-options": "nosniff",
        },
      });
    },
    { auth: true, params: itemParams },
  );
