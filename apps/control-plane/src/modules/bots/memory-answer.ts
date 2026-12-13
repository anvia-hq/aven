import type { MemoryCompactionMessage, MemoryScope, MemoryStore, Message } from "@anvia/core";
import type { BotMemoryParams } from "@aven/protocol/types";

export function answerBotMemory(store: MemoryStore, scope: MemoryScope) {
  const appended = new Map<string, Promise<unknown>>();
  return async (params: BotMemoryParams): Promise<unknown> => {
    switch (params.op) {
      case "load":
        return store.load({ scope });
      case "append": {
        const { runId, turn, messages } = params;
        const key = `${runId}:${turn}`;
        const existing = appended.get(key);

        if (existing) {
          await existing;
          return null;
        }

        const pending = store
          .append({ scope, runId, turn, messages: messages as Message[] })
          .catch((error: unknown) => {
            appended.delete(key);
            throw error;
          });
        appended.set(key, pending);
        await pending;
        return null;
      }
      case "snapshot":
        return compactionOf(store).snapshot({ scope });
      case "replacePrefix": {
        const { runId, revision, messageCount, replacement } = params;
        return compactionOf(store).replacePrefix({
          scope,
          runId,
          revision,
          messageCount,
          replacement: replacement as MemoryCompactionMessage,
        });
      }
      default:
        throw new Error(`Unknown operation: ${params satisfies never}`);
    }
  };
}

function compactionOf(store: MemoryStore) {
  if (!store.compaction) throw new Error("The bot's conversation cannot be summarized here");

  return store.compaction;
}
