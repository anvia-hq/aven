import { db } from "@aven/db/client";
import { cockpitImages } from "@aven/db/schema/cockpit-images";
import { cockpitInboxItems } from "@aven/db/schema/cockpit-inbox-items";
import { cockpitNotes } from "@aven/db/schema/cockpit-notes";
import { cockpitTags } from "@aven/db/schema/cockpit-tags";
import { cockpitTasks } from "@aven/db/schema/cockpit-tasks";
import {
  COCKPIT_IMAGE_MAX_BYTES,
  COCKPIT_ITEMS_MAX,
  TAGS_DEFINED_MAX,
} from "@aven/protocol/cockpit";
import { imageType } from "@aven/protocol/image-type";
import { and, asc, count, desc, eq, sql } from "drizzle-orm";

import { ConflictError, NotFoundError, UnprocessableError } from "@aven/server-kit/errors";
import type {
  CreateInboxBody,
  CreateNoteBody,
  CreateTaskBody,
  UpdateInboxBody,
  UpdateNoteBody,
  UpdateTaskBody,
} from "./schema";
import type { CockpitInboxItemRow, CockpitNoteRow, CockpitTaskRow } from "@aven/db/schema/types";
import type { CockpitNote, CockpitTag, CockpitTask, InboxItem } from "@aven/protocol/types";

type Tx = Parameters<Parameters<typeof db.transaction>[0]>[0];

const iso = (date: Date) => date.toISOString();

const inboxView = (row: CockpitInboxItemRow): InboxItem => ({
  id: row.id,
  title: row.title,
  body: row.body,
  tags: row.tags,
  done: row.done,
  createdAt: iso(row.createdAt),
  updatedAt: iso(row.updatedAt),
});

const taskView = (row: CockpitTaskRow): CockpitTask => ({
  id: row.id,
  number: row.number,
  title: row.title,
  description: row.description,
  status: row.status,
  priority: row.priority,
  dueDate: row.dueDate,
  tags: row.tags,
  position: row.position,
  createdAt: iso(row.createdAt),
  updatedAt: iso(row.updatedAt),
});

const noteView = (row: CockpitNoteRow): CockpitNote => ({
  id: row.id,
  title: row.title,
  body: row.body,
  tags: row.tags,
  pinned: row.pinned,
  createdAt: iso(row.createdAt),
  updatedAt: iso(row.updatedAt),
});

async function lockWorkspace(tx: Tx, organizationId: string, kind: string) {
  await tx.execute(
    sql`select pg_advisory_xact_lock(hashtext(${`cockpit|${kind}|${organizationId}`}))`,
  );
}

async function roomFor(
  tx: Tx,
  table: typeof cockpitInboxItems | typeof cockpitTasks | typeof cockpitNotes,
  organizationId: string,
) {
  const [counted] = await tx
    .select({ n: count() })
    .from(table)
    .where(eq(table.organizationId, organizationId));

  if ((counted?.n ?? 0) >= COCKPIT_ITEMS_MAX) {
    throw new UnprocessableError(`You can keep at most ${COCKPIT_ITEMS_MAX} of these`);
  }
}

const notFound = (what: string) => new NotFoundError(`${what} not found`);

async function tagInUse(tx: Tx, organizationId: string, name: string) {
  for (const table of [cockpitInboxItems, cockpitTasks, cockpitNotes]) {
    const [row] = await tx
      .select({ id: table.id })
      .from(table)
      .where(and(eq(table.organizationId, organizationId), sql`${name} = any(${table.tags})`))
      .limit(1);

    if (row) return true;
  }
  return false;
}

async function checkDefinedRoom(tx: Tx, organizationId: string) {
  const [row] = await tx
    .select({ n: count() })
    .from(cockpitTags)
    .where(eq(cockpitTags.organizationId, organizationId));

  if (Number(row?.n ?? 0) >= TAGS_DEFINED_MAX) {
    throw new UnprocessableError(`At most ${TAGS_DEFINED_MAX} tags`);
  }
}

