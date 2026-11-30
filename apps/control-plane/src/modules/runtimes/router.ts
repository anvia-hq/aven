import { Elysia, status } from "elysia";

import { ForbiddenError, orNotFound } from "@aven/server-kit/errors";
import { isOwnerOrAdmin } from "../auth/members";
import { authRouter } from "../auth/router";
import type { LensProxy } from "../lens/proxy";
import { platformService } from "../platform/service";
import { isBehind, serverBuild } from "./build";
import { connectRouter } from "./connect";
import { createLatestRelease } from "./latest-release";
import { type RunGateway, runGateway } from "./gateway";
import type { RuntimeHub } from "./hub";
import {
  createFolderBody,
  createRuntimeBody,
  foldersQuery,
  githubModeBody,
  renameRuntimeBody,
  runtimeParams,
  updateRuntimeBody,
} from "./schema";
import { runnerFolders } from "./folders";
import { requestUpdate } from "./update";
import { updateTarget } from "./update-target";
import { stopCloudRuntime } from "./providers";
import { isCloudTemplate } from "@aven/sandbox/cloud-config";
import { LOCAL_RUNTIME_ID, runtimesService } from "./service";
import type { LatestRelease } from "./types";

async function canManageRuntime(
  runtime: { id: string; ownerId: string | null },
  organizationId: string,
  user: { id: string; email: string },
) {
  return runtime.id === LOCAL_RUNTIME_ID
    ? platformService.isOwner(user)
    : runtime.ownerId === user.id || (await isOwnerOrAdmin(organizationId, user.id));
}

export const runtimesRouter = (
  hub: RuntimeHub,
  latest: LatestRelease = createLatestRelease(),
  lens?: Pick<LensProxy, "forward" | "revoke">,
  gateway: Pick<RunGateway, "forward"> = runGateway,
) => {
  const folders = runnerFolders(hub);
  return new Elysia({ prefix: "/runtimes" })
    .use(authRouter)
    .use(connectRouter(hub))
    .get(
      "/",
      async ({ organizationId, user }) => {
        const rows = await runtimesService.list(organizationId, user.id);
        const server = serverBuild();
        return Promise.all(
          rows.map(async (runtime) => {
            const build = hub.buildOf(runtime.id) ?? null;
            return {
              ...runtime,
              online: hub.isOnline(runtime.id),
              build,
              outdated: isBehind(build ?? undefined, server),
              isControlPlane: runtime.id === LOCAL_RUNTIME_ID,
              isCloud: isCloudTemplate(runtime.id),
              updateTo: await updateTarget(
                { build: build ?? undefined, isControlPlane: runtime.id === LOCAL_RUNTIME_ID },
                server,
                latest,
              ),
              canUpdate: hub.canUpdateOf(runtime.id),
              stats: hub.statsOf(runtime.id) ?? null,
              github: hub.get(runtime.id)?.github ?? null,
            };
          }),
        );
      },
      { auth: true, org: true },
    )
    .post(
      "/",
      ({ body, organizationId, user }) => runtimesService.create(organizationId, user.id, body),
      { auth: true, org: true, body: createRuntimeBody },
    )
    .all(
      "/gateway/:segment/*",
      ({ request, params, server }) => {
        server?.timeout(request, 0);
        return gateway.forward(request, params.segment, params["*"]);
      },
      { parse: "none" },
    )
    .post(
      "/lens/*",
      ({ request, params }) =>
        lens
          ? lens.forward(request, params["*"])
          : Response.json({ error: "Anvia Lens is not configured" }, { status: 503 }),
      { parse: "none" },
    )
    .patch(
      "/:id",
      async ({ params, body, organizationId, user }) => {
        const runtime = orNotFound(
          await runtimesService.get(organizationId, params.id),
          "Runtime not found",
        );

        if (!(await canManageRuntime(runtime, organizationId, user))) {
          throw new ForbiddenError(
            runtime.id === LOCAL_RUNTIME_ID
              ? "Only a platform owner can rename the built-in runner"
              : "Only the runner's owner, an owner or an admin can rename it",
          );
        }

        return orNotFound(
          await runtimesService.rename(organizationId, params.id, body.name),
          "Runtime not found",
        );
      },
      { auth: true, org: true, params: runtimeParams, body: renameRuntimeBody },
    )
    .patch(
      "/:id/github",
      async ({ params, body, organizationId, user }) => {
        const runtime = orNotFound(
          await runtimesService.get(organizationId, params.id),
          "Runtime not found",
        );

        if (!(await canManageRuntime(runtime, organizationId, user))) {
          throw new ForbiddenError(
            "Only the runner's owner, an owner or an admin can change which GitHub it uses",
          );
        }

        return orNotFound(
          await runtimesService.setGithubMode(organizationId, params.id, body.githubMode),
          "Runtime not found",
        );
      },
      { auth: true, org: true, params: runtimeParams, body: githubModeBody },
    )
    .post(
      "/:id/rotate",
      async ({ params, organizationId, user }) => {
        const rotated = orNotFound(
          await runtimesService.rotate(organizationId, user.id, params.id),
          "Runtime not found",
        );
        hub.disconnect(params.id, "Token rotated");
        lens?.revoke(params.id);
        return rotated;
      },
      { auth: true, org: true, params: runtimeParams },
    )
    .post(
      "/:id/update",
      async ({ params, body, organizationId, user }) => {
        if (!(await isOwnerOrAdmin(organizationId, user.id)))
          throw new ForbiddenError("Only an owner or an admin can update a runner");

        const runtime = orNotFound(
          await runtimesService.get(organizationId, params.id),
          "Runtime not found",
        );
        const release = await updateTarget(
          { build: hub.buildOf(runtime.id), isControlPlane: runtime.id === LOCAL_RUNTIME_ID },
          serverBuild(),
          latest,
        );
        const result = await requestUpdate(hub, runtime.id, release, body?.release);
        return status(202, result);
      },
      { auth: true, org: true, params: runtimeParams, body: updateRuntimeBody },
    )
    .get(
      "/:id/folders",
      async ({ params, query, organizationId, user }) => {
        orNotFound(
          await runtimesService.get(organizationId, params.id, user.id),
          "Runtime not found",
        );
        return folders.list(params.id, query.path);
      },
      { auth: true, org: true, params: runtimeParams, query: foldersQuery },
    )
    .post(
      "/:id/folders",
      async ({ params, body, organizationId, user }) => {
        orNotFound(
          await runtimesService.get(organizationId, params.id, user.id),
          "Runtime not found",
        );
        return folders.create(params.id, body.path, body.name);
      },
      { auth: true, org: true, params: runtimeParams, body: createFolderBody },
    )
    .delete(
      "/:id",
      async ({ params, organizationId, user }) => {
        const revoked = orNotFound(
          await runtimesService.revoke(organizationId, user.id, params.id),
          "Runtime not found",
        );
        await stopCloudRuntime(params.id).catch((error: unknown) => {
          console.error(
            `Could not stop the sandbox of runtime ${params.id}: ${error instanceof Error ? error.message : error}`,
          );
        });
        hub.disconnect(params.id, "Revoked");
        lens?.revoke(params.id);
        return revoked;
      },
      { auth: true, org: true, params: runtimeParams },
    );
};
