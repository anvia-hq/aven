import { db } from "@aven/db/client";
import { userSettings } from "@aven/db/schema/user-settings";
import { normalizeBranchPrefix, parseBranchPrefix } from "@aven/protocol/thread-branch";
import { eq, sql } from "drizzle-orm";

import { checkTimezone, CronError, systemTimezone } from "@aven/server-kit/cron";
import { UnprocessableError } from "@aven/server-kit/errors";
import { serverSmallModel } from "../providers/server-small-model";
import { serverModelsService } from "../server-models/service";
import type {
  CompactionSettings,
  FollowUpSettings,
  FollowUpView,
  ServerSmallModelView,
} from "./types";

serverSmallModel(process.env);

async function serverModelView(): Promise<ServerSmallModelView | null> {
  const { small } = await serverModelsService.view();
  return small ? { provider: small.kind, modelId: small.modelId } : null;
}

export const preferencesService = {
  async timezone(userId: string) {
    const [row] = await db.select().from(userSettings).where(eq(userSettings.userId, userId));
    return row?.timezone ?? systemTimezone();
  },

  async get(userId: string) {
    const [row] = await db.select().from(userSettings).where(eq(userSettings.userId, userId));
    return {
      timezone: row?.timezone ?? null,
      defaultTimezone: systemTimezone(),
      branchPrefix: row?.branchPrefix ?? null,
      dismissedNotices: row?.dismissedNotices ?? [],
      followUps: {
        enabled: row?.followUpsEnabled ?? false,
        providerId: row?.followUpsProviderId ?? null,
        modelId: row?.followUpsModelId ?? null,
        serverModel: await serverModelView(),
      } satisfies FollowUpView,
      compaction: {
        mode: row?.compactionMode ?? "auto",
        afterTokens: row?.compactionMode === "custom" ? (row.compactionAfterTokens ?? null) : null,
      } satisfies CompactionSettings,
    };
  },

  async branchPrefix(userId: string): Promise<string | null> {
    const [row] = await db
      .select({ branchPrefix: userSettings.branchPrefix })
      .from(userSettings)
      .where(eq(userSettings.userId, userId));
    return row?.branchPrefix ?? null;
  },

  async setBranchPrefix(userId: string, raw: string | null) {
    const normalized = normalizeBranchPrefix(raw);

    if (normalized !== null && parseBranchPrefix(normalized) === null) {
      throw new UnprocessableError("Invalid branch prefix");
    }

    await db
      .insert(userSettings)
      .values({ userId, branchPrefix: normalized })
      .onConflictDoUpdate({
        target: userSettings.userId,
        set: { branchPrefix: normalized },
      });
    return { branchPrefix: normalized };
  },

  async compaction(userId: string): Promise<CompactionSettings> {
    const [row] = await db
      .select({
        compactionMode: userSettings.compactionMode,
        compactionAfterTokens: userSettings.compactionAfterTokens,
      })
      .from(userSettings)
      .where(eq(userSettings.userId, userId));
    return {
      mode: row?.compactionMode ?? "auto",
      afterTokens: row?.compactionMode === "custom" ? (row.compactionAfterTokens ?? null) : null,
    };
  },

  async setCompaction(userId: string, compaction: CompactionSettings) {
    const values = {
      compactionMode: compaction.mode,
      compactionAfterTokens: compaction.mode === "custom" ? compaction.afterTokens : null,
    };
    await db
      .insert(userSettings)
      .values({ userId, ...values })
      .onConflictDoUpdate({ target: userSettings.userId, set: values });
    return {
      mode: values.compactionMode,
      afterTokens: values.compactionAfterTokens,
    } satisfies CompactionSettings;
  },

  async followUps(userId: string) {
    return (await this.get(userId)).followUps;
  },

  async setFollowUps(userId: string, followUps: FollowUpSettings) {
    const values = {
      followUpsEnabled: followUps.enabled,
      followUpsProviderId: followUps.providerId,
      followUpsModelId: followUps.modelId,
    };
    await db
      .insert(userSettings)
      .values({ userId, ...values })
      .onConflictDoUpdate({ target: userSettings.userId, set: values });
    return { ...followUps, serverModel: await serverModelView() } satisfies FollowUpView;
  },

  async dismissNotice(userId: string, id: string) {
    await db
      .insert(userSettings)
      .values({ userId, dismissedNotices: [id] })
      .onConflictDoUpdate({
        target: userSettings.userId,
        set: {
          dismissedNotices: sql`(select coalesce(array_agg(distinct n), '{}') from unnest(${userSettings.dismissedNotices} || ${id}::text) as n)`,
        },
      });
    return { dismissed: id };
  },

  async setDefaultTimezone(userId: string, timezone: string) {
    this.check(timezone);
    await db.insert(userSettings).values({ userId, timezone }).onConflictDoNothing();
    return { timezone: await this.timezone(userId) };
  },

  check(timezone: string) {
    try {
      checkTimezone(timezone);
    } catch (error) {
      if (error instanceof CronError) throw new UnprocessableError(error.message);

      throw error;
    }
  },

  async setTimezone(userId: string, timezone: string) {
    this.check(timezone);
    await db
      .insert(userSettings)
      .values({ userId, timezone })
      .onConflictDoUpdate({ target: userSettings.userId, set: { timezone } });
    return { timezone };
  },
};
