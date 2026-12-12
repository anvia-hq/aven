import { db } from "@aven/db/client";
import { botSchedules } from "@aven/db/schema/bot-schedules";
import { SCHEDULE_CATCH_UP_MS } from "@aven/protocol/schedules";
import { and, asc, eq, isNotNull, lte } from "drizzle-orm";

import { describeTime, nextRun } from "@aven/server-kit/cron";
import { describeError } from "@aven/server-kit/errors";
import { createPoller } from "@aven/server-kit/poller";
import type { BotScheduleRow } from "@aven/db/schema/types";
import type { ScheduleStatus } from "@aven/protocol/types";

const LATE_MS = 2 * 60_000;
const TICK_LIMIT = 100;
const ERROR_MAX = 500;

const errorText = (error: unknown) => describeError(error).slice(0, ERROR_MAX);

function scheduleNote(schedule: BotScheduleRow, due: Date, late: boolean) {
  return [
    `Scheduled task "${schedule.name}" (schedule id ${schedule.id}) is due now, set for ${describeTime(due, schedule.timezone)}.`,
    late
      ? "It is running late because the app was off or busy when it was due. Do it now anyway."
      : "",
    "Nobody is watching this run, so do not call ask_question: make reasonable choices and finish. Do not message the person just to say you started. Send a short message only to say what you found or did, or why you could not.",
    `The task:\n${schedule.prompt}`,
  ]
    .filter(Boolean)
    .join("\n\n");
}

export function createScheduler(options: {
  fire(
    schedule: { userId: string; botId: string },
    note: string,
    onSettled?: (outcome: { ok: boolean; error?: string }) => void | Promise<void>,
  ): Promise<void>;
  isBusy(botId: string): boolean;
  intervalMs: number;
}) {
  const { fire, isBusy, intervalMs } = options;

  async function handle(schedule: BotScheduleRow, now: Date) {
    const due = schedule.nextRunAt!;
    let next: Date | null;
    try {
      next = nextRun(schedule.cron, schedule.timezone, now);
    } catch (error) {
      const reason = errorText(error);
      console.warn(`Schedule ${schedule.id} could not be run:`, reason);
      await db
        .update(botSchedules)
        .set({ nextRunAt: null, lastStatus: "failed", lastError: reason })
        .where(and(eq(botSchedules.id, schedule.id), eq(botSchedules.nextRunAt, due)));
      return;
    }

    const lateness = now.getTime() - due.getTime();
    const [claimed] = await db
      .update(botSchedules)
      .set({ nextRunAt: next })
      .where(and(eq(botSchedules.id, schedule.id), eq(botSchedules.nextRunAt, due)))
      .returning({ id: botSchedules.id });

    if (!claimed) return;

    let status: ScheduleStatus;
    let lastError: string | null = null;
    const recorded = Promise.withResolvers<void>();

    if (isBusy(schedule.botId)) status = "busy";
    else if (lateness > SCHEDULE_CATCH_UP_MS) status = "missed";
    else {
      status = lateness > LATE_MS ? "late" : "started";
      try {
        await fire(schedule, scheduleNote(schedule, due, status === "late"), async (outcome) => {
          if (outcome.ok) return;

          const reason = (outcome.error ?? "The bot could not finish the scheduled reply").slice(
            0,
            ERROR_MAX,
          );
          await recorded.promise;
          await db
            .update(botSchedules)
            .set({ lastStatus: "failed", lastError: reason })
            .where(and(eq(botSchedules.id, schedule.id), eq(botSchedules.lastRunAt, now)));
        });
      } catch (error) {
        lastError = errorText(error);
        console.warn(`Schedule ${schedule.id} could not wake its bot:`, lastError);
        status = "failed";
      }
    }

    const ran = status === "started" || status === "late";
    try {
      await db
        .update(botSchedules)
        .set(
          ran
            ? { lastStatus: status, lastRunAt: now, lastError: null }
            : { lastStatus: status, lastError },
        )
        .where(eq(botSchedules.id, schedule.id));
    } finally {
      recorded.resolve();
    }
  }

  async function tick(now = new Date()) {
    const due = await db
      .select()
      .from(botSchedules)
      .where(
        and(
          eq(botSchedules.enabled, true),
          isNotNull(botSchedules.nextRunAt),
          lte(botSchedules.nextRunAt, now),
        ),
      )
      .orderBy(asc(botSchedules.nextRunAt))
      .limit(TICK_LIMIT);
    for (const schedule of due) {
      await handle(schedule, now).catch((error: unknown) => {
        console.warn(`Schedule ${schedule.id} could not be run:`, describeError(error));
      });
    }
  }

  const poller = createPoller({
    intervalMs,
    run: tick,
    onError: (error) => console.warn("A schedule tick failed:", describeError(error)),
  });

  return { tick, start: poller.start, close: poller.close };
}
