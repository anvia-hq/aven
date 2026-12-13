import {
  boolean,
  index,
  jsonb,
  pgTable,
  text,
  timestamp,
  uniqueIndex,
  uuid,
} from "drizzle-orm/pg-core";
import { sql } from "drizzle-orm";

import { CUSTOM_WIRE_PROTOCOLS, PROVIDERS } from "@aven/protocol/runtime-wire";
import type { CustomModelSpec } from "@aven/protocol/types";

import { users } from "./users";

export const providers = pgTable(
  "providers",
  {
    id: uuid("id").defaultRandom().primaryKey(),
    userId: text("user_id")
      .notNull()
      .references(() => users.id, { onDelete: "cascade" }),
    kind: text("kind", { enum: PROVIDERS }).notNull(),
    name: text("name").notNull(),
    baseUrl: text("base_url"),
    modelId: text("model_id"),
    reasoningEffort: text("reasoning_effort"),
    wireProtocol: text("wire_protocol", { enum: CUSTOM_WIRE_PROTOCOLS }),
    catalogVendor: text("catalog_vendor"),
    customModels: jsonb("custom_models").$type<CustomModelSpec[]>(),
    apiKeyEncrypted: text("api_key_encrypted"),
    keyHint: text("key_hint"),
    keyDigest: text("key_digest"),
    isDefault: boolean("is_default").notNull().default(false),
    createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp("updated_at", { withTimezone: true })
      .notNull()
      .defaultNow()
      .$onUpdate(() => new Date()),
  },
  (table) => [
    index("providers_user_idx").on(table.userId),
    index("providers_key_digest_idx").on(table.keyDigest),
    uniqueIndex("providers_user_default_idx")
      .on(table.userId)
      .where(sql`${table.isDefault}`),
  ],
);
