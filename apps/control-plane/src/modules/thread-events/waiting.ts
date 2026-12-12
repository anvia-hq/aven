import { describeError } from "@aven/server-kit/errors";

import type { ThreadEventNotes } from "./event-notes";
import type { BotThreadDetail } from "@aven/protocol/types";

export const WAITING_NOTIFY_DELAY_MS = 3 * 60_000;

export function createWaitingEvents(options: {
  thread(id: string): Promise<{ createdBy: string; state: string } | null>;
  look(userId: string, id: string): Promise<BotThreadDetail>;
  notes: Pick<ThreadEventNotes, "offer">;
  isViewing?: (threadId: string, userId: string) => boolean;
  delayMs?: number;
}) {
  const {
    thread,
    look,
    notes,
    isViewing = () => false,
    delayMs = WAITING_NOTIFY_DELAY_MS,
  } = options;
  const pending = new Map<string, ReturnType<typeof setTimeout>>();

  function cancel(threadId: string) {
    const existing = pending.get(threadId);

    if (!existing) return;

    clearTimeout(existing);
    pending.delete(threadId);
  }

  async function stillRelevant(threadId: string) {
    const current = await thread(threadId);

    if (!current || current.state !== "open" || isViewing(threadId, current.createdBy)) {
      return false;
    }

    const seen = await look(current.createdBy, threadId);
    return seen.awaitingAnswer && seen.mine && !seen.running;
  }

  async function deliver(threadId: string, run: number) {
    const row = await thread(threadId);

    if (!row || row.state !== "open" || isViewing(threadId, row.createdBy)) return;

    const seen = await look(row.createdBy, threadId);

    if (!seen.awaitingAnswer || !seen.mine || seen.running) return;

    await notes.offer(
      row.createdBy,
      {
        kind: "waiting",
        thread: { id: seen.id, title: seen.title, repository: seen.repository },
        run,
        question: seen.question,
      },
      { stillRelevant: () => stillRelevant(threadId) },
    );
  }

  return {
    cancel,

    close() {
      for (const timer of pending.values()) clearTimeout(timer);
      pending.clear();
    },

    async waiting(threadId: string, run: number) {
      cancel(threadId);
      const row = await thread(threadId);

      if (!row || row.state !== "open" || isViewing(threadId, row.createdBy)) return;

      if (delayMs <= 0) {
        await deliver(threadId, run);
        return;
      }

      const timer = setTimeout(() => {
        pending.delete(threadId);
        void deliver(threadId, run).catch((error: unknown) => {
          console.warn(
            `Could not tell the main bot that thread ${threadId} waits for an answer:`,
            describeError(error),
          );
        });
      }, delayMs);
      timer.unref();
      pending.set(threadId, timer);
    },
  };
}
