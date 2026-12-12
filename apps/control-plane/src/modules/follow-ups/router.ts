import { Elysia } from "elysia";

import { threadAccess } from "../threads/access";
import { threadParams } from "../threads/schema";
import { threadsService } from "../threads/service";
import type { createFollowUps } from "./service";

export const followUpsRouter = (followUps: ReturnType<typeof createFollowUps>) =>
  new Elysia({ prefix: "/threads" }).use(threadAccess).post(
    "/:id/follow-ups",
    async ({ params, user, organizationId }) => {
      const thread = await threadsService.get(organizationId, params.id);

      if (thread?.awaitingAnswer) return { suggestions: [] as string[] };

      return followUps.forThread({ organizationId, userId: user.id }, params.id);
    },
    { thread: "drive", params: threadParams },
  );