export const cockpitService = {
  inbox: {
    async list(organizationId: string) {
      const rows = await db
        .select()
        .from(cockpitInboxItems)
        .where(eq(cockpitInboxItems.organizationId, organizationId))
        .orderBy(desc(cockpitInboxItems.createdAt));
      return rows.map(inboxView);
    },
    async create(organizationId: string, input: CreateInboxBody) {
      const row = await db.transaction(async (tx) => {
        await lockWorkspace(tx, organizationId, "inbox");
        await roomFor(tx, cockpitInboxItems, organizationId);
        const [made] = await tx
          .insert(cockpitInboxItems)
          .values({
            organizationId,
            title: input.title,
            body: input.body ?? "",
            tags: input.tags ?? [],
          })
          .returning();
        return made!;
      });
      return inboxView(row);
    },
    async update(organizationId: string, id: string, input: UpdateInboxBody) {
      const [row] = await db
        .update(cockpitInboxItems)
        .set(input)
        .where(
          and(eq(cockpitInboxItems.organizationId, organizationId), eq(cockpitInboxItems.id, id)),
        )
        .returning();

      if (!row) throw notFound("Inbox item");

      return inboxView(row);
    },
    async remove(organizationId: string, id: string) {
      const [gone] = await db
        .delete(cockpitInboxItems)
        .where(
          and(eq(cockpitInboxItems.organizationId, organizationId), eq(cockpitInboxItems.id, id)),
        )
        .returning({ id: cockpitInboxItems.id });

      if (!gone) throw notFound("Inbox item");
    },
  },

  tasks: {
    async list(organizationId: string) {
      const rows = await db
        .select()
        .from(cockpitTasks)
        .where(eq(cockpitTasks.organizationId, organizationId))
        .orderBy(asc(cockpitTasks.position), desc(cockpitTasks.number));
      return rows.map(taskView);
    },
    async create(organizationId: string, input: CreateTaskBody) {
      const status = input.status ?? "todo";
      const row = await db.transaction(async (tx) => {
        await lockWorkspace(tx, organizationId, "tasks");
        await roomFor(tx, cockpitTasks, organizationId);
        const [last] = await tx
          .select({
            number: sql<number>`coalesce(max(${cockpitTasks.number}), 0)`,
          })
          .from(cockpitTasks)
          .where(eq(cockpitTasks.organizationId, organizationId));
        const [top] = await tx
          .select({ position: sql<number | null>`min(${cockpitTasks.position})` })
          .from(cockpitTasks)
          .where(
            and(eq(cockpitTasks.organizationId, organizationId), eq(cockpitTasks.status, status)),
          );
        const [made] = await tx
          .insert(cockpitTasks)
          .values({
            organizationId,
            number: Number(last?.number ?? 0) + 1,
            title: input.title,
            description: input.description ?? "",
            status,
            priority: input.priority ?? "none",
            dueDate: input.dueDate ?? null,
            tags: input.tags ?? [],
            position: top?.position == null ? 0 : Number(top.position) - 1,
          })
          .returning();
        return made!;
      });
      return taskView(row);
    },
    async update(organizationId: string, id: string, input: UpdateTaskBody) {
      const [row] = await db
        .update(cockpitTasks)
        .set(input)
        .where(and(eq(cockpitTasks.organizationId, organizationId), eq(cockpitTasks.id, id)))
        .returning();

      if (!row) throw notFound("Task");

      return taskView(row);
    },
    async remove(organizationId: string, id: string) {
      const [gone] = await db
        .delete(cockpitTasks)
        .where(and(eq(cockpitTasks.organizationId, organizationId), eq(cockpitTasks.id, id)))
        .returning({ id: cockpitTasks.id });

      if (!gone) throw notFound("Task");
    },
  },

  notes: {
    async list(organizationId: string) {
      const rows = await db
        .select()
        .from(cockpitNotes)
        .where(eq(cockpitNotes.organizationId, organizationId))
        .orderBy(desc(cockpitNotes.pinned), desc(cockpitNotes.updatedAt));
      return rows.map(noteView);
    },
    async create(organizationId: string, input: CreateNoteBody) {
      const row = await db.transaction(async (tx) => {
        await lockWorkspace(tx, organizationId, "notes");
        await roomFor(tx, cockpitNotes, organizationId);
        const [made] = await tx
          .insert(cockpitNotes)
          .values({
            organizationId,
            title: input.title,
            body: input.body ?? "",
            tags: input.tags ?? [],
            pinned: input.pinned ?? false,
          })
          .returning();
        return made!;
      });
      return noteView(row);
    },
    async update(organizationId: string, id: string, input: UpdateNoteBody) {
      const [row] = await db
        .update(cockpitNotes)
        .set(input)
        .where(and(eq(cockpitNotes.organizationId, organizationId), eq(cockpitNotes.id, id)))
        .returning();

      if (!row) throw notFound("Note");

      return noteView(row);
    },
    async remove(organizationId: string, id: string) {
      const [gone] = await db
        .delete(cockpitNotes)
        .where(and(eq(cockpitNotes.organizationId, organizationId), eq(cockpitNotes.id, id)))
        .returning({ id: cockpitNotes.id });

      if (!gone) throw notFound("Note");
    },
  },

  async tags(organizationId: string): Promise<CockpitTag[]> {
    const counted = async (
      table: typeof cockpitInboxItems | typeof cockpitTasks | typeof cockpitNotes,
    ) => {
      const rows = await db
        .select({ name: sql<string>`unnest(${table.tags})`, n: count() })
        .from(table)
        .where(eq(table.organizationId, organizationId))
        .groupBy(sql`1`);
      return new Map(rows.map((row) => [row.name, Number(row.n)]));
    };
    const [inbox, tasks, notes, defined] = await Promise.all([
      counted(cockpitInboxItems),
      counted(cockpitTasks),
      counted(cockpitNotes),
      db
        .select({ name: cockpitTags.name, color: cockpitTags.color })
        .from(cockpitTags)
        .where(eq(cockpitTags.organizationId, organizationId)),
    ]);
    const colors = new Map(defined.map((row) => [row.name, row.color]));
    const names = new Set([...inbox.keys(), ...tasks.keys(), ...notes.keys(), ...colors.keys()]);
    return [...names]
      .map((name) => ({
        name,
        color: colors.get(name) ?? null,
        inbox: inbox.get(name) ?? 0,
        tasks: tasks.get(name) ?? 0,
        notes: notes.get(name) ?? 0,
      }))
      .sort(
        (a, b) =>
          b.inbox + b.tasks + b.notes - (a.inbox + a.tasks + a.notes) ||
          a.name.localeCompare(b.name),
      );
  },

  async addTag(organizationId: string, input: { name: string; color?: string | null }) {
    await db.transaction(async (tx) => {
      await lockWorkspace(tx, organizationId, "tags");
      const [defined] = await tx
        .select({ id: cockpitTags.id })
        .from(cockpitTags)
        .where(
          and(eq(cockpitTags.organizationId, organizationId), eq(cockpitTags.name, input.name)),
        );

      if (defined || (await tagInUse(tx, organizationId, input.name))) {
        throw new ConflictError(`There is a tag ${input.name} already`);
      }

      await checkDefinedRoom(tx, organizationId);
      await tx
        .insert(cockpitTags)
        .values({ organizationId, name: input.name, color: input.color ?? null });
    });
    return this.tag(organizationId, input.name);
  },

  async colorTag(organizationId: string, name: string, color: string | null) {
    const tag = await this.tag(organizationId, name);
    await db.transaction(async (tx) => {
      await lockWorkspace(tx, organizationId, "tags");
      const [row] = await tx
        .select({ id: cockpitTags.id })
        .from(cockpitTags)
        .where(and(eq(cockpitTags.organizationId, organizationId), eq(cockpitTags.name, name)));

      if (row && color === null && (await tagInUse(tx, organizationId, name))) {
        await tx.delete(cockpitTags).where(eq(cockpitTags.id, row.id));
      } else if (row) {
        await tx.update(cockpitTags).set({ color }).where(eq(cockpitTags.id, row.id));
      } else if (color !== null) {
        await checkDefinedRoom(tx, organizationId);
        await tx.insert(cockpitTags).values({ organizationId, name, color });
      }
    });
    return { ...tag, color };
  },

  async tag(organizationId: string, name: string) {
    const tag = (await this.tags(organizationId)).find((each) => each.name === name);

    if (!tag) throw notFound("Tag");

    return tag;
  },

  images: {
    async save(organizationId: string, bytes: Uint8Array) {
      if (bytes.length === 0) {
        throw new UnprocessableError("The image is empty");
      }

      if (bytes.length > COCKPIT_IMAGE_MAX_BYTES) {
        throw new UnprocessableError(
          `The image is too large: keep it under ${COCKPIT_IMAGE_MAX_BYTES / 1024 / 1024} MB`,
        );
      }

      const contentType = imageType(bytes);

      if (!contentType) {
        throw new UnprocessableError("The image must be a PNG, JPEG, GIF or WebP");
      }

      const [row] = await db
        .insert(cockpitImages)
        .values({ organizationId, contentType, data: Buffer.from(bytes) })
        .returning({ id: cockpitImages.id, contentType: cockpitImages.contentType });

      return { id: row!.id, url: `/api/cockpit/images/${row!.id}`, contentType: row!.contentType };
    },

    async read(organizationId: string, id: string) {
      const [row] = await db
        .select({ contentType: cockpitImages.contentType, data: cockpitImages.data })
        .from(cockpitImages)
        .where(and(eq(cockpitImages.id, id), eq(cockpitImages.organizationId, organizationId)));

      return row ?? null;
    },
  },
};
