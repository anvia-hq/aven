import { describe, expect, test } from "bun:test";
import type { MemoryScope, MemoryStore, Message } from "@anvia/core";

import { answerBotMemory } from "./memory-answer";

const scope: MemoryScope = { sessionId: "bot-1", userId: "u1" };
const message = (text: string): Message => ({ role: "user", content: [{ type: "text", text }] });

function recordingStore(compaction = true) {
  const used: { op: string; scope: MemoryScope }[] = [];
  const store: MemoryStore = {
    load: async (options) => (used.push({ op: "load", scope: options.scope }), [message("old")]),
    append: async (options) => void used.push({ op: "append", scope: options.scope }),
    clear: async (options) => void used.push({ op: "clear", scope: options.scope }),
  };

  if (compaction) {
    Object.assign(store, {
      compaction: {
        snapshot: async (options: { scope: MemoryScope }) => (
          used.push({ op: "snapshot", scope: options.scope }),
          { revision: "r1", messages: [] }
        ),
        replacePrefix: async (options: { scope: MemoryScope }) => (
          used.push({ op: "replacePrefix", scope: options.scope }),
          { status: "committed" as const }
        ),
      },
    });
  }

  return { store, used };
}

describe("answerBotMemory", () => {
  test("every operation is on the bot's own scope, whatever scope the runner might have named", async () => {
    const { store, used } = recordingStore();
    const answer = answerBotMemory(store, scope);

    expect(await answer({ replyId: "r1", op: "load" })).toEqual([message("old")]);
    expect(
      await answer({ replyId: "r1", op: "append", runId: "x", turn: 1, messages: [] }),
    ).toBeNull();
    expect(await answer({ replyId: "r1", op: "snapshot" })).toEqual({
      revision: "r1",
      messages: [],
    });
    expect(
      await answer({
        replyId: "r1",
        op: "replacePrefix",
        runId: "x",
        revision: "r1",
        messageCount: 2,
        replacement: message("summary"),
      }),
    ).toEqual({ status: "committed" });

    expect(used.map((call) => call.op)).toEqual(["load", "append", "snapshot", "replacePrefix"]);
    for (const call of used) expect(call.scope).toBe(scope);
  });

  test("what the runner appends is what the store gets", async () => {
    const appended: Message[][] = [];
    const store: MemoryStore = {
      load: async () => [],
      append: async ({ messages }) => void appended.push(messages),
      clear: async () => undefined,
    };
    await answerBotMemory(
      store,
      scope,
    )({
      replyId: "r1",
      op: "append",
      runId: "x",
      turn: 1,
      messages: [message("hi")],
    });
    expect(appended).toEqual([[message("hi")]]);
  });

  test("a store that cannot summarize says so", async () => {
    const { store } = recordingStore(false);
    await expect(answerBotMemory(store, scope)({ replyId: "r1", op: "snapshot" })).rejects.toThrow(
      "cannot be summarized",
    );
  });

  test("an append re-sent for the same run and turn is ignored once committed, and retried after failure", async () => {
    const appended: Message[][] = [];
    let failFirst = true;
    const store: MemoryStore = {
      load: async () => [],
      append: async ({ messages }) => {
        if (failFirst) {
          failFirst = false;
          throw new Error("transient db error");
        }

        appended.push(messages);
      },
      clear: async () => undefined,
    };
    const answer = answerBotMemory(store, scope);
    const call = {
      replyId: "r1",
      op: "append" as const,
      runId: "run-1",
      turn: 2,
      messages: [message("hello")],
    };

    await expect(answer(call)).rejects.toThrow("transient db error");
    expect(await answer(call)).toBeNull();
    expect(await answer(call)).toBeNull();
    expect(appended).toEqual([[message("hello")]]);
  });

  test("a concurrent duplicate append waits for the in-flight write and observes its failure", async () => {
    const gate = Promise.withResolvers<void>();
    let calls = 0;
    const store: MemoryStore = {
      load: async () => [],
      append: async () => {
        calls += 1;
        await gate.promise;
        throw new Error("db down");
      },
      clear: async () => undefined,
    };
    const answer = answerBotMemory(store, scope);
    const call = {
      replyId: "r1",
      op: "append" as const,
      runId: "run-2",
      turn: 1,
      messages: [message("concurrent")],
    };

    const first = answer(call);
    const second = answer(call);
    const settled = Promise.allSettled([first, second]);
    gate.resolve();
    const results = await settled;
    expect(results).toEqual([
      { status: "rejected", reason: expect.objectContaining({ message: "db down" }) },
      { status: "rejected", reason: expect.objectContaining({ message: "db down" }) },
    ]);
    expect(calls).toBe(1);
  });
});
