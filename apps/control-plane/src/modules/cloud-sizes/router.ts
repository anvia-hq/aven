import { Elysia } from "elysia";

import { authRouter } from "../auth/router";
import { requirePlatformOwner } from "../platform/owner";
import { saveCloudMachineSizesBody } from "./schema";
import { cloudSizesService } from "./service";

export const cloudSizesRouter = new Elysia({ prefix: "/platform/cloud/sizes" })
  .use(authRouter)
  .get("/", () => cloudSizesService.current(), { auth: true })
  .put(
    "/",
    async ({ body, user }) => {
      await requirePlatformOwner(user);
      return cloudSizesService.save(body);
    },
    { auth: true, body: saveCloudMachineSizesBody },
  )
  .delete(
    "/",
    async ({ user }) => {
      await requirePlatformOwner(user);
      return cloudSizesService.reset();
    },
    { auth: true },
  );
