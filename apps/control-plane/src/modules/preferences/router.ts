import { Elysia } from "elysia";

import { authRouter } from "../auth/router";
import {
  branchPrefixBody,
  compactionBody,
  followUpsBody,
  noticeParams,
  timezoneBody,
} from "./schema";
import { preferencesService } from "./service";

export const preferencesRouter = new Elysia({ prefix: "/preferences" })
  .use(authRouter)
  .get("/", ({ user }) => preferencesService.get(user.id), { auth: true })
  .post(
    "/default-timezone",
    ({ user, body }) => preferencesService.setDefaultTimezone(user.id, body.timezone),
    { auth: true, body: timezoneBody },
  )
  .put("/timezone", ({ user, body }) => preferencesService.setTimezone(user.id, body.timezone), {
    auth: true,
    body: timezoneBody,
  })
  .post(
    "/notices/:id/dismiss",
    ({ user, params }) => preferencesService.dismissNotice(user.id, params.id),
    {
      auth: true,
      params: noticeParams,
    },
  )
  .put("/follow-ups", ({ user, body }) => preferencesService.setFollowUps(user.id, body), {
    auth: true,
    body: followUpsBody,
  })
  .put("/compaction", ({ user, body }) => preferencesService.setCompaction(user.id, body), {
    auth: true,
    body: compactionBody,
  })
  .put(
    "/branch-prefix",
    ({ user, body }) => preferencesService.setBranchPrefix(user.id, body.branchPrefix),
    {
      auth: true,
      body: branchPrefixBody,
    },
  );
