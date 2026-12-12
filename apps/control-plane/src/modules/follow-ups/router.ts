import { Elysia } from "elysia";

import { threadAccess } from "../threads/access";
import { threadParams } from "../threads/schema";
import type { createFollowUps } from "./service";

export const followUpsRouter = (followUps: ReturnType<typeof createFollowUps>) =>
  new Elysia({ prefix: "/threads" }).use(threadAccess).post(
    "/:id/follow-ups",
    async ({ params, user, organizationId, thread }) => {
      if (thread.awaitingAnswer) return { suggestions: [] as string[] };

      return followUps.forThread({ organizationId, userId: user.id }, params.id);
    },
    { thread: "drive", params: threadParams },
  );
