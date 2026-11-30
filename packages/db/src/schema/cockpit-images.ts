import { index, pgTable, text, timestamp, uuid } from "drizzle-orm/pg-core";

import { bytea } from "./columns";
import { users } from "./users";

export const cockpitImages = pgTable(
  "cockpit_images",
  {
    id: uuid("id").defaultRandom().primaryKey(),
    userId: text("user_id")
      .notNull()
      .references(() => users.id, { onDelete: "cascade" }),
    contentType: text("content_type").notNull(),
    data: bytea("data").notNull(),
    createdAt: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
    updatedAt: timestamp("updated_at", { withTimezone: true })
      .notNull()
      .defaultNow()
      .$onUpdate(() => new Date()),
  },
  (table) => [index("cockpit_images_user_idx").on(table.userId)],
);
