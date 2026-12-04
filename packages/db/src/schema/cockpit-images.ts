import { index, pgTable, text, timestamp, uuid } from "drizzle-orm/pg-core";

import { bytea } from "./columns";
import { organizations } from "./organizations";

export const cockpitImages = pgTable(
  "cockpit_images",
  {
    id: uuid("id").defaultRandom().primaryKey(),
    organizationId: text("organization_id")
      .notNull()
      .references(() => organizations.id, { onDelete: "cascade" }),
    contentType: text("content_type").notNull(),
    data: bytea("data").notNull(),
    createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp("updated_at", { withTimezone: true })
      .notNull()
      .defaultNow()
      .$onUpdate(() => new Date()),
  },
  (table) => [index("cockpit_images_organization_idx").on(table.organizationId)],
);
