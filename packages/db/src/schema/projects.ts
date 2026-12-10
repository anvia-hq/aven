import { sql } from "drizzle-orm";
import { index, integer, pgTable, text, timestamp, uniqueIndex, uuid } from "drizzle-orm/pg-core";

import { COMPACTION_MODES } from "@aven/protocol/compaction";

import { githubInstallations } from "./github-installations";
import { organizations } from "./organizations";
import { runtimes } from "./runtimes";
import { users } from "./users";

export const projects = pgTable(
  "projects",
  {
    id: uuid("id").defaultRandom().primaryKey(),
    organizationId: text("organization_id")
      .notNull()
      .references(() => organizations.id, { onDelete: "cascade" }),
    createdBy: text("created_by")
      .notNull()
      .references(() => users.id, { onDelete: "cascade" }),
    runtimeId: uuid("runtime_id").references(() => runtimes.id, { onDelete: "restrict" }),
    githubInstallationId: uuid("github_installation_id").references(() => githubInstallations.id, {
      onDelete: "restrict",
    }),
    repoFullName: text("repo_full_name"),
    cloneUrl: text("clone_url"),
    defaultBranch: text("default_branch"),
    directory: text("directory"),
    sandboxSize: text("sandbox_size"),
    compactionMode: text("compaction_mode", { enum: COMPACTION_MODES }),
    compactionAfterTokens: integer("compaction_after_tokens"),
    name: text("name").notNull(),
    deletedAt: timestamp("deleted_at", { withTimezone: true }),
    createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp("updated_at", { withTimezone: true })
      .notNull()
      .defaultNow()
      .$onUpdate(() => new Date()),
  },
  (table) => [
    index("projects_organization_updated_idx").on(table.organizationId, table.updatedAt),
    index("projects_runtime_idx").on(table.runtimeId),
    uniqueIndex("projects_runtime_directory_idx")
      .on(table.runtimeId, table.directory)
      .where(sql`${table.deletedAt} is null`),
    uniqueIndex("projects_org_repo_idx")
      .on(table.organizationId, table.repoFullName)
      .where(sql`${table.deletedAt} is null`),
  ],
);
