import { sql } from "drizzle-orm";
import { boolean, integer, pgTable, text, timestamp } from "drizzle-orm/pg-core";

import { COMPACTION_MODES } from "@aven/protocol/compaction";

import { users } from "./users";

export const userSettings = pgTable("user_settings", {
  userId: text("user_id")
    .primaryKey()
    .references(() => users.id, { onDelete: "cascade" }),
  timezone: text("timezone"),
  followUpsEnabled: boolean("follow_ups_enabled").notNull().default(false),
  followUpsProviderId: text("follow_ups_provider_id"),
  followUpsModelId: text("follow_ups_model_id"),
  compactionMode: text("compaction_mode", { enum: COMPACTION_MODES }).notNull().default("auto"),
  compactionAfterTokens: integer("compaction_after_tokens"),
  branchPrefix: text("branch_prefix"),
  dismissedNotices: text("dismissed_notices")
    .array()
    .notNull()
    .default(sql`'{}'::text[]`),
  updatedAt: timestamp("updated_at", { withTimezone: true })
    .notNull()
    .defaultNow()
    .$onUpdate(() => new Date()),
});
