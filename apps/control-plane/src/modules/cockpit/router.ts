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
  .get("/tags", ({ organizationId }) => cockpitService.tags(organizationId), {
    auth: true,
    org: true,
  })
  .post(
    "/tags",
    async ({ organizationId, body, set }) => {
      const tag = await cockpitService.addTag(organizationId, body);
      set.status = 201;
      return tag;
    },
    { auth: true, org: true, body: createTagBody },
  )
  .patch(
    "/tags/:name",
    ({ organizationId, params, body }) =>
      cockpitService.colorTag(organizationId, params.name, body.color),
    { auth: true, org: true, params: tagParams, body: updateTagBody },
  )
  .get("/inbox", ({ organizationId }) => cockpitService.inbox.list(organizationId), {
    auth: true,
    org: true,
  })
  .post("/inbox", ({ organizationId, body }) => cockpitService.inbox.create(organizationId, body), {
    auth: true,
    org: true,
    body: createInboxBody,
  })
  .patch(
    "/inbox/:id",
    ({ organizationId, params, body }) =>
      cockpitService.inbox.update(organizationId, params.id, body),
    { auth: true, org: true, params: itemParams, body: updateInboxBody },
  )
  .delete(
    "/inbox/:id",
    async ({ organizationId, params, set }) => {
      await cockpitService.inbox.remove(organizationId, params.id);
      set.status = 204;
    },
    { auth: true, org: true, params: itemParams },
  )
  .get("/tasks", ({ organizationId }) => cockpitService.tasks.list(organizationId), {
    auth: true,
    org: true,
  })
  .post("/tasks", ({ organizationId, body }) => cockpitService.tasks.create(organizationId, body), {
    auth: true,
    org: true,
    body: createTaskBody,
  })
  .patch(
    "/tasks/:id",
    ({ organizationId, params, body }) =>
      cockpitService.tasks.update(organizationId, params.id, body),
    { auth: true, org: true, params: itemParams, body: updateTaskBody },
  )
  .delete(
    "/tasks/:id",
    async ({ organizationId, params, set }) => {
      await cockpitService.tasks.remove(organizationId, params.id);
      set.status = 204;
    },
    { auth: true, org: true, params: itemParams },
  )
  .get("/notes", ({ organizationId }) => cockpitService.notes.list(organizationId), {
    auth: true,
    org: true,
  })
  .post("/notes", ({ organizationId, body }) => cockpitService.notes.create(organizationId, body), {
    auth: true,
    org: true,
    body: createNoteBody,
  })
  .patch(
    "/notes/:id",
    ({ organizationId, params, body }) =>
      cockpitService.notes.update(organizationId, params.id, body),
    { auth: true, org: true, params: itemParams, body: updateNoteBody },
  )
  .delete(
    "/notes/:id",
    async ({ organizationId, params, set }) => {
      await cockpitService.notes.remove(organizationId, params.id);
      set.status = 204;
    },
    { auth: true, org: true, params: itemParams },
  )
  .post(
    "/images",
    async ({ organizationId, request, set }) => {
      const saved = await cockpitService.images.save(organizationId, await readImageBytes(request));
      set.status = 201;
      return saved;
    },
    { auth: true, org: true, parse: "none" },
  )
  .get(
    "/images/:id",
    async ({ organizationId, params }) => {
      const image = orNotFound(
        await cockpitService.images.read(organizationId, params.id),
        "No image",
      );

      return new Response(image.data as BodyInit, {
        headers: {
          "content-type": image.contentType,
          "cache-control": "private, max-age=31536000, immutable",
          "x-content-type-options": "nosniff",
        },
      });
    },
    { auth: true, org: true, params: itemParams },
  );
