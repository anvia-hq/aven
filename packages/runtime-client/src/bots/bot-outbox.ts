import type { RuntimeToControlPlane } from "@aven/protocol/types";

type BotOutboxFrame = Extract<RuntimeToControlPlane, { type: "bot.say" | "bot.end" }>;

type StoredFrame = {
  seq: number;
  message: BotOutboxFrame;
};

type OutboxEntry = {
  next: number;
  frames: StoredFrame[];
};

const MAX_ENTRIES = 5_000;

export class BotReplyOutbox {
  #entries = new Map<string, OutboxEntry>();
  #attached = new Set<string>();

  open(replyId: string) {
    if (!this.#entries.has(replyId)) {
      this.#entries.set(replyId, { next: 1, frames: [] });
    }

    this.#attached.add(replyId);
  }

  push(replyId: string, make: (seq: number) => BotOutboxFrame) {
    const entry = this.#entries.get(replyId);

    if (!entry) return null;

    const seq = entry.next;
    entry.next = seq + 1;
    const message = make(seq);
    entry.frames.push({ seq, message });

    if (entry.frames.length > MAX_ENTRIES) {
      entry.frames.splice(0, entry.frames.length - MAX_ENTRIES);
    }

    return { message, attached: this.#attached.has(replyId) };
  }

  attached(replyId: string) {
    return this.#attached.has(replyId);
  }

  detachAll() {
    this.#attached.clear();
  }

  attach(replyId: string, after: number): BotOutboxFrame[] {
    const entry = this.#entries.get(replyId);

    if (!entry) return [];

    this.#attached.add(replyId);
    return entry.frames.flatMap((stored) => (stored.seq > after ? [stored.message] : []));
  }

  ack(replyId: string) {
    this.#entries.delete(replyId);
    this.#attached.delete(replyId);
  }

  ids() {
    return [...this.#entries.keys()];
  }

  clear() {
    this.#entries.clear();
    this.#attached.clear();
  }
}
